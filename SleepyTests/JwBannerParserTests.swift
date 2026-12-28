// JwBannerParserTests.swift — ← 原版本 JwBannerParserTest.kt (逐用例移植)
//
// Ellucian Banner（美/加高校）自助服务个人课表解析器契约锁。

import XCTest
@testable import Sleepy

final class JwBannerParserTests: XCTestCase {

    private func detail(_ name: String, _ status: String = "**Registered**") -> String {
        """
        <table summary="schedule course detail"><caption>\(name) - TEST 100 - 001</caption>
        <tr><td>202309</td><td>12345</td><td>\(status)</td><td>Smith</td>
        <td>Standard</td><td>3.000</td><td>Undergraduate</td><td>Campus</td></tr></table>
        """
    }

    private func meetings(_ rows: String) -> String {
        "<table summary=\"scheduled meeting times\">\(rows)</table>"
    }

    private let lecture = """
        <tr><td>10:00 am - 10:50 am</td><td>MWF</td><td>Hall</td>
            <td>Sep 06, 2023 - Sep 12, 2023</td><td>Lecture</td><td></td></tr>
        """

    private static let fixture = """
        <html><body>
        <table summary="This layout table is used to present the schedule course detail">
          <caption>Introduction to Programming. - COMP 202 - 001</caption>
          <tr><td>202309</td><td>12345</td><td>**Registered** on Aug 15, 2023</td><td>Smith, John</td>
              <td>Standard Letter-Graded</td><td>3.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
        </table>
        <table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
          <tr><td>10:00 am - 10:50 am</td><td>MWF</td><td>Burnside Hall 1B39</td>
              <td>Sep 04, 2023 - Dec 08, 2023</td><td>Lecture</td><td>Smith, John</td></tr>
        </table>

        <table summary="This layout table is used to present the schedule course detail">
          <caption>Calculus II. - MATH 141 - 002</caption>
          <tr><td>202309</td><td>23456</td><td>**Registered** on Aug 10, 2023</td><td></td><td></td>
              <td>Lee, Anna</td><td>Standard Letter-Graded</td><td>4.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
        </table>
        <table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
          <tr><td>1:05 pm - 2:25 pm</td><td>TR</td><td>Leacock 132</td>
              <td>Sep 05, 2023 - Oct 19, 2023</td><td>Lecture</td><td>Lee, Anna</td></tr>
        </table>

        <table summary="This layout table is used to present the schedule course detail">
          <caption>Organic Chemistry. - CHEM 212 - 001</caption>
          <tr><td>202309</td><td>34567</td><td>Waitlisted on Aug 20, 2023</td><td>Nguyen, T.</td>
              <td>Standard Letter-Graded</td><td>4.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
        </table>
        <table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
          <tr><td>09:35 am - 10:55 am</td><td>TR</td><td>Otto Maass 10</td>
              <td>Sep 05, 2023 - Dec 07, 2023</td><td>Lecture</td><td>Nguyen, T.</td></tr>
        </table>

        <table summary="This layout table is used to present the schedule course detail">
          <caption>Independent Study. - HIST 480 - 001</caption>
          <tr><td>202309</td><td>45678</td><td>**Registered** on Aug 18, 2023</td><td>Patel, R.</td>
              <td>Satisfactory/Unsatisfactory</td><td>1.000</td><td>Undergraduate</td><td>Downtown Campus</td></tr>
        </table>
        <table summary="This table lists the scheduled meeting times and assigned instructors for this class..">
          <tr><td>TBA</td><td>F</td><td>TBA</td>
              <td>Sep 11, 2023 - Dec 01, 2023</td><td>Independent Study</td><td>Patel, R.</td></tr>
        </table>
        </body></html>
        """

    func testParsesRegisteredCoursesSplitsMultiDayAndComputesRelativeWeeks() throws {
        let courses = try JwParserRegistry.parserFor(JwProtocol.TYPE_BANNER, Self.fixture).generateCourseList()
        XCTAssertEqual(courses, [
            JwCourse(name: "Introduction to Programming", room: "Burnside Hall 1B39", teacher: "Smith, John",
                day: 1, startNode: 1, endNode: 2, startWeek: 1, endWeek: 14,
                startTime: "10:00", endTime: "10:50", credit: 3, note: "Lecture"),
            JwCourse(name: "Introduction to Programming", room: "Burnside Hall 1B39", teacher: "Smith, John",
                day: 3, startNode: 1, endNode: 2, startWeek: 1, endWeek: 14,
                startTime: "10:00", endTime: "10:50", credit: 3, note: "Lecture"),
            JwCourse(name: "Introduction to Programming", room: "Burnside Hall 1B39", teacher: "Smith, John",
                day: 5, startNode: 1, endNode: 2, startWeek: 1, endWeek: 14,
                startTime: "10:00", endTime: "10:50", credit: 3, note: "Lecture"),
            JwCourse(name: "Calculus II", room: "Leacock 132", teacher: "Lee, Anna",
                day: 2, startNode: 1, endNode: 2, startWeek: 1, endWeek: 7,
                startTime: "13:05", endTime: "14:25", credit: 4, note: "Lecture"),
            JwCourse(name: "Calculus II", room: "Leacock 132", teacher: "Lee, Anna",
                day: 4, startNode: 1, endNode: 2, startWeek: 1, endWeek: 7,
                startTime: "13:05", endTime: "14:25", credit: 4, note: "Lecture"),
        ])
    }

