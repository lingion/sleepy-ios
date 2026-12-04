import Foundation
import SwiftSoup

/// Keep a complete table together. Ambiguous structural fallbacks never combine different layouts.
func courseTableCandidates(
    document: Element,
    preferredSelector: String?,
    parse: (Element) -> [JwCourse]
) -> [JwCourse] {
    var preferred: [Element] = []
    var preferredIds = Set<ObjectIdentifier>()
    if let sel = preferredSelector, let roots = try? document.select(sel) {
        for root in roots.array() {
            let tables = root.tagNameNormal() == "table" ? [root] : ((try? root.select("table").array()) ?? [])
            for t in tables where preferredIds.insert(ObjectIdentifier(t)).inserted {
                preferred.append(t)
            }
        }
    }
    for table in preferred {
        let parsed = parse(table)
        if !parsed.isEmpty { return parsed }
    }
    let allTables = (try? document.select("table").array()) ?? []
    let candidates = allTables
        .filter { !preferredIds.contains(ObjectIdentifier($0)) }
        .map(parse)
        .filter { !$0.isEmpty }
    guard let first = candidates.first else { return [] }
    let contents = Dictionary(first.map { ($0, 1) }, uniquingKeysWith: +)
    let allMatch = candidates.allSatisfy { Dictionary($0.map { ($0, 1) }, uniquingKeysWith: +) == contents }
    return allMatch ? first : []
}

final class JwUndergradHtmlParser: JwParser {
    let source: String
    let protocolType: String
    init(_ source: String, protocolType: String) { self.source = source; self.protocolType = protocolType }

