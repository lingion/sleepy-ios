// IcsNodeLookupByNumberTests.swift — ← 安卓 v1.1.3 ScheduleExporter.kt::exportIcs 的
// nodeTimes[c.startNode] / nodeTimes[c.startNode + c.step - 1] 语义对齐
//
// 覆盖: 导出按节次号(node)查时间, 不按作息数组里的位置查 — 作息稀疏(跳号)
// 或含第 0 节时, 旧实现(数组下标 = startNode - 1)会取到别的节次的时间。

import XCTest
@testable import Sleepy

final class IcsNodeLookupByNumberTests: XCTestCase {

    private func table(_ timeJson: String) -> TimeTableEntity {
        var t = TimeTableEntity(name: "t", startDate: "2026-02-23", maxWeek: 1,
                                nodesPerDay: 5, timeJson: timeJson)
        t.id = 1
        return t
    }

    private func course(startNode: Int, step: Int = 1) -> CourseEntity {
        CourseEntity(groupId: "", tableId: 1, courseName: "课", teacher: "", room: "",
                     day: 1, startNode: startNode, step: step, startWeek: 1, endWeek: 1, type: 0,
                     color: "#FF6750A4", id: 0)
    }

    /// 作息只声明第 1、3、5 节(跳过 2、4): 导出第 3 节的课必须取第 3 节自己的时间,
    /// 不能按数组第三个位置(实际是第 5 节)取错。
    func testExportSparseNodesUsesOwnNodeNumberNotArrayPosition() throws {
        let timeJson = """
            [{"node":1,"start":"08:00","end":"08:45"},
             {"node":3,"start":"10:00","end":"10:45"},
             {"node":5,"start":"14:00","end":"14:45"}]
            """
        let text = try ScheduleExporter.exportIcsOrThrow(table(timeJson), [course(startNode: 3)])
        // 导出已改用 CRLF 换行(RFC 5545), 按 "\r\n" 切行, 否则行尾留的 "\r" 会让
        // hasSuffix 的时间断言失配(时间本身是对的)。
        let dtstart = try XCTUnwrap(text.components(separatedBy: "\r\n").first { $0.hasPrefix("DTSTART:") })
        let dtend = try XCTUnwrap(text.components(separatedBy: "\r\n").first { $0.hasPrefix("DTEND:") })
        XCTAssertTrue(dtstart.hasSuffix("T100000"), "第3节应取自己的10:00, got: \(dtstart)")
        XCTAssertTrue(dtend.hasSuffix("T104500"), "第3节应取自己的10:45, got: \(dtend)")
        XCTAssertFalse(text.contains("X-SLEEPY-NO-TIME:TRUE"), "第3节作息齐全,不应标兜底")
    }

    /// 含第 0 节的作息: 第 1 节的课不能被数组位置(startNode-1=0)取到第 0 节的时间。
    func testExportWithNodeZeroPresentUsesNodeOneNotArrayIndexZero() throws {
        let timeJson = """
            [{"node":0,"start":"07:00","end":"07:45"},
             {"node":1,"start":"08:00","end":"08:45"},
             {"node":2,"start":"08:55","end":"09:40"}]
            """
        let text = try ScheduleExporter.exportIcsOrThrow(table(timeJson), [course(startNode: 1)])
        let dtstart = try XCTUnwrap(text.components(separatedBy: "\r\n").first { $0.hasPrefix("DTSTART:") })
        let dtend = try XCTUnwrap(text.components(separatedBy: "\r\n").first { $0.hasPrefix("DTEND:") })
        XCTAssertTrue(dtstart.hasSuffix("T080000"), "第1节应取08:00, 不是第0节的07:00, got: \(dtstart)")
        XCTAssertTrue(dtend.hasSuffix("T084500"), "第1节应取08:45, 不是第0节的07:45, got: \(dtend)")
    }
}
