// JwHhuTimetableParser.swift — ← JwHhuTimetableParser.kt
// 河海大学本科课表静态网格解析：无需接口请求或账号数据。
import Foundation
import SwiftSoup

final class JwHhuTimetableParser: JwParser {
    let source: String
    private lazy var rows: [[Element]]? = Self.hhuRows(source)

    init(_ source: String) { self.source = source }

    func matches() -> Bool { rows != nil }

    func generateCourseList() throws -> [JwCourse] {
        var result: [JwCourse] = []
        var seen = Set<JwCourse>()
        guard let bands = rows else { return [] }
        for row in bands {
            for (dayIndex, cell) in row.dropFirst().enumerated() {
                for content in cell.children().array() {
                    guard content.tagName() == "div", content.hasClass("kbcontent") else { continue }
                    guard let data = parseCell(content, dayIndex + 1) else { return [] }
                    for course in data where !seen.contains(course) {
                        seen.insert(course)
                        result.append(course)
                    }
                }
            }
        }
        return result
    }

    private func parseCell(_ content: Element, _ day: Int) -> [JwCourse]? {
        var courses: [JwCourse] = []
        var name = ""
        var room = ""
        var building = ""
        var teacher = ""
        var time = ""

        func finish() -> Bool {
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return time.isEmpty }
            let normalizedTime = time.replacingOccurrences(of: "（", with: "(").replacingOccurrences(of: "）", with: ")")
            guard let match = Self.timeMatch(normalizedTime) else { return false }
            let rawWeeks = match.1.replacingOccurrences(of: #"\(周\)"#, with: "周", options: .regularExpression)
            let weekRanges = schoolWeekRanges(rawWeeks, trailingParityAppliesToAll: true)
            if weekRanges.isEmpty { return false }
            let rawNodes = match.2.replacingOccurrences(of: #"[-,，、\s]+"#, with: "-", options: .regularExpression)
                .components(separatedBy: "-")
            var nodes: [Int] = []
            for token in rawNodes {
                guard let n = Int(token) else { return false }
                nodes.append(n)
            }
            if nodes.contains(where: { !(1...12).contains($0) }) { return false }
            if zip(nodes, nodes.dropFirst()).contains(where: { $0 >= $1 }) { return false }
            var runs: [ClosedRange<Int>] = []
            for node in nodes {
                if let prior = runs.last, prior.upperBound + 1 == node {
                    runs[runs.count - 1] = prior.lowerBound...node
                } else {
                    runs.append(node...node)
                }
            }
            let place = [building, room].filter { !$0.isEmpty }
            var dedupedPlace: [String] = []
            for p in place where !dedupedPlace.contains(p) { dedupedPlace.append(p) }
            let placeText = dedupedPlace.joined(separator: " ")
            for (start, end, parity) in weekRanges {
                let first = (parity != 0 && start % 2 != parity % 2) ? start + 1 : start
                if first > end { continue }
                for run in runs {
                    courses.append(JwCourse(name: name, room: placeText, teacher: teacher, day: day,
                                             startNode: run.lowerBound, endNode: run.upperBound,
                                             startWeek: first, endWeek: end, type: parity))
                }
            }
            return true
        }

        for field in content.children().array() {
            guard field.tagName() == "font" else { continue }
            let style = (try? field.attr("style")) ?? ""
            if Self.inlineDisplayNone(style) { continue }
            let text = ((try? field.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let hasTitle = field.hasAttr("title")
            let title = (try? field.attr("title")) ?? ""
            if !hasTitle && !text.isEmpty {
                if !finish() { return nil }
                name = text; room = ""; building = ""; teacher = ""; time = ""
            } else if title == "教师" {
                teacher = text
            } else if title == "教学楼" {
                building = text
            } else if title == "教室" {
                room = text
            } else if title == "周次(节次)" {
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !time.isEmpty { return nil }
                time = text
            }
        }
        return finish() ? courses : nil
    }

    // MARK: - Static helpers

    private static let inlineDisplayNoneRegex = try? NSRegularExpression(
        pattern: #"(?i)(?:^|;)\s*display\s*:\s*none\s*(?:!\s*important\s*)?(?:;|$)"#)
    private static func inlineDisplayNone(_ style: String) -> Bool {
        guard let re = inlineDisplayNoneRegex else { return false }
        let ns = style as NSString
        return re.firstMatch(in: style, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static let timeRegex = try? NSRegularExpression(pattern: #"(.+?)\s*\[([0-9,，、\s-]+)节?]\s*"#)
    /// → (whole-match consumed the full string, weeks group, nodes group)
    private static func timeMatch(_ text: String) -> (String, String, String)? {
        guard let re = timeRegex else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.range.location == 0, m.range.length == ns.length else { return nil }
        func group(_ i: Int) -> String {
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
        return (text, group(1), group(2))
    }

    private static let dayLabels = "一二三四五六日".map { "星期\($0)" }
    private static let bandLabels = "一二三四五".map { "第\($0)大节" }

    private static func closestTable(_ element: Element) -> Element? {
        var current: Element? = element
        while let c = current {
            if c.tagName() == "table" { return c }
            current = c.parent()
        }
        return nil
    }

    /// ← hhuRows(source): 课表网格的静态结构核验(学年学期下拉 + #timetable 五大节行)。
    private static func hhuRows(_ source: String) -> [[Element]]? {
        guard source.contains("xnxq01id"), source.contains("timetable") else { return nil }
        guard let page = try? SwiftSoup.parse(source) else { return nil }
        guard let term = try? page.select("select#xnxq01id[name=xnxq01id]").first() else { return nil }
        let termOptions = (try? term.select("option").array()) ?? []
        let hasTermOption = termOptions.contains { option in
            let value = (try? option.attr("value")) ?? ""
            return value.range(of: #"^\d{4}-\d{4}-[1-3]$"#, options: .regularExpression) != nil
        }
        guard hasTermOption else { return nil }
        guard let table = try? page.select("table#timetable").first() else { return nil }
        guard let allRows = try? table.select("tr").array() else { return nil }
        let rows: [[Element]] = allRows
            .filter { closestTable($0) === table }
            .map { row in row.children().array().filter { ["th", "td"].contains($0.tagName()) } }
        let headerIndex = rows.firstIndex { row in
            guard row.count == 8 else { return false }
            let labels = row.dropFirst().map { (try? $0.text()) ?? "" }
            return labels == dayLabels
        }
        guard let header = headerIndex, rows.count > header + 5 else { return nil }
        let bands = Array(rows[(header + 1)...(header + 5)])
        let invalid = bands.contains { row in
            if row.count != 8 { return true }
            return row.dropFirst().contains { cell in
                guard let colspan = try? cell.attr("colspan"), let n = Int(colspan) else { return false }
                return n != 1
            }
        }
        if invalid { return nil }
        let firstTexts = bands.map { ($0.first.flatMap { try? $0.text() }) ?? "" }
        guard firstTexts == bandLabels else { return nil }
        return bands
    }
}

extension JwHhuTimetableParser: JwParserConfidenceReporting {
    var confidenceValue: Int { matches() ? 100 : 0 }
    var matchedFeatureList: [String] { matches() ? ["HHU semester selector", "five timetable bands"] : [] }
}
