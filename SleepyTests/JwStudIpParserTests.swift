// JwStudIpParserTests.swift — ← 原版本 JwStudIpParserTest.kt (逐用例移植)
//
// 夹具 JSON 的 start/end/content/title 字段格式核实自 Stud.IP 自家 trunk 镜像
// tleilax/studip-trunk 的 Schedule.php/schedule.php；本仓库没有用真实 Stud.IP
// 账号截取过响应，详见 JwStudIpParser 文件头注释「已知限制」。

import XCTest
@testable import Sleepy

final class JwStudIpParserTests: XCTestCase {

    private static let wrappedZeroBased = """
        {
          "sleepyStudIp": true, "semesterBegin":1694390400, "semesterEnd":1702853999,
          "schedule": {
            "0": {
              "e1": {"start":1000,"end":1130,
                "content":"01-123 Einführung in die Informatik (Mustermann, Weber et al.)",
                "title":"Vorlesung(Raum 101)", "color":"#4e89c1", "type":"sem"}
            },
            "2": {
              "e2": {"start":1400,"end":1530,
                "content":"Seminar Datenbanken (Lehmann)",
                "title":"Seminar", "color":"#4e89c1", "type":"sem"},
              "e3": {"start":1600,"end":1700,
                "content":"99-000 Vorgemerkt (Niemand)",
                "title":"Vorlesung(Raum 999)", "color":"#4e89c1", "type":"virtual"}
            }
          }
        }
        """

    private static let rawSchedule = """
        {
          "4": {
            "e1": {"start":915,"end":1045,
              "content":"Praktikum Softwaretechnik (Prof. Fischer, Dr. Wagner et al.)",
              "title":"Praktikum(Hörsaal 1), (Labor 2)", "color":"#ff0000", "type":"sem"}
          }
        }
        """

