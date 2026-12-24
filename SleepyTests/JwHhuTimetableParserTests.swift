import XCTest
@testable import Sleepy

/// 河海大学本科学期网格解析器单元测试 —— 移植自原版本 JwHhuTimetableParserTest。
///
/// 数据：resources/hhu/hhu_semester_grid_synthetic.html — 纯合成示例，不含学校页面或账户数据。
final class JwHhuTimetableParserTests: XCTestCase {

    private let hhu = JwSchoolInfo(sortKey: "H", name: "河海大学", type: JwProtocol.TYPE_URP, catalogId: "H_河海大学")

    private func fixtureHtml() throws -> String {
        let bundle = Bundle(for: Self.self)
        guard let url = bundle.url(forResource: "hhu_semester_grid_synthetic", withExtension: "html", subdirectory: "resources/hhu")
            ?? bundle.url(forResource: "hhu_semester_grid_synthetic", withExtension: "html", subdirectory: "hhu") else {
            XCTFail("fixture hhu/hhu_semester_grid_synthetic.html 应打进测试 bundle")
            throw NSError(domain: "test", code: 1)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testHiddenFontsAreNotCourseNamesButVisibleFormattingIsRetained() throws {
        let html = try fixtureHtml()
        let widget = "<font style=\"color:red; DISPLAY : none ! important; margin:0\"><br>示例操作</font>"
        let withActions = html.replacingOccurrences(
            of: "<font title=\"班级\">忽略项</font>",
            with: "<font title=\"班级\">忽略项</font>\(widget)")
        XCTAssertNotEqual(html, withActions)
        let expected = try JwHhuTimetableParser(html).generateCourseList()
        XCTAssertEqual(expected.count, 8)
        let withFormatting = withActions.replacingOccurrences(
            of: "<font>例课甲</font>", with: "<font><b>例课甲</b></font>")
        XCTAssertNotEqual(withActions, withFormatting)
        XCTAssertEqual(try JwHhuTimetableParser(withFormatting).generateCourseList(), expected)
    }

    func testExistingSchoolUsesTheModernGridThroughBothImportEntrypoints() throws {
        let html = try fixtureHtml()
        let declared = try JwParserRegistry.parserFor(JwProtocol.TYPE_URP, html, school: hhu).generateCourseList()
        XCTAssertEqual(declared.count, 8)
        XCTAssertEqual(declared, JwParserRegistry.selectBest(html, declaredType: JwProtocol.TYPE_URP, school: hhu).0)
        XCTAssertEqual(declared, JwParserRegistry.selectBest(html, declaredType: nil, school: hhu).0)
        XCTAssertEqual(declared, try JwParserRegistry.parserFor(JwProtocol.TYPE_QZ, html, school: hhu).generateCourseList())
        XCTAssertFalse(declared.contains { $0.hasActualTime || !$0.note.isEmpty })
        let moved = declared.filter { $0.name == "例课甲" }
        XCTAssertEqual(Set(moved.map { "\($0.day)-\($0.startWeek)-\($0.endWeek)" }), Set(["2-9-13", "4-15-15"]))
        let disjoint = declared.filter { $0.name == "例课乙" }
        XCTAssertEqual(Set(disjoint.map { $0.startNode }), Set([3, 5]))
        XCTAssertEqual(Set(disjoint.map { "\($0.startWeek)-\($0.endWeek)" }), Set(["1-4", "6-6"]))
        XCTAssertEqual(Set(declared.filter { $0.name == "例课丙" }.map { $0.type }), Set([1, 2]))
        XCTAssertEqual(declared.first { $0.name == "例课丙" }?.room, "示例楼 C区")
    }

    func testSameGridLeavesOtherAndUnknownSchoolsOnTheirOriginalParsers() throws {
        let html = try fixtureHtml()
        let other = JwSchoolInfo(sortKey: "X", name: "示例大学", catalogId: "X_示例大学")
        for source: JwSchoolInfo? in [other, nil] {
            for type in [JwProtocol.TYPE_QZ, JwProtocol.TYPE_URP] {
                let original = try JwParserRegistry.parserFor(type, "<html></html>")
                let withSchool = try JwParserRegistry.parserFor(type, html, school: source)
                XCTAssertEqual(String(describing: Swift.type(of: original)), String(describing: Swift.type(of: withSchool)))
                let attempts = JwParserRegistry.selectBest(html, declaredType: type, school: source).1
                XCTAssertFalse(attempts.contains { $0.parserName == "JwHhuTimetableParser" })
            }
            let attempts = JwParserRegistry.selectBest(html, declaredType: nil, school: source).1
            XCTAssertFalse(attempts.contains { $0.parserName == "JwHhuTimetableParser" })
        }
    }

    func testCustomEntryNeedsAnExactOfficialHost() throws {
        let html = try fixtureHtml()
        func custom(_ url: String) -> JwSchoolInfo { JwSchoolInfo(sortKey: "", name: "自定义教务", url: url, type: JwProtocol.TYPE_QZ) }
        for url in ["https://jwxt.hhu.edu.cn/jsxsd/", "https://webvpn.hhu.edu.cn/"] {
            let courses = try JwImportViewModel.parseHtmlStatic(html, JwProtocol.TYPE_QZ, school: custom(url)).courses
            XCTAssertEqual(courses.count, 8)
        }
        for url in ["https://example.edu.cn/jwxt.hhu.edu.cn", "https://jwxt.hhu.edu.cn.example.org/",
                     "https://jwxt.hhu.edu.cn@example.org/", "https://example.org/?school=河海大学"] {
            let parser = try JwParserRegistry.parserFor(JwProtocol.TYPE_QZ, html, school: custom(url))
            XCTAssertFalse(parser is JwHhuTimetableParser)
        }
    }

    func testRoomChangeKeepsSkippedWeeksAndIgnoresDuplicateEntries() throws {
        let html = try fixtureHtml()
        func slot(_ weeks: String, _ room: String) -> String {
            """
            <font>例课丁</font>
            <font title="周次(节次)">\(weeks)(周)[01-02]</font>
            <font title="教室">\(room)</font>
            """
        }
        let regular = slot("1-3,6", "A101")
        let moved = slot("4", "B202")
        guard let range = html.range(of: "<th>第一大节</th><td></td>") else {
            XCTFail("fixture missing expected first-band empty cell")
            return
        }
        let page = html.replacingCharacters(
            in: range,
            with: "<th>第一大节</th><td><div class=\"kbcontent\">\(regular)\(moved)\(moved)</div></td>")
        let parser = try JwParserRegistry.parserFor(JwProtocol.TYPE_URP, page, school: hhu)
        let courses = try parser.generateCourseList()
        XCTAssertEqual(courses, try parser.generateCourseList())
        XCTAssertEqual(courses, JwParserRegistry.selectBest(page, declaredType: JwProtocol.TYPE_QZ, school: hhu).0)
        let rooms = courses.filter { $0.name == "例课丁" }
        XCTAssertEqual(rooms.count, 3)
        let expected: [String?] = ["A101", "A101", "A101", "B202", nil, "A101"]
        let actual: [String?] = (1...6).map { week -> String? in
            let matches = rooms.filter { $0.startWeek <= week && week <= $0.endWeek }
            return matches.count == 1 ? matches[0].room : nil
        }
        XCTAssertEqual(actual, expected)
    }

    func testCrossBandCourseUsesItsDisplayedPeriodRangeOnce() throws {
        let html = try fixtureHtml()
        func crossBandGrid(_ bands: [String]) -> String {
            let entry = "<div class=\"kbcontent\"><font>跨节示例</font><font title=\"周次(节次)\">1-10(周)[6-7-8节]</font></div>"
            var page = html
            for band in bands {
                let cell = "<th>\(band)</th><td></td>"
                guard page.contains(cell) else { continue }
                page = page.replacingOccurrences(of: cell, with: "<th>\(band)</th><td>\(entry)</td>")
            }
            return page
        }
        let page = crossBandGrid(["第三大节"])
        let courses = try JwImportViewModel.parseHtmlStatic(page, JwProtocol.TYPE_URP, school: hhu).courses
        XCTAssertEqual(courses.count, 9)
        let crossBand = courses.first { $0.name == "跨节示例" }
        XCTAssertEqual(crossBand?.day, 1)
        XCTAssertEqual(crossBand?.startNode, 6)
        XCTAssertEqual(crossBand?.endNode, 8)
        XCTAssertEqual(crossBand?.startWeek, 1)
        XCTAssertEqual(crossBand?.endWeek, 10)
        let twoRows = try JwImportViewModel.parseHtmlStatic(
            crossBandGrid(["第三大节", "第四大节"]), JwProtocol.TYPE_URP, school: hhu).courses
        XCTAssertEqual(twoRows, courses, "两行重复出现只导入一次")
    }

    func testPeriodsOutsideTheSchoolDayStillInvalidateTheGrid() throws {
        let html = try fixtureHtml()
        func crossBandGrid(_ bands: [String]) -> String {
            let entry = "<div class=\"kbcontent\"><font>跨节示例</font><font title=\"周次(节次)\">1-10(周)[6-7-8节]</font></div>"
            var page = html
            for band in bands {
                let cell = "<th>\(band)</th><td></td>"
                guard page.contains(cell) else { continue }
                page = page.replacingOccurrences(of: cell, with: "<th>\(band)</th><td>\(entry)</td>")
            }
            return page
        }
        for range in ["[0-1节]", "[12-13节]"] {
            let page = crossBandGrid(["第三大节"]).replacingOccurrences(of: "[6-7-8节]", with: range)
            XCTAssertEqual(try JwHhuTimetableParser(page).generateCourseList(), [])
        }
    }

    func testMissingPeriodEndpointInvalidatesTheGrid() throws {
        let html = try fixtureHtml()
        for periods in ["[06-07-]", "[-]"] {
            let page = html.replacingOccurrences(of: "[06-07]", with: periods)
            XCTAssertNotEqual(page, html)
            XCTAssertEqual(try JwHhuTimetableParser(page).generateCourseList(), [], periods)
        }
    }

    func testRecognizedMalformedPageDoesNotEmitAPartialSchedule() throws {
        let html = try fixtureHtml()
        let corrupted = html.replacingOccurrences(of: "[06-07]", with: "[xx]")
            .replacingOccurrences(of: "9-13(周)", with: "坏数据")
        XCTAssertEqual(JwParserRegistry.selectBest(corrupted, declaredType: JwProtocol.TYPE_URP, school: hhu).0, [])
    }
}