    private static let javtcSelector = "table[border=1][width=98%]"
    private static let pairLabels = ["第一二节", "第三四节", "第五六节", "第七八节"]
    private static let nuaajcColumns: Set<String> = ["kcm", "week", "unit", "weekly", "lsjs", "roomid", "jsm"]
    private static let qmuTiming = try! NSRegularExpression(pattern: #"^([0-9.\-]+)周\s+([^ ]*)\s+([0-9]+)节$"#)
    private static let qmuParity: Set<String> = ["单周", "双周", "全周", "单", "双"]
    private static let bracketRe = try! NSRegularExpression(pattern: #"\[([^]]*)]"#)
    private static let hitszTiming = try! NSRegularExpression(pattern: #"^\[[^\[\]]+]\[[^\[\]]*]$"#)

    func generateCourseList() -> [JwCourse] {
        let rows: [JwCourse]
        switch protocolType {
        case "jmucy": rows = firstSemester("#ctl00_ContentPlaceHolder3_ScheduleTable", parse: parseJmucy)
        case "nuaajc":
            let doc = (try? SwiftSoup.parse(source)) ?? Document("")
            rows = courseTableCandidates(document: doc, preferredSelector: "#GrwCourseTablePrint", parse: parseNuaajc)
        case "qmu": rows = firstSemester("table[frame=box]", parse: parseQmu)
        case "javtc":
            let doc = (try? SwiftSoup.parse(source)) ?? Document("")
            rows = courseTableCandidates(document: doc, preferredSelector: Self.javtcSelector, parse: parseJavtc)
        case "hitsz": rows = parseHitsz()
        default: rows = []
        }
        return jw1064Valid(rows)
    }

    private var fragments: [String] { source.components(separatedBy: "<head>").flatMap { $0.components(separatedBy: "</head>") } }

    private func firstSemester(_ selector: String, parse: (Element) -> [JwCourse]) -> [JwCourse] {
        for fragment in fragments {
            let doc = (try? SwiftSoup.parse(fragment)) ?? Document("")
            var hasCourses = false
            let result = courseTableCandidates(document: doc, preferredSelector: selector) { table in
                let parsed = parse(table)
                if !parsed.isEmpty { hasCourses = true }
                return parsed
            }
            // Conflicting layouts in this semester must not select a later semester.
            if hasCourses { return result }
        }
        return []
    }

    private func directRows(_ table: Element) -> [Element] {
        table.children().array().flatMap { child -> [Element] in
            let tag = child.tagNameNormal()
            if tag == "tr" { return [child] }
            if tag == "thead" || tag == "tbody" || tag == "tfoot" {
                return child.children().array().filter { $0.tagNameNormal() == "tr" }
            }
            return []
        }
    }

    private func directCells(_ row: Element) -> [Element] {
        row.children().array().filter { $0.tagNameNormal() == "td" }
    }

    private func isMerged(_ el: Element) -> Bool {
        if el.hasAttr("rowspan"), let v = Int(jw1064Attribute(el, "rowspan")), v != 1 { return true }
        if el.hasAttr("colspan"), let v = Int(jw1064Attribute(el, "colspan")), v != 1 { return true }
        return false
    }

    private func hasNestedTable(_ el: Element) -> Bool {
        !jw1064Elements(el, "table").isEmpty
    }

    private func closest(_ el: Element, where predicate: (Element) -> Bool) -> Element? {
        var cur: Element? = el
        while let node = cur {
            if predicate(node) { return node }
            cur = node.parent()
        }
        return nil
    }

    private func parseJmucy(_ table: Element) -> [JwCourse] {
        let named = table.id() == "ctl00_ContentPlaceHolder3_ScheduleTable"
        let rows = directRows(table)
        if !named && rows.dropFirst().contains(where: { row in directCells(row).contains(where: isMerged) }) {
            return []
        }
        var output: [JwCourse] = []
        for (rowIndex, row) in rows.enumerated() {
            guard let nodes = explicitSchedulePair(rowIndex) else { continue }
            let cells = directCells(row)
            guard let firstCell = cells.first else { continue }
            let label = jw1064Text(firstCell)
            if !named && label != "节次" && (rowIndex - 1 < 0 || rowIndex - 1 >= Self.pairLabels.count || label != Self.pairLabels[rowIndex - 1]) {
                continue
            }
            for (day, cell) in cells.enumerated() where (1...7).contains(day) && !hasNestedTable(cell) {
                for block in jw1064Text(cell).components(separatedBy: "★") {
                    let fields = block.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: " ")
                    if fields.count < 3 || (!named && fields.count > 4) { continue }
                    let room = fields.count > 3 ? fields[1] : ""
                    let teacher = fields[fields.count - 2]
                    let weeks = fields.last!
                    if !named && !weeks.contains("周") { continue }
                    for (first, last, parity) in schoolWeekRanges(weeks) {
                        output.append(JwCourse(name: fields[0], room: room, teacher: teacher, day: day,
                                               startNode: nodes.lowerBound, endNode: nodes.upperBound,
                                               startWeek: first, endWeek: last, type: parity))
                    }
                }
            }
        }
        return output
    }

    private func parseNuaajc(_ table: Element) -> [JwCourse] {
        let rows = directRows(table)
        let headerMatches = rows.filter { row in
            row.children().array().contains { $0.tagNameNormal() == "th" && Self.nuaajcColumns.contains(jw1064Text($0)) }
        }
        guard headerMatches.count == 1, let header = headerMatches.first else { return [] }
        if header.children().array().contains(where: isMerged) { return [] }
        var columns: [String: Int] = [:]
        for (index, cell) in header.children().array().enumerated() {
            if cell.tagNameNormal() != "th" || hasNestedTable(cell) { continue }
            let key = jw1064Text(cell)
            if Self.nuaajcColumns.contains(key) {
                if columns[key] != nil { return [] }
                columns[key] = index
            }
        }
        guard ["kcm", "week", "unit", "weekly"].allSatisfy({ columns[$0] != nil }) else { return [] }
        guard let headerIdx = rows.firstIndex(where: { $0 === header }) else { return [] }
        var output: [JwCourse] = []
        for row in rows.dropFirst(headerIdx + 1) {
            let cells = directCells(row)
            if cells.contains(where: isMerged) || cells.count != row.children().size() || cells.contains(where: hasNestedTable) {
                return []
            }
            func value(_ key: String) -> String {
                guard let index = columns[key], cells.indices.contains(index) else { return "" }
                return jw1064Text(cells[index])
            }
            let name = value("kcm")
            if name.isEmpty { continue }
            guard let day = jw1064Integer(value("week")), (1...7).contains(day),
                  let node = jw1064Integer(value("unit")),
                  let last = explicitScheduleEnd(node, jw1064Integer(value("lsjs")) ?? 1) else { continue }
            for (first, end, parity) in schoolWeekRanges(value("weekly")) {
                output.append(JwCourse(name: name, room: value("roomid"), teacher: value("jsm"),
                                       day: day, startNode: node, endNode: last,
                                       startWeek: first, endWeek: end, type: parity))
            }
        }
        return output
    }

    private func parseQmu(_ table: Element) -> [JwCourse] {
        var output: [JwCourse] = []
        var group = 0
        let named = jw1064Attribute(table, "frame").caseInsensitiveCompare("box") == .orderedSame
        for row in directRows(table) {
            let cells = directCells(row).filter { jw1064Attribute($0, "valign").caseInsensitiveCompare("top") == .orderedSame }
            if cells.isEmpty { continue }
            if !named && cells.contains(where: isMerged) { return [] }
            group += 1
            guard let nodes = explicitSchedulePair(group) else { break }
            for (dayIndex, cell) in cells.prefix(7).enumerated() {
                if hasNestedTable(cell) { continue }
                let lines = jw1064Lines(cell)
                guard lines.count > 3 else { continue }
                for index in 3..<lines.count {
                    let line = lines[index]
                    let r = NSRange(line.startIndex..., in: line)
                    guard let m = Self.qmuTiming.firstMatch(in: line, range: r),
                          !lines[index - 3].isEmpty else { continue }
                    let ns = line as NSString
                    let wStr = ns.substring(with: m.range(at: 1))
                    let pStr = ns.substring(with: m.range(at: 2))
                    let lStr = ns.substring(with: m.range(at: 3))
                    if !named && !Self.qmuParity.contains(pStr) { continue }
                    guard let length = jw1064Integer(lStr),
                          let last = explicitScheduleEnd(nodes.lowerBound, min(2, length)) else { continue }
                    for (first, end, _) in schoolWeekRanges(wStr.replacingOccurrences(of: ".", with: ",")) {
                        output.append(JwCourse(name: lines[index - 3], room: lines[index - 1], teacher: lines[index - 2],
                                               day: dayIndex + 1, startNode: nodes.lowerBound, endNode: last,
                                               startWeek: first, endWeek: end, type: jw1064Parity(pStr)))
                    }
                }
            }
        }
        return output
    }

    private func parseJavtc(_ table: Element) -> [JwCourse] {
        var output: [JwCourse] = []
        let named = (try? table.iS(Self.javtcSelector)) ?? false
        for row in directRows(table).dropFirst() {
            let cells = directCells(row)
            if !named && cells.contains(where: isMerged) { return [] }
            guard cells.count >= 8,
                  let pair = Self.pairLabels.firstIndex(where: { jw1064Text(cells[0]).contains($0) }) else { continue }
            for day in 1...7 {
                for link in jw1064Elements(cells[day], "a[title]") {
                    guard closest(link, where: { $0.tagNameNormal() == "table" }) === table else { continue }
                    let fields = jw1064Attribute(link, "title").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    guard fields.count >= 8 else { continue }
                    if !named && !(fields[2].hasPrefix("课程名称：") && fields[3].hasPrefix("授课教师：") &&
                                   fields[5].hasPrefix("上课周次：") && fields[6].hasPrefix("开课地点：")) {
                        continue
                    }
                    let name = fields[2].components(separatedBy: "课程名称：").last ?? ""
                    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                    let teacher = fields[3].components(separatedBy: "授课教师：").last ?? ""
                    let room = fields[6].components(separatedBy: "开课地点：").last ?? ""
                    let weekText = fields[5].components(separatedBy: "上课周次：").last ?? ""
                    for (first, last, parity) in schoolWeekRanges(weekText) {
                        output.append(JwCourse(name: name, room: room, teacher: teacher,
                                               day: day, startNode: pair * 2 + 1, endNode: pair * 2 + 2,
                                               startWeek: first, endWeek: last, type: parity))
                    }
                }
            }
        }
        return output
    }

    private func parseHitsz() -> [JwCourse] {
        let doc = (try? SwiftSoup.parse(source)) ?? Document("")
        let layouts = Element(Tag("div"), "")
        for body in jw1064Elements(doc, "tbody") {
            guard let table = try? layouts.appendElement("table") else { continue }
            if closest(body, where: { $0.hasClass("ivu-table-tbody") }) != nil {
                _ = try? table.addClass("ivu-table-tbody")
            }
            _ = try? table.appendChild(body)
        }
        return courseTableCandidates(document: layouts, preferredSelector: "table.ivu-table-tbody", parse: hitszTable)
    }

    private func hitszTable(_ table: Element) -> [JwCourse] {
        var output: [JwCourse] = []
        let rows = directRows(table)
        let namedBody = table.hasClass("ivu-table-tbody")
        if !namedBody && rows.contains(where: { row in directCells(row).contains(where: isMerged) }) { return [] }
        for row in rows {
            for (day, cell) in directCells(row).enumerated() where (1...7).contains(day) && !hasNestedTable(cell) {
                for card in jw1064Elements(cell, ".ivu-card-body, div") {
                    let namedCard = card.hasClass("ivu-card-body")
                    if !namedCard && card.children().size() != 0 { continue }
                    if let parent = card.parent(), closest(parent, where: { $0.hasClass("ivu-card-body") }) != nil { continue }
                    let fields = jw1064Text(card).components(separatedBy: " ")
                    guard fields.count >= 3 else { continue }
                    let lab = fields[0].hasPrefix("【实验】")
                    let timing = fields[fields.count - 2]
                    let brackets = jw1064Matches(#"\[([^]]*)]"#, timing).map { $0[1] }
                    guard brackets.count >= 2 else { continue }
                    let rawNodes = lab ? brackets[0] : fields.last!
                    let weekText = lab ? brackets.last! : brackets[0]
                    if !namedBody || !namedCard {
                        let tRange = NSRange(timing.startIndex..., in: timing)
                        if Self.hitszTiming.firstMatch(in: timing, range: tRange) == nil || !weekText.contains("周") ||
                            !rawNodes.hasPrefix("第") || !rawNodes.hasSuffix("节") { continue }
                        let lastRange = NSRange(fields.last!.startIndex..., in: fields.last!)
                        if lab && (fields.count != 3 || Self.bracketRe.firstMatch(in: fields.last!, range: lastRange)?.range != lastRange) { continue }
                        let f1Range = NSRange(fields[1].startIndex..., in: fields[1])
                        if !lab && (fields.count != 4 || Self.bracketRe.firstMatch(in: fields[1], range: f1Range)?.range != f1Range) { continue }
                    }
                    let nodes = schoolNodeRanges(rawNodes.replacingOccurrences(of: #"^第|节$"#, with: "", options: .regularExpression))
                        .filter { $0.1 <= EXPLICIT_SCHEDULE_RESOURCE_BOUND }
                    func unbracket(_ s: String) -> String { s.hasPrefix("[") && s.hasSuffix("]") ? String(s.dropFirst().dropLast()) : s }
                    let room = lab ? unbracket(fields.last!) : brackets.last!
                    let teacher = lab ? "" : unbracket(fields[fields.count - 3])
                    for (first, last, parity) in schoolWeekRanges(weekText) {
                        for (a, b) in nodes {
                            output.append(JwCourse(name: fields[0], room: room, teacher: teacher, day: day,
                                                   startNode: a, endNode: b, startWeek: first, endWeek: last, type: parity))
                        }
                    }
                }
            }
        }
        return output
    }
}