    func testConfidenceAndMatchedFeaturesRequireBothBannerAnchorTables() throws {
        let parser = JwBannerParser(Self.fixture)
        XCTAssertEqual(parser.confidenceValue, 90)
        XCTAssertEqual(parser.matchedFeatureList, ["banner:course-detail-table", "banner:meeting-times-table"])

        let onlyCourseTable = """
        <table summary="This layout table is used to present the schedule course detail"><caption>X. - Y 1 - 1</caption><tr><td>1</td></tr></table>
        """
        XCTAssertEqual(JwBannerParser(onlyCourseTable).confidenceValue, 55)
        XCTAssertTrue(try JwBannerParser(onlyCourseTable).generateCourseList().isEmpty)

        XCTAssertEqual(JwBannerParser("<html><body>not banner at all</body></html>").confidenceValue, 0)
    }

    func testMissingScheduleDoesNotStealNextCoursesRows() throws {
        let lab = lecture.replacingOccurrences(of: "MWF", with: "T").replacingOccurrences(of: "Hall", with: "Lab")
        let html = detail("Missing") + detail("Science") + meetings(lecture + lab)
        let courses = try JwBannerParser(html).generateCourseList()
        XCTAssertEqual(Array(Set(courses.map { $0.name })), ["Science"])
        XCTAssertEqual(courses.map { $0.room }, ["Hall", "Hall", "Hall", "Lab"])
        XCTAssertTrue(courses.allSatisfy { $0.teacher == "Smith" })
    }

    func testClipsEachWeekdayToTheInclusiveDateRange() throws {
        let courses = try JwBannerParser(detail("Science") + meetings(lecture)).generateCourseList()
        XCTAssertEqual(courses.map { [$0.day, $0.startWeek, $0.endWeek] }, [[1, 2, 2], [3, 1, 1], [5, 1, 1]])
    }

    func testParsesSaintMarysTypeColumnAndDayFirstDates() throws {
        let row = """
        <tr><td>Class</td><td>4:00 pm - 5:15 pm</td><td>TR</td>
            <td>Loyola Academic 273</td><td>03-SEP-2014 - 18-DEC-2014</td>
            <td>Lecture</td><td>Corrigan (P)</td></tr>
        """
        let html = detail("Business") + meetings(row)
        let parser = JwBannerParser(html)
        XCTAssertEqual(JwSourceCalendar.resolveStartDate(html, JwProtocol.TYPE_BANNER, capturedDate: "2020-01-01"), "2014-09-01")
        let courses = try parser.generateCourseList()
        let tuesday = JwCourse(name: "Business", room: "Loyola Academic 273", teacher: "Corrigan",
            day: 2, startNode: 1, endNode: 2, startWeek: 2, endWeek: 16,
            startTime: "16:00", endTime: "17:15", credit: 3, note: "Lecture")
        let thursday = JwCourse(name: "Business", room: "Loyola Academic 273", teacher: "Corrigan",
            day: 4, startNode: 1, endNode: 2, startWeek: 1, endWeek: 16,
            startTime: "16:00", endTime: "17:15", credit: 3, note: "Lecture")
        XCTAssertEqual(courses, [tuesday, thursday])
    }

