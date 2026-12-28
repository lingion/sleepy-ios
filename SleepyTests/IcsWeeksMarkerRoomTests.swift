// IcsWeeksMarkerRoomTests.swift — ← 安卓 v1.1.3 ScheduleParser.kt SlotKey.markedRoom 对齐
//
// 覆盖: 两门指定周次(type=3)课, 课名/星期/节次/教师/周次集合完全相同, 只有教室不同,
// 回导后必须还原成两门课, 不能因为 weeksMarker 相同就被合并成一门、丢掉一门。

import XCTest
@testable import Sleepy

final class IcsWeeksMarkerRoomTests: XCTestCase {

    func testTwoSelectedWeeksCoursesWithSameWeeksButDifferentRoomsStaySeparate() throws {
        let table = TimeTableEntity(name: "t", startDate: "2026-02-23", id: 1)
        var courseA = CourseEntity(groupId: "", tableId: 1, courseName: "创新实践", teacher: "王老师",
                                   room: "A101", day: 2, startNode: 1, step: 1,
                                   startWeek: 3, endWeek: 7, type: 3, color: "#FF6750A4", id: 1)
        courseA.selectedWeeks = "3,5,7"
        var courseB = CourseEntity(groupId: "", tableId: 1, courseName: "创新实践", teacher: "王老师",
                                   room: "B202", day: 2, startNode: 1, step: 1,
                                   startWeek: 3, endWeek: 7, type: 3, color: "#FF6750A4", id: 2)
        courseB.selectedWeeks = "3,5,7"
        let text = try ScheduleExporter.exportIcsOrThrow(table, [courseA, courseB])
        XCTAssertEqual(text.components(separatedBy: "BEGIN:VEVENT").count - 1, 6,
                       "两门课各 3 周, 导出应是 6 条 VEVENT")

        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        XCTAssertEqual(parsed.courses.count, 2, "教室不同的两门指定周次课回导后不能被合并成一门")
        XCTAssertEqual(Set(parsed.courses.map(\.room)), Set(["A101", "B202"]))
        for c in parsed.courses {
            XCTAssertEqual(c.type, 3)
            XCTAssertEqual(c.explicitWeeks(), Set([3, 5, 7]))
            XCTAssertEqual(c.teacher, "王老师")
        }
    }
}
