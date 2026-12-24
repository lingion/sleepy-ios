import XCTest
import ZIPFoundation
@testable import Sleepy

final class AlignmentV1069Tests: XCTestCase {

    // MARK: - #511 Explicit Selected Weeks & Round-Trip

    func testCourseEntityExplicitWeeksAndInWeek() {
        let course = CourseEntity(
            groupId: "g1", tableId: 1, courseName: "Math",
            day: 1, startNode: 1, step: 2,
            startWeek: 3, endWeek: 9, type: 3, color: "#FF6750A4",
            selectedWeeks: "3,5,7,8,9"
        )
        XCTAssertEqual(course.explicitWeeks(), [3, 5, 7, 8, 9])
        XCTAssertTrue(course.inWeek(3))
        XCTAssertFalse(course.inWeek(4))
        XCTAssertTrue(course.inWeek(5))
        XCTAssertFalse(course.inWeek(6))
        XCTAssertTrue(course.inWeek(8))
    }

    func testSleepyNativeExplicitWeeksRoundTrip() {
        let spec = SleepyNativeFormat.parseWeekSpec("3,5,7-9定")
        XCTAssertEqual(spec?.start, 3)
        XCTAssertEqual(spec?.end, 9)
        XCTAssertEqual(spec?.type, 3)
        XCTAssertEqual(spec?.selected, [3, 5, 7, 8, 9])
        XCTAssertEqual(SleepyNativeFormat.weekSpecToToken(3, 9, 3, selected: [3, 5, 7, 8, 9]), "3,5,7-9定")
        // Contiguous explicit selection preserves comma form so it does not degrade to a range token
        XCTAssertEqual(SleepyNativeFormat.weekSpecToToken(3, 5, 3, selected: [3, 4, 5]), "3,4,5定")
    }

    // MARK: - #513 ConflictDetailReporter Explicit Weeks & Redaction

    func testConflictDetailReporterUsesExplicitWeeks() {
        let a = CourseEntityLite(
            courseName: "A", day: 1, startNode: 1, step: 2,
            startWeek: 3, endWeek: 9, type: 3, selectedWeeks: "3,5,7,9"
        )
        let b = CourseEntityLite(
            courseName: "B", day: 1, startNode: 1, step: 2,
            startWeek: 4, endWeek: 8, type: 0
        )
        let details = ConflictDetailReporter.draftConflictDetails(
            drafts: [a], stored: [b], dayNames: ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        )
        XCTAssertEqual(details.count, 1)
        XCTAssertEqual(details[0].weekText, "第5,7周")
    }

