// LicenseScreenAttributionsCountTests.swift — 致谢条目数量锁。
//
// 本端致谢页把安卓 ATTRIBUTIONS.json 里按主题相关的多个条目合并成一张
// FoundationalEntry 卡片（既有写法，如「教务协议跨仓参考」一张卡片里列了 14
// 个仓库），所以不能用数组长度和安卓 209 项逐一对应；这里锁两层：
//   1) foundationalEntries 总卡片数（防止意外增删）。
//   2) 本次任务新增的 4 张卡片里，各自列出的仓库条数与安卓 v1.1.3 对应提交
//      新增的致谢条目数一致（#578 港澳台 2 项、#579 Banner 3 项、#580
//      Stud.IP 5 项、#590 超星学生端接口核对 4 项，合计 14 项）。

import XCTest
@testable import Sleepy

final class LicenseScreenAttributionsCountTests: XCTestCase {
    private func lineCount(_ usage: String) -> Int {
        usage.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }

    func testFoundationalEntryCountIsPinned() {
        // 2026-12-28 本次任务新增 4 张卡片后的基线；基线确需变化须在报告里说明理由。
        XCTAssertEqual(LicenseScreenAttributions.foundationalEntryCount, 19)
    }

    func testNewlyAddedAttributionGroupsMatchAndroidV113CountsPerCommit() throws {
        let expectations: [(title: String, count: Int)] = [
            ("港澳台个人课表导出调研", 2),       // #578
            ("Ellucian Banner 协议调研", 3),      // #579
            ("Stud.IP 协议调研", 5),              // #580
            ("超星学生端课表接口核对", 4),         // #590
        ]
        var total = 0
        for (title, count) in expectations {
            let usage = try XCTUnwrap(LicenseScreenAttributions.foundationalUsage(titled: title),
                "致谢卡片「\(title)」应存在")
            XCTAssertEqual(lineCount(usage), count, "「\(title)」应列出 \(count) 个来源仓库")
            total += count
        }
        // 与安卓 ACKNOWLEDGEMENTS.md 四个提交累计新增的 14 项来源对齐
        // （195→197→200→205→209）。
        XCTAssertEqual(total, 14)
    }
}