    func testLimitsBothSingleRowsAndTheCombinedScheduleTo366Weeks() throws {
        var components = DateComponents(); components.year = 2023; components.month = 9; components.day = 4
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let monday = calendar.date(from: components)!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM dd, uuuu"
        let lastSunday = formatter.string(from: calendar.date(byAdding: .day, value: 366 * 7 - 1, to: monday)!)
        let tooLate = formatter.string(from: calendar.date(byAdding: .day, value: 366 * 7, to: monday)!)
        func row(_ start: String, _ end: String) -> String {
            lecture.replacingOccurrences(of: "MWF", with: "M")
                .replacingOccurrences(of: "Sep 06, 2023 - Sep 12, 2023", with: "\(start) - \(end)")
        }
        let valid = row("Sep 04, 2023", lastSunday)
        let invalid = row("Sep 04, 2023", tooLate)
        let html = detail("Science") + meetings(valid + invalid)
        let onlyValid = try XCTUnwrap(try JwBannerParser(html).generateCourseList().first)
        XCTAssertEqual(try JwBannerParser(html).generateCourseList().count, 1)
        XCTAssertEqual(onlyValid.endWeek, 366)
        XCTAssertEqual(JwSourceCalendar.resolveStartDate(html, JwProtocol.TYPE_BANNER, capturedDate: ""), "2023-09-04")
        for rows in [invalid, valid + row(tooLate, tooLate)] {
            let rejected = detail("Science") + meetings(rows)
            XCTAssertTrue(try JwBannerParser(rejected).generateCourseList().isEmpty)
            XCTAssertEqual(JwSourceCalendar.resolveStartDate(rejected, JwProtocol.TYPE_BANNER, capturedDate: ""), "")
        }
    }

    func testReadsEveryRowAndResetsTheCourseAtAnInactiveDetail() throws {
        let lab = lecture.replacingOccurrences(of: "MWF", with: "T").replacingOccurrences(of: "Hall", with: "Lab")
        let html = detail("Science", "Web Registered on Aug 01, 2023") + meetings(lecture + lab) +
            detail("Inactive", "Pending") + meetings(lab.replacingOccurrences(of: "Lab", with: "Other"))
        let courses = try JwBannerParser(html).generateCourseList()
        XCTAssertEqual(courses.map { $0.room }, ["Hall", "Hall", "Hall", "Lab"])
        XCTAssertEqual(courses.map { $0.day }, [1, 3, 5, 2])
    }

    func testNestedTablesDoNotChangeTheCellCountOrAddMeetings() throws {
        let nestedDetail = detail("Science").replacingOccurrences(
            of: "<td>Campus</td>", with: "<td>Campus<table><tr><td>Note</td></tr></table></td>")
        let nestedMeeting = lecture.replacingOccurrences(
            of: "<td>Hall</td>", with: "<td>Hall<table>\(lecture.replacingOccurrences(of: "MWF", with: "T"))</table></td>")
        XCTAssertEqual(try JwBannerParser(nestedDetail + meetings(lecture)).generateCourseList().map { $0.day }, [1, 3, 5])
        XCTAssertEqual(try JwBannerParser(detail("Science") + meetings(nestedMeeting)).generateCourseList().map { $0.day },
            [1, 3, 5])
    }

    func testReadsMeetingRowsInsideHeadAndFootSections() throws {
        let html = detail("Science")
            + meetings("<thead>\(lecture.replacingOccurrences(of: "MWF", with: "M"))</thead>"
                + "<tbody>\(lecture.replacingOccurrences(of: "MWF", with: "W"))</tbody>"
                + "<tfoot>\(lecture.replacingOccurrences(of: "MWF", with: "F"))</tfoot>")
        XCTAssertEqual(try JwBannerParser(html).generateCourseList().map { $0.day }, [1, 3, 5])
    }

    func testExcludesUnregisteredAndUnscheduledRowsBeforeChoosingWeekOne() throws {
        for status in ["Pending", "Not Registered", "Waitlisted", "Dropped", ""] {
            XCTAssertTrue(try JwBannerParser(detail("Pending", status) + meetings(lecture)).generateCourseList().isEmpty,
                "status=\(status)")
        }
        let early = lecture.replacingOccurrences(of: "Sep 06", with: "Aug 01")
        let rows = early.replacingOccurrences(of: "MWF", with: "TBA")
            + early.replacingOccurrences(of: "10:00 am - 10:50 am", with: "TBA")
            + early.replacingOccurrences(of: "10:00 am", with: "13:00 am")
            + early.replacingOccurrences(of: "10:00 am", with: "11:00 am")
            + early.replacingOccurrences(of: "Aug 01", with: "Feb 30")
            + lecture.replacingOccurrences(of: "Sep 12", with: "Sep 06")
        let course = try XCTUnwrap(try JwBannerParser(detail("Science") + meetings(rows)).generateCourseList().first)
        XCTAssertEqual(try JwBannerParser(detail("Science") + meetings(rows)).generateCourseList().count, 1)
        XCTAssertEqual(course.day, 3)
        XCTAssertEqual(course.startWeek, 1)
        XCTAssertTrue(course.hasActualTime)
    }
}