    func testJwCaptureDumpRedactsCookiesAndJsonSecrets() {
        XCTAssertEqual(JwCaptureDump.redactCookies("JSESSIONID=abc123; route=xyz"), "JSESSIONID=<redacted>; route=<redacted>")
        let redacted = JwCaptureDump.redactJsonSecrets(#"{"token":"secret-123","url":"https://jw.edu.cn/kb?ticket=ST-999&week=1"}"#)
        XCTAssertFalse(redacted.contains("secret-123"))
        XCTAssertFalse(redacted.contains("ST-999"))
        XCTAssertTrue(redacted.contains("<redacted>"))
    }

    // 排查包里的网络日志、控制台与链接清单同样不带凭据值。
    func testJwCaptureDumpRedactsNetlogConsoleAndLinks() throws {
        let session = JwDiagnosticSession.shared
        session.resetSession()
        defer { session.resetSession() }
        session.recordRequest(method: "GET", url: "https://jw.edu.cn/sso?ticket=ST-777&week=1",
                              status: 200, mime: "text/html",
                              requestHeaders: ["Authorization": "Basic aGVsbG8="],
                              responseHeaders: ["Set-Cookie": "JSESSIONID=cookie-888; Path=/"])
        session.recordConsole(level: "log", message: "login token=console-999&ok=1 sessionid=sess-555", sourceId: nil)
        let data = try JwCaptureDump.buildZip(
            school: JwSchoolInfo(sortKey: "T", name: "测试"),
            result: FrameCaptureResult(selectedFramePath: nil, html: "", matchedAnchors: [], status: .ok),
            domInventoryJson: nil, cookiesFull: nil, storageJson: nil,
            linksJson: #"{"links":["https://jw.edu.cn/a?code=link-666"],"selects":[]}"#)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("redact-\(UUID().uuidString).zip")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try XCTUnwrap(Archive(url: url, accessMode: .read))
        var all = ""
        for name in ["netlog.txt", "console.txt", "2-inline/links.json"] {
            let entry = try XCTUnwrap(archive[name])
            var content = Data()
            _ = try archive.extract(entry) { content.append($0) }
            all += String(decoding: content, as: UTF8.self)
        }
        for secret in ["ST-777", "aGVsbG8=", "cookie-888", "console-999", "sess-555", "link-666"] {
            XCTAssertFalse(all.contains(secret), secret)
        }
        XCTAssertTrue(all.contains("week=1"))
    }

    // 运行时网络记录派生的每个文件都不带凭据值。
    func testJwCaptureDumpRedactsEveryNetworkLiveFile() throws {
        let data = try JwCaptureDump.buildZip(
            school: JwSchoolInfo(sortKey: "T", name: "测试"),
            result: FrameCaptureResult(selectedFramePath: nil, html: "", matchedAnchors: [], status: .ok),
            domInventoryJson: nil, cookiesFull: nil, storageJson: nil,
            linksJson: nil, resourceReplayJson: nil,
            networkLiveJson: #"{"live":[{"method":"GET","url":"https://jw.edu.cn/sso?ticket=ST-777&access_token=at-222&week=1","requestHeaders":{"Authorization":"Basic aGVsbG8="},"responseHeaders":{"Set-Cookie":"JSESSIONID=cookie-888","X-Auth-Token":"hdr-333","Location":"https://jw.edu.cn/home?ticket=ST-444"},"responseBody":"<a href='/kb?ticket=ST-555'>kb</a>"}]}"#)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("redact-live-\(UUID().uuidString).zip")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try XCTUnwrap(Archive(url: url, accessMode: .read))
        let names = ["4-net-live/manifest.json", "4-net-live/1.body", "6-logs/network-live.json",
                     "6-logs/all-urls.txt", "6-logs/response-headers.txt", "6-logs/capture.har"]
        for name in names {
            let entry = try XCTUnwrap(archive[name], name)
            var content = Data()
            _ = try archive.extract(entry) { content.append($0) }
            let text = String(decoding: content, as: UTF8.self)
            for secret in ["ST-777", "at-222", "aGVsbG8=", "cookie-888", "hdr-333", "ST-444", "ST-555"] {
                XCTAssertFalse(text.contains(secret), "\(name): \(secret)")
            }
        }
    }

    // 每次重置会话后, 偏移毫秒从本次会话开始计。
    func testDiagnosticSessionResetRestartsTimeOffsets() throws {
        let session = JwDiagnosticSession.shared
        session.resetSession()
        Thread.sleep(forTimeInterval: 0.5)
        session.resetSession()
        defer { session.resetSession() }
        session.recordConsole(level: "log", message: "first", sourceId: nil)
        let line = try XCTUnwrap(session.exportConsole().split(separator: "\n").first { $0.hasPrefix("+") })
        let offset = try XCTUnwrap(Int(line.dropFirst().prefix(while: \.isNumber)))
        XCTAssertLessThan(offset, 400)
    }

    // 导出新包时清掉上一次留下的压缩包。
    func testJwCaptureDumpExportRemovesEarlierPackages() throws {
        let school = JwSchoolInfo(sortKey: "T", name: "测试")
        let result = FrameCaptureResult(selectedFramePath: nil, html: "", matchedAnchors: [], status: .ok)
        guard case .ok(_, let first) = JwCaptureDump.exportDump(school: school, result: result, domInventoryJson: nil) else {
            return XCTFail("first export failed")
        }
        let stale = first.deletingLastPathComponent().appendingPathComponent("sleepy-jw-dump-old.zip")
        try Data("old".utf8).write(to: stale)
        guard case .ok(_, let second) = JwCaptureDump.exportDump(school: school, result: result, domInventoryJson: nil) else {
            return XCTFail("second export failed")
        }
        defer { try? FileManager.default.removeItem(at: second) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }

    // MARK: - #483 / #484 ECUPL Script & Activity-Bound MarshalTable

    func testEcuplScriptSupportsUnicodeIdentifierAndVarBinding() throws {
        let html = """
        <script>
        var 课表 = new CourseTable('2026-02-23', [[800, 845], [855, 940]]);
        var 活动;
        活动 = newActivity("", "张老师", "", "高等数学(MATH101)", "", "A101", "2026-02-23", 6);
        addActivityByTime(活动, 1, 800, 940);
        </script>
        """
        let courses = try JwEcuplScriptParser(html).generateCourseList()
        XCTAssertEqual(courses.count, 1)
        XCTAssertEqual(courses[0].name, "高等数学")
        XCTAssertEqual(courses[0].teacher, "张老师")
        XCTAssertEqual(courses[0].room, "A101")
        XCTAssertEqual(courses[0].startWeek, 1)
        XCTAssertEqual(courses[0].endWeek, 2)
    }

    // MARK: - #485 UndergradHtmlParser Structural Container Selection

    func testUndergradHtmlRejectsConflictingFallbackLayouts() {
        let html = """
        <html><body>
        <table>
          <tr><th>kcm</th><th>week</th><th>unit</th><th>weekly</th></tr>
          <tr><td>数学</td><td>1</td><td>1</td><td>1-8</td></tr>
        </table>
        <table>
          <tr><th>kcm</th><th>week</th><th>unit</th><th>weekly</th></tr>
          <tr><td>物理</td><td>2</td><td>3</td><td>1-8</td></tr>
        </table>
        </body></html>
        """
        let courses = JwUndergradHtmlParser(html, protocolType: "nuaajc").generateCourseList()
        XCTAssertTrue(courses.isEmpty)
    }

    // MARK: - #489 / #492 / #514 AddCourseScreen Helpers

    func testFindSameNameCourseAndWeekBounds() {
        let c1 = CourseEntity(groupId: "g1", tableId: 1, courseName: "Linear Algebra", day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 20)
        let c2 = CourseEntity(groupId: "g2", tableId: 1, courseName: "  linear   algebra ", day: 2, startNode: 3, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 10)
        let c3 = CourseEntity(groupId: "g3", tableId: 1, courseName: "LinearAlgebra", day: 3, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 5)
        let found = AddCourseScreen.findSameNameCourse([c1, c2, c3], courseName: "LINEAR ALGEBRA")
        XCTAssertEqual(found?.id, 10)

        let draft = MeetingBlockDraft(
            id: 1, days: [1], startNode: 1, step: 2, startTime: "08:00", endTime: "09:40",
            startWeek: 1, endWeek: 16, weekType: 3, selectedWeeks: [4, 6, 9]
        )
        let bounds = AddCourseScreen.weekBoundsForSave(draft)
        XCTAssertEqual(bounds.0, 4)
        XCTAssertEqual(bounds.1, 9)
    }

    // MARK: - #504 CourseList Grouping

    func testCourseListGroupingSharedVsDifferingTeacherAndRoom() {
        let shared = [
            CourseEntity(groupId: "g1", tableId: 1, courseName: "Math", teacher: "Li", room: "A101", day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 1),
            CourseEntity(groupId: "g1", tableId: 1, courseName: "Math", teacher: "Li", room: "A101", day: 3, startNode: 3, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 2),
        ]
        let diff = [
            CourseEntity(groupId: "g2", tableId: 1, courseName: "Lab", teacher: "Wang", room: "B201", day: 2, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 3),
            CourseEntity(groupId: "g2", tableId: 1, courseName: "Lab", teacher: "Zhao", room: "B202", day: 4, startNode: 5, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 4),
        ]
        let groups = groupCoursesForList(shared + diff)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first(where: { $0.name == "Math" })?.hasSharedTeacherAndRoom, true)
        XCTAssertEqual(groups.first(where: { $0.name == "Lab" })?.hasSharedTeacherAndRoom, false)
    }

    // MARK: - #512 NearestBusyDayTrigger

    func testNearestBusyDayAfterClassesVsEmptyDay() {
        let cal = DateUtils.isoCalendar
        // Monday 2026-02-23 at 19:00 (after morning class 08:00-09:40 ended)
        let now = cal.date(from: DateComponents(year: 2026, month: 2, day: 23, hour: 19, minute: 0))!
        let monCourse = CourseEntity(groupId: "g1", tableId: 1, courseName: "Mon", day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 1)
        let wedCourse = CourseEntity(groupId: "g2", tableId: 1, courseName: "Wed", day: 3, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF000000", id: 2)

        let afterClasses = WeekDisplayResolver.resolve(
            startDate: "2026-02-23", maxWeek: 16, now: now,
            courses: [monCourse, wedCourse], timeJson: TimeTableUtils.DEFAULT_TIME_JSON,
            enabled: true, trigger: .afterClasses
        )
        XCTAssertEqual(afterClasses.status, .nearestBusyDay)
        XCTAssertEqual(cal.component(.day, from: afterClasses.targetDate), 25)

        let emptyDay = WeekDisplayResolver.resolve(
            startDate: "2026-02-23", maxWeek: 16, now: now,
            courses: [monCourse, wedCourse], timeJson: TimeTableUtils.DEFAULT_TIME_JSON,
            enabled: true, trigger: .emptyDay
        )
        XCTAssertEqual(emptyDay.status, .normal)
        XCTAssertEqual(cal.component(.day, from: emptyDay.targetDate), 23)
    }
}
