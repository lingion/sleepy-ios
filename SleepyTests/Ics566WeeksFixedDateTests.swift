// Ics566WeeksFixedDateTests.swift — ← 安卓 v1.1.3 #566 ICS 格式重做对齐
// 覆盖本轮新增的 X-SLEEPY-* 字段: START-DATE(新名)/MAX-WEEK/TEACHER/WEEKS/FIXED-DATE/NO-TIME,
// 以及旧版(X-SLEEPY-STARTDATE 等)文件回导不变差的兼容性保障。

import XCTest
@testable import Sleepy

final class Ics566WeeksFixedDateTests: XCTestCase {

    private func table(_ startDate: String = "2026-02-23", maxWeek: Int = 18) -> TimeTableEntity {
        var t = TimeTableEntity(name: "t", startDate: startDate)
        t.id = 1
        t.maxWeek = maxWeek
        return t
    }

    // MARK: - 新字段名

    func testExportUsesNewFieldNamesNotLegacyStartDateName() throws {
        let course = CourseEntity(groupId: "", tableId: 1, courseName: "高数", teacher: "张三", room: "A101",
                                  day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 8, type: 0,
                                  color: "#FF6750A4", id: 0)
        let text = try ScheduleExporter.exportIcsOrThrow(table(), [course])
        XCTAssertTrue(text.contains("X-SLEEPY-START-DATE:2026-02-23"))
        XCTAssertTrue(text.contains("X-SLEEPY-MAX-WEEK:18"))
        XCTAssertTrue(text.contains("X-SLEEPY-TEACHER:张三"))
        // 旧字段名(无中间第二个连字符)不应再出现
        XCTAssertFalse(text.contains("X-SLEEPY-STARTDATE:"))
    }

    func testExportWritesTeacherAndNoteEvenWhenBlank() throws {
        let course = CourseEntity(groupId: "", tableId: 1, courseName: "自习", teacher: "", room: "",
                                  day: 1, startNode: 1, step: 1, startWeek: 1, endWeek: 1, type: 0,
                                  color: "#FF6750A4", id: 0)
        let text = try ScheduleExporter.exportIcsOrThrow(table(), [course])
        XCTAssertTrue(text.contains("X-SLEEPY-TEACHER:\n") || text.contains("X-SLEEPY-TEACHER:\r\n"),
                      "教师字段应恒写(即使为空), got: \(text.prefix(800))")
        XCTAssertTrue(text.contains("X-SLEEPY-NOTE:\n") || text.contains("X-SLEEPY-NOTE:\r\n"))
    }

    // MARK: - 指定周次(type=3): 逐周单事件 + X-SLEEPY-WEEKS

    func testExplicitWeeksRoundTripReconstructsSingleType3CourseWithMarker() throws {
        var course = CourseEntity(groupId: "", tableId: 1, courseName: "指定周课", teacher: "李四", room: "B201",
                                  day: 1, startNode: 1, step: 2, startWeek: 3, endWeek: 11, type: 3,
                                  color: "#FF6750A4", id: 9)
        let weeks = [3, 4, 7, 11]
        course.selectedWeeks = weeks.map(String.init).joined(separator: ",")

        let text = try ScheduleExporter.exportIcsOrThrow(table(), [course])
        // ICS 逗号是保留分隔符, 导出 escapeIcs(逐字符对齐安卓 ScheduleExporter.kt
        // escapeIcs: "," → "\,")会把周次列表里的逗号转义, 断言要写转义后的样子。
        XCTAssertTrue(text.contains("X-SLEEPY-WEEKS:3\\,4\\,7\\,11"), "应写指定周次标记(逗号已转义): \(text.prefix(2000))")
        // RRULE 表达不了离散周, 每周各自一条不带 RRULE 的事件
        XCTAssertFalse(text.contains("RRULE:"))
        XCTAssertEqual(text.components(separatedBy: "BEGIN:VEVENT").count - 1, weeks.count)

        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        // 带标记的事件应合并回同一门 type=3 课程, 不再按散周拆成多行
        XCTAssertEqual(parsed.courses.count, 1, "应合并为单条 type=3 课程, got: \(parsed.courses)")
        let c = try XCTUnwrap(parsed.courses.first)
        XCTAssertEqual(c.type, 3)
        XCTAssertEqual(c.teacher, "李四")
        XCTAssertEqual(c.room, "B201")
        XCTAssertEqual(c.explicitWeeks(), Set(weeks))
    }