    func testParsesWrappedZeroBasedScheduleFiltersVirtualAndSplitsContentTitle() throws {
        let courses = try JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, Self.wrappedZeroBased).generateCourseList()
        XCTAssertEqual(courses, [
            JwCourse(name: "Einführung in die Informatik", room: "Raum 101", teacher: "Mustermann, Weber et al.",
                day: 1, startNode: 1, endNode: 2, startWeek: 1, endWeek: 14, type: 0,
                startTime: "10:00", endTime: "11:30"),
            JwCourse(name: "Seminar Datenbanken", room: "", teacher: "Lehmann",
                day: 3, startNode: 1, endNode: 2, startWeek: 1, endWeek: 14, type: 0,
                startTime: "14:00", endTime: "15:30"),
        ])
    }

    func testSparseDaysAndMondayArrayUseCoreNumbering() throws {
        let bucket = #"{"id":{"start":915,"end":1045,"content":"Mathe","title":"","type":"sem"}}"#
        func parse(_ schedule: String) throws -> [JwCourse] {
            try JwStudIpParser(
                "{\"sleepyStudIp\":true,\"semesterBegin\":1694390400,\"semesterEnd\":1702853999,\"schedule\":\(schedule)}"
            ).generateCourseList()
        }
        XCTAssertEqual(try XCTUnwrap(try parse(#"{"1":[],"2":\#(bucket)}"#).first).day, 3)
        XCTAssertEqual(try XCTUnwrap(try parse("[\(bucket)]").first).day, 1)
        XCTAssertEqual(try XCTUnwrap(try parse(#"{"6":\#(bucket)}"#).first).day, 7)
        XCTAssertTrue(try parse(#"{"7":\#(bucket)}"#).isEmpty)
        XCTAssertTrue(try parse(#"{"0":\#(bucket),"7":[]}"#).isEmpty)
    }

    func testMissingDatesAndRawSchedulesAreRejected() throws {
        XCTAssertTrue(try JwStudIpParser(Self.rawSchedule).generateCourseList().isEmpty)
        let missing = "{\"sleepyStudIp\":true,\"schedule\":\(Self.rawSchedule)}"
        XCTAssertTrue(try JwStudIpParser(missing).generateCourseList().isEmpty)
        XCTAssertEqual(JwSourceCalendar.resolveStartDate(missing, JwProtocol.TYPE_STUDIP, capturedDate: "2026-09-07"), "")
        XCTAssertEqual(JwSourceCalendar.resolveWeekCount(missing, JwProtocol.TYPE_STUDIP), 0)
    }

    func testSemesterBoundsWrittenAsStringsAreRejected() throws {
        let quoted = "{\"sleepyStudIp\":true,\"schedule\":\(Self.rawSchedule)," +
            "\"semesterBegin\":\"1711753200\",\"semesterEnd\":\"1712872799\"}"
        XCTAssertEqual(JwStudIpParser(quoted).confidenceValue, 0)
        XCTAssertTrue(try JwStudIpParser(quoted).generateCourseList().isEmpty)
    }

    func testClipsPartialWeeksAcrossBerlinSummerTimeChange() throws {
        let json = "{\"sleepyStudIp\":true,\"schedule\":\(Self.rawSchedule)," +
            "\"semesterBegin\":1711753200,\"semesterEnd\":1712872799}"
        let course = try XCTUnwrap(try JwStudIpParser(json).generateCourseList().first)
        XCTAssertEqual(JwSourceCalendar.resolveStartDate(json, JwProtocol.TYPE_STUDIP, capturedDate: "2026-09-07"), "2024-03-25")
        XCTAssertEqual(JwSourceCalendar.resolveWeekCount(json, JwProtocol.TYPE_STUDIP), 3)
        XCTAssertEqual(course.room, "Hörsaal 1/Labor 2")
        XCTAssertEqual(course.day, 5)
        XCTAssertEqual(course.startWeek, 2)
        XCTAssertEqual(course.endWeek, 2)
    }

    func testComputesRealWeekCountWhenSemesterBoundsProvided() throws {
        let begin = 1_694_383_200
        let end = 1_702_853_999
        let json = """
            {"sleepyStudIp":true,"schedule":{"0":{"e1":{"start":800,"end":930,
              "content":"Mathematik I (Prof. Klein)","title":"(Raum A)","type":"sem"}}},
             "semesterBegin":\(begin),"semesterEnd":\(end)}
            """
        let course = try XCTUnwrap(try JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, json).generateCourseList().first)
        XCTAssertEqual(JwSourceCalendar.resolveStartDate(json, JwProtocol.TYPE_STUDIP, capturedDate: ""), "2023-09-11")
        XCTAssertEqual(course.startWeek, 1)
        XCTAssertEqual(course.endWeek, 14)
    }

    func testRejectsInvalidTimesAndMalformedJsonGracefully() throws {
        let badTime = """
            {"sleepyStudIp":true,"semesterBegin":1694390400,"semesterEnd":1702853999,"schedule":{"0":{"e1":{
                "start":2500,"end":2600,"content":"X (Y)","title":"(Z)","type":"sem"}}}}
            """
        XCTAssertTrue(try JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, badTime).generateCourseList().isEmpty)
        XCTAssertTrue(try JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, "not json at all").generateCourseList().isEmpty)
        XCTAssertTrue(try JwParserRegistry.parserFor(JwProtocol.TYPE_STUDIP, "{}").generateCourseList().isEmpty)
    }

    func testConfidenceRequiresDatedWrapper() {
        XCTAssertEqual(JwStudIpParser(Self.wrappedZeroBased).confidenceValue, 90)
        XCTAssertEqual(JwStudIpParser(Self.rawSchedule).confidenceValue, 0)
        XCTAssertEqual(JwStudIpParser(#"{"foo":"bar"}"#).confidenceValue, 0)
        XCTAssertEqual(JwStudIpParser("<html></html>").confidenceValue, 0)
    }

    func testSplitContentHandlesMissingNumberPrefixAndMissingTeacherParens() {
        XCTAssertTrue(JwStudIpParser.splitContent("Mathe (Prof. X)") == ("Mathe", "Prof. X"))
        XCTAssertTrue(JwStudIpParser.splitContent("01-9 Mathe (Prof. X)") == ("Mathe", "Prof. X"))
        XCTAssertTrue(JwStudIpParser.splitContent("Mathe") == ("Mathe", ""))
    }

    func testExtractRoomsJoinsMultipleParenGroupsAndHandlesEmptyTitle() {
        XCTAssertEqual(JwStudIpParser.extractRooms("Vorlesung(Raum A), (Raum B)"), "Raum A/Raum B")
        XCTAssertEqual(JwStudIpParser.extractRooms("Vorlesung"), "")
        XCTAssertEqual(JwStudIpParser.extractRooms(""), "")
    }
}
