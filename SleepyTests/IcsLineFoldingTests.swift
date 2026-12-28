// IcsLineFoldingTests.swift — ← 安卓 v1.1.3 ScheduleExporter.kt::appendFolded 对齐
//
// 覆盖: 导出的 ICS 按 UTF-8 字节每行最多 75 字节折行(续行以一个空格开头,
// 不拆开一个码点), 行尾统一 CRLF; 含长中文课名/备注与 emoji 的课程往返后
// 内容逐字相同。

import XCTest
@testable import Sleepy

final class IcsLineFoldingTests: XCTestCase {

    func testLongChineseNameAndNoteFoldsUnder75BytesAndRoundTripsExactly() throws {
        let longName = String(repeating: "超长选修课程名称测试用例", count: 6) + "🎉📚✨"
        let longNote = String(repeating: "备注内容需要很长很长才能触发折行逻辑", count: 5) + "😀"
        let table = TimeTableEntity(name: "t", startDate: "2026-02-23", id: 1)
        let course = CourseEntity(groupId: "", tableId: 1, courseName: longName, teacher: "张老师",
                                  room: "A101", note: longNote, day: 1, startNode: 1, step: 2,
                                  startWeek: 1, endWeek: 1, type: 0, color: "#FF6750A4", id: 0)
        let text = try ScheduleExporter.exportIcsOrThrow(table, [course])

        XCTAssertTrue(text.contains("\r\n"), "导出的 ICS 必须用 CRLF 行尾")
        XCTAssertFalse(text.contains("\r\n\r"), "不应出现多余的裸换行")
        for physicalLine in text.components(separatedBy: "\r\n") where !physicalLine.isEmpty {
            XCTAssertLessThanOrEqual(physicalLine.utf8.count, 75,
                "每条物理行(含折行续行)不得超过 75 字节: \(physicalLine)")
        }
        // 续行必须以一个空格开头(RFC 5545 §3.1 折行约定): 不是已知属性起始关键字的
        // 物理行, 就必须是上一行的折行续行。
        let knownStarts = ["BEGIN:", "END:", "VERSION:", "PRODID:", "CALSCALE:", "METHOD:",
                           "X-WR-CALNAME:", "X-SLEEPY-", "UID:", "DTSTAMP:", "DTSTART:",
                           "DTEND:", "RRULE:", "SUMMARY:", "LOCATION:", "DESCRIPTION:"]
        for rawLine in text.components(separatedBy: "\r\n").dropFirst() where !rawLine.isEmpty {
            if !knownStarts.contains(where: { rawLine.hasPrefix($0) }) {
                XCTAssertTrue(rawLine.hasPrefix(" "), "续行必须以空格开头: \(rawLine)")
            }
        }

        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        XCTAssertEqual(parsed.courses.map(\.courseName), [longName], "超长课程名回导后必须逐字相同")
        XCTAssertEqual(parsed.courses.map(\.note), [longNote], "超长备注(含 emoji)回导后必须逐字相同")
        XCTAssertEqual(parsed.courses.map(\.teacher), ["张老师"])
        XCTAssertEqual(parsed.courses.map(\.room), ["A101"])
    }
}
