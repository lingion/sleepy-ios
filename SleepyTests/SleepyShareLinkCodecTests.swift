// SleepyShareLinkCodecTests.swift — ← SleepyShareLinkCodecTest.kt (v1.1.0, 逐测试翻译, GPL-3.0)
// 分享链接编解码器: 金标 decode(跨语言铁证) / 篡改拒绝 / extract 变体 / 随机 IV /
// 固定 IV 与 web 金标 token 逐字节比对 / encodeScheduleLink 明文隐藏 / exportRawBody 出口纯度。
// 另加: 分享顺序契约(web link 项在原生分享组首位, ← NativeFormatOrderContractTest #520 更新)
// 与 zip bomb 安全上限, 沿用 HolidayReminderPolicyAdapterTests 的源文件结构契约手法。

import XCTest
import CryptoKit
import Compression
@testable import Sleepy

final class SleepyShareLinkCodecTests: XCTestCase {

    private let goldenBody = [
        "#sleepy-v1",
        "T2026春季课表|2026-02-23|18|12|n=2",
        "Nd",
        "C高等数学|1|1-2|1-16|0|张教授|主楼201|#FF6750A4",
        "C计算机网络|3|3-4|1-16:2|0|李老师|实验楼B305|#FF00897B",
    ].joined(separator: "\n")

    // Sleepy Web 产出金标 token (fflate deflateSync + WebCrypto AES-128-GCM, IV=000102...0b)
    private let webGoldenToken = "AQABAgMEBQYHCAkKCyRY5DKQZuC1ZKNArdNtQZdNutgZIRM_vr5wy-UuxXk0bjGHbdYpAW9FoH6vwq9iucBGjSJFpIGckbMxaDiaEJZF35tuEMna0M08bwqyVEmyEEviRcpGrKq_33XmfXjz-5zdArGyZEGEZF5ATw03WWIZ21t3w5hMmV0mirEW5KSbU9la5K8FS0UVYJoo2FMsxISIiL7AnzI1qcxXfxbt_pFqj1R98n5NJ4ZQkZttSQjXrKv5uq_W_6PzIa9kQSE"

    // ← decodesWebProducedGoldenTokenExactly: 跨语言互通铁证, 逐字符相等
    func testDecodesWebProducedGoldenTokenExactly() throws {
        let decoded = try SleepyShareLinkCodec.decodeToken(webGoldenToken)
        XCTAssertEqual(goldenBody, decoded)
    }

