// IcsMissingNodeFallbackTests.swift — ← 安卓 v1.1.3 ScheduleExporter.kt::exportIcs
// `val missing = !own && (nodeStart == null || nodeEnd == null)` + 整体兜底 08:00-09:00 语义
//
// 覆盖: 课程跨到的节次只要有一端在作息表里查不到, 开始和结束必须一起退回兜底
// 时间, 不能"查到的那端用真实时间、查不到的那端用兜底时间"各凑一半。

import XCTest
@testable import Sleepy

final class IcsMissingNodeFallbackTests: XCTestCase {

    /// 作息只到第 3 节, 课程占第 3-4 节(跨到作息表没有的第 4 节):
    /// 第 3 节本身能查到真实时间(10:00), 但因为第 4 节缺失, 开始和结束都必须
    /// 整体退回 08:00-09:00, 不能写出"开始 10:00、结束兜底 09:00"这种结束早于
    /// 开始的事件。
    func testCourseSpanningIntoMissingNodeFallsBackOnBothEnds() throws {
        let timeJson = """
            [{"node":1,"start":"08:00","end":"08:45"},
             {"node":2,"start":"08:55","end":"09:40"},
             {"node":3,"start":"10:00","end":"10:45"}]
            """
        var table = TimeTableEntity(name: "t", startDate: "2026-02-23", maxWeek: 1,
                                    nodesPerDay: 3, timeJson: timeJson)
        table.id = 1
        let course = CourseEntity(groupId: "", tableId: 1, courseName: "课", teacher: "", room: "",
                                  day: 1, startNode: 3, step: 2, startWeek: 1, endWeek: 1, type: 0,
                                  color: "#FF6750A4", id: 0)
        let text = try ScheduleExporter.exportIcsOrThrow(table, [course])
        // 导出已改用 CRLF 换行(RFC 5545), 按 "\n" 切行会在行尾留一个 "\r",
        // 使 hasSuffix 的时间断言失配; Swift 把 "\r\n" 当一个字符, 按它切。
        let dtstart = try XCTUnwrap(text.components(separatedBy: "\r\n").first { $0.hasPrefix("DTSTART:") })
        let dtend = try XCTUnwrap(text.components(separatedBy: "\r\n").first { $0.hasPrefix("DTEND:") })
        XCTAssertTrue(dtstart.hasSuffix("T080000"), "第4节缺失时开始也必须整体退回兜底, got: \(dtstart)")
        XCTAssertTrue(dtend.hasSuffix("T090000"), "第4节缺失时结束必须是兜底 09:00, got: \(dtend)")
        XCTAssertTrue(text.contains("X-SLEEPY-NO-TIME:TRUE"), "兜底时间必须标记, 回导时不得收进节次表")
    }
}