    // MARK: - 固定日期: X-SLEEPY-FIXED-DATE 回导还原 fixedDate

    func testFixedDateRoundTripRestoresFixedDateField() throws {
        let course = CourseEntity(groupId: "", tableId: 1, courseName: "补课", teacher: "王五", room: "C305",
                                  day: 3, startNode: 1, step: 2, startWeek: 1, endWeek: 1, type: 0,
                                  color: "#FF6750A4", id: 3, fixedDate: "2026-03-04")
        let text = try ScheduleExporter.exportIcsOrThrow(table(), [course])
        XCTAssertTrue(text.contains("X-SLEEPY-FIXED-DATE:2026-03-04"))

        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        XCTAssertEqual(parsed.courses.count, 1)
        XCTAssertEqual(parsed.courses.first?.fixedDate, "2026-03-04")
        XCTAssertEqual(parsed.courses.first?.teacher, "王五")
    }

    // MARK: - 总周数声明往返

    func testDeclaredMaxWeekSurvivesRoundTripEvenWhenCoursesDoNotReachIt() throws {
        let course = CourseEntity(groupId: "", tableId: 1, courseName: "高数", teacher: "张三", room: "A101",
                                  day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 5, type: 0,
                                  color: "#FF6750A4", id: 0)
        let text = try ScheduleExporter.exportIcsOrThrow(table(maxWeek: 30), [course])
        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        XCTAssertEqual(parsed.maxWeek, 30, "声明的总周数应回导保留, 不被课程实际周数截断")
    }

    // MARK: - 教师字段优先于启发式(消歧义)

    func testTeacherFieldDisambiguatesWhenItWouldLookLikeRoomUnderOldHeuristic() throws {
        // 教师名恰好与教室文本相同 — 旧启发式(只剩一行时靠 LOCATION 判断)在这种输入上
        // 曾经可能把它误判成教室; 新字段 X-SLEEPY-TEACHER 直接声明, 不再走猜测。
        let course = CourseEntity(groupId: "", tableId: 1, courseName: "辅导", teacher: "阶梯101", room: "阶梯101",
                                  day: 2, startNode: 1, step: 1, startWeek: 1, endWeek: 1, type: 0,
                                  color: "#FF6750A4", id: 0)
        let text = try ScheduleExporter.exportIcsOrThrow(table(), [course])
        let parsed = try ScheduleParser.parse(text, defaultTableId: 1).get()
        XCTAssertEqual(parsed.courses.first?.teacher, "阶梯101")
        XCTAssertEqual(parsed.courses.first?.room, "阶梯101")
    }

    // MARK: - 旧版(本端历史导出)字段名兼容, 回导结果不变差

    func testLegacyStartDateFieldNameStillAnchorsCorrectly() throws {
        // 模拟本端历史版本导出的 ICS: 旧字段名 X-SLEEPY-STARTDATE(紧凑 8 位), 无新字段。
        let legacy = """
            BEGIN:VCALENDAR
            VERSION:2.0
            PRODID:-//Sleepy//课程表//ZH
            X-WR-CALNAME:旧版课表
            X-SLEEPY-STARTDATE:20260223
            BEGIN:VEVENT
            UID:1-1@sleepy
            DTSTAMP:20260101T000000Z
            DTSTART:20260309T080000
            DTEND:20260309T094000
            RRULE:FREQ=WEEKLY;INTERVAL=2;UNTIL=20261019T235959Z
            SUMMARY:单周课
            DESCRIPTION:第1 - 2节\\n\\n张三
            END:VEVENT
            END:VCALENDAR
            """
        let parsed = try ScheduleParser.parse(legacy, defaultTableId: 1).get()
        XCTAssertEqual(parsed.startDate, "2026-02-23")
        XCTAssertEqual(parsed.courses.map { [$0.type, $0.startWeek] }, [[1, 3]])
    }
}
