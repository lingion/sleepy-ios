// SleepyShareLinkCodec.swift — ← data/parser/SleepyShareLinkCodec.kt (v1.1.0, 逐语义翻译, GPL-3.0)
// Sleepy iOS — 临时网页分享链接编解码器 (Sleepy Web `src/domain/share/shareLink.ts` 1:1 对称实现)。
//
// 线缆协议 (v1):
//   1. 明文: 原始 sleepy-v1 正文 (UTF-8, 无 marker, 无 chk, 不含私有教务来源元数据)
//   2. 压缩: raw DEFLATE (RFC 1951, 无 zlib 头; Apple Compression 框架 COMPRESSION_ZLIB 即 raw deflate)
//   3. 加密: AES-128-GCM (12 字节随机 IV, 128-bit 认证标签, AAD = "sleepy-share-v1")
//      密钥 = SHA-256("sleepy-web-share-v1-key")[0..15]
//   4. 封装: [version=0x01] || [12-byte IV] || [ciphertext || 16-byte GCM tag]
//   5. 文本编码: Base64URL (无 padding)
//   6. 链接形态: https://sleepy.is-my.app/preview/#share=<token>
//
// 互通契约在 decode 端: 压缩器实现差异合法(Android Deflater / Web fflate / Apple Compression
// 压缩字节可以不同), 但任一端产出的 token 三端都必须解回同一正文 — 金标 decode 测试锁死。

import Foundation
import CryptoKit
import Compression

/// 语义对齐安卓 require/IllegalArgumentException/GeneralSecurityException 的错误面。
enum SleepyShareLinkCodecError: Error, Equatable {
    /// 只有 #sleepy-v1 正文能编码为分享 token
    case invalidBody
    /// 课表数据超出分享链接体积上限 (压缩后 > 65536)
    case payloadTooLarge
    /// 注入 IV 必须 12 字节
    case invalidIVLength
    /// token 为空
    case emptyToken
    /// Base64URL 非法字符
    case invalidBase64
    /// envelope 不足 29 字节 (version + IV + tag)
    case truncatedToken
    /// 不支持的 token 版本
    case unsupportedVersion(UInt8)
    /// 密文超体积上限
    case tokenTooLarge
    /// GCM 认证失败 (篡改/密钥不符)
    case authenticationFailed
    /// inflate 流错误或压缩流初始化失败
    case decompressionFailed
    /// 解压超安全上限 (防 zip bomb, > 524288)
    case decompressedTooLarge
    /// 解压产物非合法 UTF-8
    case invalidUTF8
    /// 解码产物不是 #sleepy-v1 正文
    case invalidPayload
}

enum SleepyShareLinkCodec {

    static let SHARE_LINK_BASE_URL = "https://sleepy.is-my.app/preview/"
    static let SHARE_HASH_PREFIX = "#share="
    static let SHARE_FORMAT_VERSION: UInt8 = 0x01

    private static let IV_LENGTH = 12
    private static let GCM_TAG_BYTES = 16
    private static let MIN_ENVELOPE_BYTES = 1 + IV_LENGTH + GCM_TAG_BYTES   // 29
    private static let MAX_COMPRESSED_BYTES = 65_536
    private static let MAX_DECOMPRESSED_BYTES = 524_288

    /// SHA-256("sleepy-web-share-v1-key")[0..15] — 现算并断言等于安卓/Web 锁定的密钥字节。
    private static let SHARE_KEY: SymmetricKey = {
        let digest = SHA256.hash(data: Data("sleepy-web-share-v1-key".utf8))
        let keyBytes = Array(Data(digest).prefix(16))
        let expected: [UInt8] = [
            0x63, 0xb5, 0xd1, 0x60, 0x6a, 0x83, 0xe3, 0x01,
            0x0a, 0xff, 0x2c, 0x99, 0xcf, 0x70, 0x9b, 0xc4,
        ]
        precondition(keyBytes == expected, "share key derivation drifted from wire contract")
        return SymmetricKey(data: keyBytes)
    }()

    private static let SHARE_AAD = Data("sleepy-share-v1".utf8)

    // MARK: - 编码

    /// 将课表直接编码为完整的网页预览分享链接。
    static func encodeScheduleLink(tableName: String, startDate: String, maxWeek: Int,
                                   nodesPerDay: Int, timeJson: String, courses: [CourseEntity],
                                   periodTable: SleepyNativeExporter.PeriodTableExport? = nil,
                                   baseUrl: String = SHARE_LINK_BASE_URL) throws -> String {
        let body = SleepyNativeExporter.exportRawBody(
            tableName: tableName, startDate: startDate, maxWeek: maxWeek,
            nodesPerDay: nodesPerDay, timeJson: timeJson, courses: courses,
            periodTable: periodTable)
        return try encodeLink(body, baseUrl: baseUrl)
    }

