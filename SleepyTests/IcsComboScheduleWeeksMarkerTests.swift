// IcsComboScheduleWeeksMarkerTests.swift
//
// 覆盖: 没有调休、只是组合作息(hasDatedBells)把每周事件展开成逐日单次事件时,
// 指定周次(type=3)的课也要带上 X-SLEEPY-WEEKS, 回导后仍是一门 type=3 课,
// 不能因为展开成了单日事件就丢掉"指定周次"身份、被按普通周课重新聚合。

import XCTest
@testable import Sleepy

final class IcsComboScheduleWeeksMarkerTests: XCTestCase {

    func testSelectedWeeksCourseKeepsWeeksMarkerUnderComboScheduleWithoutTransfers() throws {
        let table = TimeTableEntity(name: "t", startDate: "2026-09-07", maxWeek: 10, id: 1)
        let period = PeriodTableEntity(name: "Autumn", nodesPerDay: 2,
            timeJson: #"[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"09:00","end":"09:45"}]"#,
            comboScheduleJson: """
            {"publicSchedules":[{"name":"Late start","startDate":"2026-09-21","endDate":"2026-09-21",
              "timeSlots":[{"number":1,"startTime":"08:30","endTime":"09:00"}]}]}
            """)
        var course = CourseEntity(groupId: "", tableId: 1, courseName: "创新讲座", teacher: "",
                                  room: "", day: 1, startNode: 1, step: 1,
                                  startWeek: 2, endWeek: 4, type: 3, color: "#FF6750A4", id: 0)
        course.selectedWeeks = "2,4"

        let text = try ScheduleExporter.exportIcsOrThrow(table, [course], periodTable: period)
        // escapeIcs 会把周次列表里的逗号转义成 "\,"(逐字符对齐安卓
        // ScheduleExporter.kt escapeIcs), 断言要写转义后的样子。
        XCTAssertTrue(text.contains("X-SLEEPY-WEEKS:2\\,4"),
                      "没有调休, 只是组合作息展开, 指定周次的课也要带 X-SLEEPY-WEEKS(逗号已转义): \(text)")

        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        XCTAssertEqual(parsed.courses.count, 1, "不能被拆/并成不止一门")
        let c = try XCTUnwrap(parsed.courses.first)
        XCTAssertEqual(c.type, 3)
        XCTAssertEqual(c.explicitWeeks(), Set([2, 4]))
    }

    /// 真正有调休时保持与安卓一致: 不带 X-SLEEPY-WEEKS(回导靠 (课名,星期,节次,教师,备注)
    /// 聚合还原周次区间, 这是本端既有行为, 这里只确认没有被item5的改动意外带上标记)。
    func testSelectedWeeksCourseStillHasNoWeeksMarkerWhenTransfersPresent() throws {
        let table = TimeTableEntity(name: "t", startDate: "2026-09-07", maxWeek: 10, id: 1)
        var course = CourseEntity(groupId: "", tableId: 1, courseName: "创新讲座", teacher: "",
                                  room: "", day: 1, startNode: 1, step: 1,
                                  startWeek: 2, endWeek: 4, type: 3, color: "#FF6750A4", id: 0)
        course.selectedWeeks = "2,4"
        let transfer = HolidayTransferEntry(sourceDate: try XCTUnwrap(CourseOccurrences.parseDate("2026-09-14")),
            targetDate: try XCTUnwrap(CourseOccurrences.parseDate("2026-09-20")), segmentId: "holiday")

        let text = try ScheduleExporter.exportIcsOrThrow(table, [course], transfers: [transfer])
        XCTAssertFalse(text.contains("X-SLEEPY-WEEKS:"), "有调休时必须和安卓一致, 不带周次标记: \(text)")
    }
}
