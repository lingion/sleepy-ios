// ImportReceiverActivityTests.swift — ← ImportReceiverActivity.kt 外部打开读取逻辑
// (原版本 侧无对应单测; 此处锁定可测纯逻辑: file:// 复制读删 / 空白判定分支)
// 覆盖: readText 正常文本 / GBK、UTF-16、BOM / 二进制与超大文件拒绝 / 失败原因上报 / 空文件→""
//       + 消费闸的 isNullOrBlank 等价判定(trim 后空 → finishWithError("empty") 路径)

import XCTest
@testable import Sleepy

final class ImportReceiverActivityTests: XCTestCase {

    private func makeTempFile(named name: String, bytes: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try bytes.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // ≙ 原版本: file:// URI → 复制 cacheDir → readText → delete
    func testReadTextFromFileURLReturnsContent() throws {
        let text = "{\"courses\":[]}"
        let url = try makeTempFile(named: "ri_ok.json", bytes: Data(text.utf8))
        let got = try ImportReceiverActivity.readText(from: url)
        XCTAssertEqual(got, text)
        // 复制体读后即删: temporaryDirectory 里不应残留 shared_import_*.json
        // (源文件由本测试创建, 与复制体不同名, 不会误判)
        let leftovers = try FileManager.default.contentsOfDirectory(
            at: FileManager.default.temporaryDirectory,
            includingPropertiesForKeys: nil).filter {
                $0.lastPathComponent.hasPrefix("shared_import_")
            }
        XCTAssertTrue(leftovers.isEmpty, "shared_import 复制体应已删除, 残留: \(leftovers)")
    }

    // ≙ 原版本: 空文件 → text.isBlank → finishWithError("empty") (静默回主界面)
    func testEmptyFileTriggersBlankBranch() throws {
        let url = try makeTempFile(named: "ri_empty.json", bytes: Data())
        let got = try ImportReceiverActivity.readText(from: url)
        XCTAssertEqual(got ?? "", "")
        let blank = (got ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        XCTAssertTrue(blank)
    }

    // ≙ 原版本: 全空白文本同样走 empty 分支
    func testWhitespaceOnlyTriggersBlankBranch() throws {
        let url = try makeTempFile(named: "ri_ws.json",
                                   bytes: Data("  \n\t ".utf8))
        let got = try ImportReceiverActivity.readText(from: url)
        let blank = (got ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        XCTAssertTrue(blank)
    }

    // 二进制内容不得被任何编码解成可导入文本。
    func testBinaryContentIsRejected() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])
        let url = try makeTempFile(named: "ri_bad.json", bytes: png)
        XCTAssertThrowsError(try ImportReceiverActivity.readText(from: url)) { error in
            XCTAssertEqual(error as? ImportTextFile.ReadError, .unsupportedEncoding)
        }
    }

    func testReadTextDecodesGBK() throws {
        // "课程,教师" 的 GBK 字节
        let gbk = Data([0xBF, 0xCE, 0xB3, 0xCC, 0x2C, 0xBD, 0xCC, 0xCA, 0xA6])
        let url = try makeTempFile(named: "ri_gbk.csv", bytes: gbk)
        XCTAssertEqual(try ImportReceiverActivity.readText(from: url), "课程,教师")
    }

    func testReadTextDecodesUTF16AndStripsUTF8BOM() throws {
        let utf16 = Data([0xFF, 0xFE, 0xFE, 0x8B, 0x0B, 0x7A])
        let url = try makeTempFile(named: "ri_utf16.csv", bytes: utf16)
        XCTAssertEqual(try ImportReceiverActivity.readText(from: url), "课程")
        XCTAssertEqual(try ImportTextFile.decode(Data([0xEF, 0xBB, 0xBF, 0x61])), "a")
    }

    func testOversizedFileIsRejected() throws {
        let url = try makeTempFile(named: "ri_big.csv",
                                   bytes: Data(repeating: 0x61, count: ImportTextFile.maxBytes + 1))
        XCTAssertThrowsError(try ImportReceiverActivity.readText(from: url)) { error in
            XCTAssertEqual(error as? ImportTextFile.ReadError, .tooLarge)
        }
    }

    @MainActor
    func testExternalReadFailureIsReported() async throws {
        _ = ImportReceiverActivity.takeFailure()
        let url = try makeTempFile(named: "ri_report.json", bytes: Data())
        // 宿主应用的主壳也订阅了这条通知, 并在下一轮主循环取走失败原因。
        // queue 为 nil 的观察者在 post 内同步执行, 能赶在它之前读到。
        let reported = expectation(description: "external import failure")
        final class Taken: @unchecked Sendable { var values: [String?] = [] }
        let taken = Taken()
        let observer = NotificationCenter.default.addObserver(
            forName: ImportReceiverActivity.failureNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated {
                taken.values.append(ImportReceiverActivity.takeFailure())
                taken.values.append(ImportReceiverActivity.takeFailure())
            }
            reported.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        ImportReceiverActivity.receive(url: url)
        await fulfillment(of: [reported], timeout: 5)
        XCTAssertEqual(taken.values, [L10n.format("import_content_empty"), nil])
    }

    // 导入页的读取与解析走后台入口, 结果与同步路径一致。
    func testBackgroundReadAndParse() async throws {
        let url = try makeTempFile(named: "ri_bg.txt",
                                   bytes: Data("#sleepy-v1\nTSource|2026-11-02|16|12\nCMath|1|1-2|1-16".utf8))
        let text = try await ImportSheet.readInBackground(url)
        let parsed = await ImportSheet.parseInBackground(text, defaultTableId: 0)
        XCTAssertEqual(try parsed.get().courses.map(\.courseName), ["Math"])
    }
}