    /// 将 sleepy-v1 原始正文编码为完整网页预览分享链接。
    static func encodeLink(_ sleepyV1Body: String, baseUrl: String = SHARE_LINK_BASE_URL,
                           iv: Data? = nil) throws -> String {
        let token = try encodeToken(sleepyV1Body, iv: iv)
        return baseUrl + SHARE_HASH_PREFIX + token
    }

    /// 将 sleepy-v1 原始正文压缩加密为 Base64URL token。
    static func encodeToken(_ sleepyV1Body: String, iv: Data? = nil) throws -> String {
        let trimmed = sleepyV1Body.trimmingCharacters(in: SleepyNativeFormat.JAVA_WHITESPACE)
        guard trimmed.hasPrefix("#sleepy-v1") else { throw SleepyShareLinkCodecError.invalidBody }
        let compressed = try deflateRaw(Data(trimmed.utf8))
        guard compressed.count <= MAX_COMPRESSED_BYTES else { throw SleepyShareLinkCodecError.payloadTooLarge }

        let nonce: AES.GCM.Nonce
        if let iv = iv {
            guard iv.count == IV_LENGTH else { throw SleepyShareLinkCodecError.invalidIVLength }
            nonce = try AES.GCM.Nonce(data: iv)
        } else {
            nonce = AES.GCM.Nonce()   // SecRandomCopyBytes 级随机
        }

        let sealed = try AES.GCM.seal(compressed, using: SHARE_KEY, nonce: nonce, authenticating: SHARE_AAD)
        var envelope = Data(capacity: 1 + IV_LENGTH + sealed.ciphertext.count + GCM_TAG_BYTES)
        envelope.append(SHARE_FORMAT_VERSION)
        envelope.append(contentsOf: nonce)
        envelope.append(sealed.ciphertext)
        envelope.append(sealed.tag)
        return base64URLEncode(envelope)
    }

    // MARK: - 解码

    /// 解密并解压 Base64URL token 为原始 sleepy-v1 正文。
    static func decodeToken(_ token: String) throws -> String {
        let cleaned = token.trimmingCharacters(in: SleepyNativeFormat.JAVA_WHITESPACE)
        guard !cleaned.isEmpty else { throw SleepyShareLinkCodecError.emptyToken }
        guard let envelope = base64URLDecode(cleaned) else { throw SleepyShareLinkCodecError.invalidBase64 }
        guard envelope.count >= MIN_ENVELOPE_BYTES else { throw SleepyShareLinkCodecError.truncatedToken }
        let version = envelope[envelope.startIndex]
        guard version == SHARE_FORMAT_VERSION else { throw SleepyShareLinkCodecError.unsupportedVersion(version) }

        let nonceData = envelope[envelope.index(envelope.startIndex, offsetBy: 1)..<envelope.index(envelope.startIndex, offsetBy: 1 + IV_LENGTH)]
        let ciphertextAndTag = envelope[envelope.index(envelope.startIndex, offsetBy: 1 + IV_LENGTH)...]
        guard ciphertextAndTag.count - GCM_TAG_BYTES <= MAX_COMPRESSED_BYTES else {
            throw SleepyShareLinkCodecError.tokenTooLarge
        }

        let compressed: Data
        do {
            let nonce = try AES.GCM.Nonce(data: nonceData)
            let tagStart = ciphertextAndTag.index(ciphertextAndTag.endIndex, offsetBy: -GCM_TAG_BYTES)
            let box = try AES.GCM.SealedBox(nonce: nonce,
                                            ciphertext: ciphertextAndTag[ciphertextAndTag.startIndex..<tagStart],
                                            tag: ciphertextAndTag[tagStart...])
            compressed = try AES.GCM.open(box, using: SHARE_KEY, authenticating: SHARE_AAD)
        } catch let e as SleepyShareLinkCodecError {
            throw e
        } catch {
            throw SleepyShareLinkCodecError.authenticationFailed
        }

        let decompressed = try inflateRaw(compressed)
        guard let body = String(data: decompressed, encoding: .utf8) else {
            throw SleepyShareLinkCodecError.invalidUTF8
        }
        guard trimStartKotlin(body).hasPrefix("#sleepy-v1") else {
            throw SleepyShareLinkCodecError.invalidPayload
        }
        return body
    }