    // ← rejectsTamperedToken: 末字节翻转 → GCM 认证失败抛错
    func testRejectsTamperedToken() throws {
        var envelope = try XCTUnwrap(base64URLDecode(webGoldenToken))
        envelope[envelope.index(before: envelope.endIndex)] ^= 1
        let tampered = base64URLEncode(envelope)
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken(tampered)) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .authenticationFailed)
        }
    }

    // ← producesFreshCiphertextEachTimeDueToRandomIv
    func testProducesFreshCiphertextEachTimeDueToRandomIv() throws {
        let t1 = try SleepyShareLinkCodec.encodeToken(goldenBody)
        let t2 = try SleepyShareLinkCodec.encodeToken(goldenBody)
        XCTAssertNotEqual(t1, t2)
        XCTAssertEqual(goldenBody, try SleepyShareLinkCodec.decodeToken(t1))
        XCTAssertEqual(goldenBody, try SleepyShareLinkCodec.decodeToken(t2))
    }

    // ← extractsTokenFromHashVariants: 四变体 + 大小写/参数尾巴
    func testExtractsTokenFromHashVariants() {
        XCTAssertEqual("abc_123-XYZ", SleepyShareLinkCodec.extractToken("https://sleepy.is-my.app/preview/#share=abc_123-XYZ"))
        XCTAssertEqual("abc_123-XYZ", SleepyShareLinkCodec.extractToken("https://sleepy.is-my.app/preview#share=abc_123-XYZ"))
        XCTAssertEqual("abc_123-XYZ", SleepyShareLinkCodec.extractToken("#/share=abc_123-XYZ"))
        XCTAssertNil(SleepyShareLinkCodec.extractToken("https://sleepy.is-my.app/preview/#/课表"))
        XCTAssertNil(SleepyShareLinkCodec.extractToken("no hash here"))
        XCTAssertEqual("abc", SleepyShareLinkCodec.extractToken("#SHARE=abc&x=1"))
    }

    // ← roundTripsScheduleLinkAndHidesPlaintext
    func testRoundTripsScheduleLinkAndHidesPlaintext() throws {
        var c = CourseEntity(groupId: "g1", tableId: 1, courseName: "操作系统",
                             teacher: "王老师", room: "计科楼101", day: 2,
                             startNode: 1, step: 2, startWeek: 1, endWeek: 16,
                             type: 0, color: "#FF6750A4")
        c.id = 1
        let link = try SleepyShareLinkCodec.encodeScheduleLink(
            tableName: "计算机科学2026春", startDate: "2026-02-23", maxWeek: 18,
            nodesPerDay: 12, timeJson: "", courses: [c])
        XCTAssertTrue(link.hasPrefix("https://sleepy.is-my.app/preview/#share="))
        let token = try XCTUnwrap(SleepyShareLinkCodec.extractToken(link))
        XCTAssertNotNil(token.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression))
        XCTAssertFalse(token.contains("操作系统"))
        XCTAssertFalse(token.contains("sleepy-v1"))

        let decoded = try SleepyShareLinkCodec.decodeToken(token)
        XCTAssertTrue(decoded.hasPrefix("#sleepy-v1\n"))
        XCTAssertTrue(decoded.contains("操作系统"))
        XCTAssertTrue(decoded.contains("计科楼101"))
    }

    // 固定 IV(000102...0b) 编码与 web 金标 token 逐字节比对。
    // 本地实测(2026-12-12, Apple Compression COMPRESSION_ZLIB): 与 fflate 输出逐字节一致,
    // 因此 encode 端也锁字节等价; 若未来系统压缩器实现漂移导致此测试变红,
    // 互通契约仍在 decode 端(上面金标 decode + 本测试的自解码往返), 届时按简报降级为双锁。
    func testFixedIvEncodeMatchesWebGoldenTokenByteForByte() throws {
        let iv = Data((0..<12).map { UInt8($0) })
        let fixed = try SleepyShareLinkCodec.encodeToken(goldenBody, iv: iv)
        XCTAssertEqual(goldenBody, try SleepyShareLinkCodec.decodeToken(fixed))
        XCTAssertEqual(webGoldenToken, fixed)
    }

    // encodeToken 只接受 #sleepy-v1 正文; 注入 IV 必须 12 字节
    func testEncodeRejectsNonSleepyBodyAndBadIvLength() {
        XCTAssertThrowsError(try SleepyShareLinkCodec.encodeToken("hello world")) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .invalidBody)
        }
        XCTAssertThrowsError(try SleepyShareLinkCodec.encodeToken(goldenBody, iv: Data([0, 1, 2]))) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .invalidIVLength)
        }
    }

    // decode 拒绝面: 空 token / 截断 envelope / 坏版本 / 非法 Base64
    func testDecodeRejectsEmptyTruncatedAndBadVersion() {
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken("  ")) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .emptyToken)
        }
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken("AQABAgME")) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .truncatedToken)
        }
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken("!!!!")) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .invalidBase64)
        }
        var envelope = try! XCTUnwrap(base64URLDecode(webGoldenToken))
        envelope[envelope.startIndex] = 0x02
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken(base64URLEncode(envelope))) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .unsupportedVersion(0x02))
        }
    }

    // zip bomb 防线: 合法 GCM 封装的高压缩比 payload 解压超 524288 立即抛错。
    // 600000 个 'A' raw deflate 后不足 1KB, 远小于 64K 密文上限 — 上限必须在解压累计处生效。
    func testRejectsZipBombBeyondDecompressedLimit() throws {
        let bombPlain = Data(repeating: 0x41, count: 600_000)
        var dst = [UInt8](repeating: 0, count: 65_536)
        let n = bombPlain.withUnsafeBytes { src in
            compression_encode_buffer(&dst, dst.count,
                                      src.bindMemory(to: UInt8.self).baseAddress!, src.count,
                                      nil, COMPRESSION_ZLIB)
        }
        XCTAssertGreaterThan(n, 0)
        let key = SymmetricKey(data: Data(SHA256.hash(data: Data("sleepy-web-share-v1-key".utf8))).prefix(16))
        let nonce = try AES.GCM.Nonce(data: Data((0..<12).map { UInt8($0) }))
        let sealed = try AES.GCM.seal(Data(dst[0..<n]), using: key, nonce: nonce,
                                      authenticating: Data("sleepy-share-v1".utf8))
        var envelope = Data([0x01])
        envelope.append(contentsOf: nonce)
        envelope.append(sealed.ciphertext)
        envelope.append(sealed.tag)
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken(base64URLEncode(envelope))) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .decompressedTooLarge)
        }
    }

    // 密文超 65536 上限: 200KB 合法封装(version+IV+ct+tag)在 GCM open 之前被拒
    func testDecodeRejectsOversizedCiphertext() throws {
        var envelope = Data([0x01])
        envelope.append(Data((0..<12).map { UInt8($0) }))
        envelope.append(Data(repeating: 0xAA, count: 200_000))   // ct 199984 + tag 16, 远超 65536
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken(base64URLEncode(envelope))) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .tokenTooLarge)
        }
    }

    // 解压产物非 UTF-8 → invalidUTF8; 是 UTF-8 但非 #sleepy-v1 → invalidPayload。
    // 两例都用真实 key/AAD seal, 保证走满 GCM open + inflate 后才落进目标分支。
    func testDecodeRejectsInvalidUtf8AndNonSleepyPayload() throws {
        let key = SymmetricKey(data: Data(SHA256.hash(data: Data("sleepy-web-share-v1-key".utf8))).prefix(16))
        let aad = Data("sleepy-share-v1".utf8)

        func sealToken(_ plain: Data) throws -> String {
            var dst = [UInt8](repeating: 0, count: 65_536)
            let n = plain.withUnsafeBytes { src in
                compression_encode_buffer(&dst, dst.count,
                                          src.bindMemory(to: UInt8.self).baseAddress!, src.count,
                                          nil, COMPRESSION_ZLIB)
            }
            XCTAssertGreaterThan(n, 0)
            let nonce = try AES.GCM.Nonce(data: Data((0..<12).map { UInt8($0) }))
            let sealed = try AES.GCM.seal(Data(dst[0..<n]), using: key, nonce: nonce, authenticating: aad)
            var envelope = Data([0x01])
            envelope.append(contentsOf: nonce)
            envelope.append(sealed.ciphertext)
            envelope.append(sealed.tag)
            return base64URLEncode(envelope)
        }

        // 0xFF 0xFE 不是合法 UTF-8 序列
        let badUtf8Token = try sealToken(Data([0xFF, 0xFE, 0x41, 0x42]))
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken(badUtf8Token)) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .invalidUTF8)
        }
        // 合法 UTF-8 但缺 magic
        let nonSleepyToken = try sealToken(Data("hello world".utf8))
        XCTAssertThrowsError(try SleepyShareLinkCodec.decodeToken(nonSleepyToken)) { error in
            XCTAssertEqual(error as? SleepyShareLinkCodecError, .invalidPayload)
        }
    }

    // exportRawBody: 无 marker 无 chk 无 source=/jw= 私有来源泄漏; exportFile 的 chk 不受影响
    func testExportRawBodyHasNoMarkerChkOrPrivateSource() {
        let c = CourseEntity(groupId: "g1", tableId: 1, courseName: "编译原理",
                             room: "主楼301", day: 3, startNode: 3, step: 2,
                             startWeek: 1, endWeek: 16, type: 0, color: "#FF6750A4")
        let raw = SleepyNativeExporter.exportRawBody(
            tableName: "测试表", startDate: "2026-03-02", maxWeek: 20,
            nodesPerDay: 12, timeJson: TimeTableUtils.DEFAULT_TIME_JSON, courses: [c])
        XCTAssertTrue(raw.hasPrefix("#sleepy-v1\n"))
        XCTAssertFalse(raw.contains("SLEEPY-BEGIN"))
        XCTAssertFalse(raw.contains("【来自Sleepy】"))
        XCTAssertFalse(raw.contains("chk="))
        XCTAssertFalse(raw.contains("source="))
        XCTAssertFalse(raw.contains("jw="))
        let file = SleepyNativeExporter.exportFile(
            tableName: "测试表", startDate: "2026-03-02", maxWeek: 20,
            nodesPerDay: 12, timeJson: TimeTableUtils.DEFAULT_TIME_JSON, courses: [c])
        XCTAssertTrue(file.contains("chk=crc32:"))
    }

    // MARK: - 分享顺序契约(← NativeFormatOrderContractTest #520: web link 在原生分享组首位)
    // 锁的是顺序本身而非存在性: 源码扫描取各行标识首次出现位置, web link 必须严格先于
    // 原生/文本/JSON 项; 把 web link 项挪到组中间或删掉即红。
    // 真机宿主上源文件不在盘 → 显式 XCTSkip(沿用 HolidayReminderPolicyAdapterTests 手法)。

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SleepyTests/
            .deletingLastPathComponent()   // 工程根
    }

    private func source(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 顺序契约需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    private func assertOrdered(_ text: String, _ markers: [String], _ ctx: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        var positions: [Int] = []
        for marker in markers {
            guard let r = text.range(of: marker) else {
                XCTFail("\(ctx) 缺少条目: \(marker)", file: file, line: line)
                return
            }
            positions.append(text.distance(from: text.startIndex, to: r.lowerBound))
        }
        XCTAssertEqual(positions, positions.sorted(), "\(ctx) 顺序违约: \(markers) 必须按声明顺序出现",
                       file: file, line: line)
        XCTAssertEqual(Set(positions).count, positions.count, "\(ctx) 条目位置重复", file: file, line: line)
    }

    func testShareSheetWebLinkIsFirstInNativeShareGroup() throws {
        let text = try source("Sleepy/ui/component/ShareScheduleSheet.swift")
        assertOrdered(text, [
            "share_format_web_link",
            "share_format_native",
            "share_format_text",
            "share_format_json",
            "share_format_ics",
        ], "ShareScheduleSheet")
        // Sheet 与安卓一致: 安卓 ExportSource.of 绑定作息时, webLink(courses) 内部
        // 已经带着当天生效的 periodTable(ExportSource.webLink 调用
        // encodeScheduleLink(..., periodTable = periodTable)); Sheet 的网页链接
        // 编码同样要带 periodTable 实参, 不能不传。
        // 块边界 = 标记前最近的 ShareRow( 到标记后下一个 ShareRow( — 不用魔数回看, 块增长不失效。
        let webBlock = try rowBlock(text, marker: "share_format_web_link", rowOpener: "ShareRow(")
        XCTAssertTrue(webBlock.contains("periodTable: periodTable"), "Sheet 的 web link 编码必须带 periodTable(对齐安卓 ExportSource.webLink)")
    }

    func testExportScreenWebLinkIsFirstInSharingGroup() throws {
        let text = try source("Sleepy/ui/screen/mine/ExportScreen.swift")
        assertOrdered(text, [
            "export_web_link_row",
            "export_native_row",
            "export_share_row",
            "export_json_row",
        ], "ExportScreen 分享组")
        // 导出页 web link 必须带绑定作息(hydratedTable 优先): 编码调用消费
        // snapshot.periodExport(按当天生效作息水合后的导出结构, 对齐安卓
        // ExportSource.periodTable, 即 of() 里 it.effectiveTimeJson(date))。
        // 块边界 = 标记前最近的 ExportItem( 到标记后下一个 ExportItem( — 不用魔数回看。
        let webBlock = try rowBlock(text, marker: "export_web_link_row", rowOpener: "ExportItem(")
        XCTAssertTrue(webBlock.contains("snapshot.effectiveTable"), "web link 必须用 hydratedTable(snapshot.effectiveTable)")
        XCTAssertTrue(webBlock.contains("periodTable: snapshot.periodExport"), "web link 必须带绑定作息")
    }

    /// 取标记所在条目的完整源码块: [标记前最近的 rowOpener, 标记后下一个 rowOpener)。
    /// 找不到边界即 XCTFail(结构变了必须显式红, 不静默缩窗)。
    private func rowBlock(_ text: String, marker: String, rowOpener: String,
                          file: StaticString = #filePath, line: UInt = #line) throws -> Substring {
        guard let markerRange = text.range(of: marker) else {
            XCTFail("缺少条目标记: \(marker)", file: file, line: line)
            throw XCTSkip("marker missing")
        }
        guard let opener = text.range(of: rowOpener, options: .backwards,
                                      range: text.startIndex..<markerRange.lowerBound) else {
            XCTFail("标记 \(marker) 前找不到 \(rowOpener) 边界", file: file, line: line)
            throw XCTSkip("opener missing")
        }
        let end = text.range(of: rowOpener, range: markerRange.upperBound..<text.endIndex)?.lowerBound ?? text.endIndex
        return text[opener.lowerBound..<end]
    }

    // MARK: - 测试内 Base64URL helper(与实现同构, 独立避免被测代码自证)

    private func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func base64URLDecode(_ s: String) -> Data? {
        var b64 = s.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem == 1 { return nil }
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: b64)
    }
}