    /// 从完整链接或 hash 提取 share token; 无 '#' 或形态不匹配 → nil。
    /// regex 与安卓逐字一致: ^#/?share=([A-Za-z0-9_-]+={0,2})(?:&.*)?$ 忽略大小写整串匹配。
    static func extractToken(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: SleepyNativeFormat.JAVA_WHITESPACE)
        guard let hashIdx = trimmed.firstIndex(of: "#") else { return nil }
        let hash = String(trimmed[hashIdx...])
        guard let regex = try? NSRegularExpression(
            pattern: "^#/?share=([A-Za-z0-9_-]+={0,2})(?:&.*)?$",
            options: [.caseInsensitive]) else { return nil }
        let full = NSRange(hash.startIndex..<hash.endIndex, in: hash)
        // matchEntire 语义: 命中范围必须覆盖整串(NSRegularExpression 的 $ 可落在末换行前, 需显式卡满)
        guard let m = regex.firstMatch(in: hash, options: [], range: full),
              m.range == full, m.numberOfRanges >= 2,
              let tokenRange = Range(m.range(at: 1), in: hash) else { return nil }
        return String(hash[tokenRange])
    }

    // MARK: - raw DEFLATE / INFLATE (COMPRESSION_ZLIB = RFC1951, 无 zlib 头)

    private static func deflateRaw(_ input: Data) throws -> Data {
        // 输出缓冲 = 上限 + 1: 装不下即超限, 与安卓"压完再量"判定等价
        let capacity = MAX_COMPRESSED_BYTES + 1
        var dst = [UInt8](repeating: 0, count: capacity)
        let written = input.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(&dst, capacity, base, src.count, nil, COMPRESSION_ZLIB)
        }
        guard written > 0, written <= MAX_COMPRESSED_BYTES else {
            throw SleepyShareLinkCodecError.payloadTooLarge
        }
        return Data(dst[0..<written])
    }

    /// 流式解压: 分段累计, 累计超 524288 立即抛错(防 zip bomb, 不做一次性大分配)。
    /// 输入截断时返回已累计部分(与安卓 needsInput → break 的部分输出语义一致, 由 magic 校验兜底拒绝)。
    private static func inflateRaw(_ input: Data) throws -> Data {
        let dstCapacity = 16_384
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: dstCapacity)
        defer { dst.deallocate() }

        var stream = compression_stream(dst_ptr: dst, dst_size: 0,
                                        src_ptr: UnsafePointer(dst), src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                == COMPRESSION_STATUS_OK else {
            throw SleepyShareLinkCodecError.decompressionFailed
        }
        defer { compression_stream_destroy(&stream) }

        var out = Data()
        try input.withUnsafeBytes { (src: UnsafeRawBufferPointer) throws -> Void in
            if let base = src.bindMemory(to: UInt8.self).baseAddress {
                stream.src_ptr = base
                stream.src_size = src.count
            } else {
                stream.src_size = 0
            }
            while true {
                stream.dst_ptr = dst
                stream.dst_size = dstCapacity
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = dstCapacity - stream.dst_size
                if produced > 0 {
                    guard out.count + produced <= MAX_DECOMPRESSED_BYTES else {
                        throw SleepyShareLinkCodecError.decompressedTooLarge
                    }
                    out.append(dst, count: produced)
                }
                switch status {
                case COMPRESSION_STATUS_END:
                    return
                case COMPRESSION_STATUS_OK:
                    // 全部输入已喂入仍无产出且输出缓冲未满 = 输入截断, 返回部分产物
                    if produced == 0 { return }
                default:
                    throw SleepyShareLinkCodecError.decompressionFailed
                }
            }
        }
        return out
    }

    // MARK: - Base64URL

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// 容错 padding: 接受带/不带 '=' 的 Base64URL; 非法字符 → nil。
    private static func base64URLDecode(_ s: String) -> Data? {
        var b64 = s.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder == 1 { return nil }   // 任何合法 Base64 长度模 4 不可能余 1
        if remainder > 0 { b64 += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: b64)
    }

    /// Kotlin trimStart() 口径(只剥前导, JAVA_WHITESPACE 集合与解析层同源)。
    private static func trimStartKotlin(_ s: String) -> String {
        var scalars = s.unicodeScalars[...]
        while let first = scalars.first, SleepyNativeFormat.JAVA_WHITESPACE.contains(first) {
            scalars = scalars.dropFirst()
        }
        return String(String.UnicodeScalarView(scalars))
    }
}