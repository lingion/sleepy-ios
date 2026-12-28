// JwBannerParser.swift — ← JwBannerParser.kt
//
// Ellucian Banner（美/加高校）自助服务个人课表解析器。
//
// 协议：JwProtocol.TYPE_BANNER = "banner"
// 上游参考：minervaclient/minervaclient (BSD-2-Clause)、Glavin001/Self-Service (MIT)、
//   ralacher/banner-notifications (MIT) 三份独立实现交叉印证同一字段布局；代码为独立
//   实现，未转抄。
//
// 页面结构：table[summary*="schedule course detail"] 锚定一门课的详情表（caption 取
//   课名，第 3 格为注册状态，倒数第 5/3 格为教师/学分）；紧随其后的
//   table[summary*="scheduled meeting times"] 按行给出该课的每种会议时段（6/7 列，
//   偏移量 = cells.count - 6：时间段/星期字母/教室/日期范围/[类型]/教师）。星期用
//   M/T/W/R/F/S/U 单字母编码；Banner 无节次概念，节次恒为 1-2，实际按时钟时间区分；
//   周次按首次出现的会议周一折算，周跨度超过 366 周整体丢弃。
//
// 对上游偏离：无课程详情/会议时段表时返回空列表；状态非 Registered/Web Registered 的
//   课跳过；日期/时间解析失败的行整体丢弃，不抛异常（与原版本 try/toFloatOrNull 等静默
//   跳过语义一致）。

import Foundation
import SwiftSoup

final class JwBannerParser: JwParser, JwParserConfidenceReporting {

    let source: String

    init(_ source: String) {
        self.source = source
    }

    private lazy var document: Element? = try? SwiftSoup.parse(source)

    var confidenceValue: Int {
        let hasCourse = !courseDetailTables.isEmpty
        let hasMeeting = !meetingTimesTables.isEmpty
        if hasCourse && hasMeeting { return 90 }
        if hasCourse || hasMeeting { return 55 }
        return 0
    }

    var matchedFeatureList: [String] {
        var out: [String] = []
        if !courseDetailTables.isEmpty { out.append("banner:course-detail-table") }
        if !meetingTimesTables.isEmpty { out.append("banner:meeting-times-table") }
        return out
    }

    // table[summary] 按文档顺序遍历；用 summary 子串而非 CSS 属性选择器判断类别，
    // 避开跨 SwiftSoup/Jsoup 版本对 [attr*=] 大小写语义的不确定性（两个锚点字符串本身
    // 已固定小写，大小写不敏感比较与 Jsoup 默认行为等价）。
    private lazy var allSummaryTables: [Element] = {
        guard let document, let tables = try? document.select("table[summary]") else { return [] }
        return tables.array()
    }()

    private func summary(_ table: Element) -> String { ((try? table.attr("summary")) ?? "").lowercased() }

    private lazy var courseDetailTables: [Element] =
        allSummaryTables.filter { summary($0).contains(Self.courseDetailAnchor) }
    private lazy var meetingTimesTables: [Element] =
        allSummaryTables.filter { summary($0).contains(Self.meetingTimesAnchor) }

    private lazy var meetings: [Meeting] = readMeetings()

    private lazy var referenceMonday: Date? = {
        guard let earliest = meetings.map({ $0.rangeStart }).min() else { return nil }
        let monday = Self.mondayOnOrBefore(earliest)
        let bound = Self.addWeeks(monday, Self.maxWeeks)
        guard meetings.allSatisfy({ $0.rangeEnd < bound }) else { return nil }
        return monday
    }()

    /// ← termStartDate：JwSourceCalendar.resolveStartDate 的 declared 分支消费。
    var termStartDate: String { referenceMonday.map(Self.stamp) ?? "" }

    func generateCourseList() throws -> [JwCourse] {
        guard let monday = referenceMonday else { return [] }
        var seen = Set<JwCourse>()
        var out: [JwCourse] = []
        for meeting in meetings {
            let course = JwCourse(
                name: meeting.course.title,
                room: meeting.location,
                teacher: meeting.teacher,
                day: Self.isoWeekday(meeting.first),
                startNode: 1,
                endNode: 2,
                startWeek: Self.weeksBetween(monday, meeting.first) + 1,
                endWeek: Self.weeksBetween(monday, meeting.last) + 1,
                startTime: meeting.startTime,
                endTime: meeting.endTime,
                credit: meeting.course.credits,
                note: meeting.meetingType)
            if seen.insert(course).inserted { out.append(course) }
        }
        return out
    }

    // MARK: - 会议时段读取（按文档顺序：课程详情表之后紧跟的会议时段表属于该课）

    private func readMeetings() -> [Meeting] {
        guard !allSummaryTables.isEmpty else { return [] }
        var current: CourseDetail?
        var out: [Meeting] = []
        for table in allSummaryTables {
            let text = summary(table)
            if text.contains(Self.courseDetailAnchor) {
                current = parseDetail(table)
                continue
            }
            guard text.contains(Self.meetingTimesAnchor), let course = current else { continue }
            for row in Self.ownDescendants(of: table, tag: "tr") {
                let cells = ((try? row.children()) ?? Elements()).array()
                    .filter { $0.tagName() == "td" }
                    .map { (try? $0.text()) ?? "" }
                out.append(contentsOf: parseRow(course, cells))
            }
        }
        return out
    }

    /// 只取最近一层 table 就是该表的元素（含 thead/tbody/tfoot 内的），不混入嵌套子表。
    private static func ownDescendants(of table: Element, tag: String) -> [Element] {
        ((try? table.select(tag)) ?? Elements()).array().filter { element in
            var ancestor = element.parent()
            while let node = ancestor, node.tagName() != "table" { ancestor = node.parent() }
            return ancestor === table
        }
    }

    private func parseDetail(_ table: Element) -> CourseDetail? {
        let rawTitle = (try? table.select("caption").first()?.text()) ?? nil
        let title = (rawTitle ?? "")
            .components(separatedBy: " - ").first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let trimmedTitle = title.hasSuffix(".") ? String(title.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines) : title
        guard !trimmedTitle.isEmpty else { return nil }
        let cells = Self.ownDescendants(of: table, tag: "td")
        guard cells.count == 8 || cells.count == 10 else { return nil }
        let texts = cells.map { (try? $0.text()) ?? "" }
        let status = (texts[2].components(separatedBy: " on ").first ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "* "))
        guard status.caseInsensitiveCompare("Registered") == .orderedSame
            || status.caseInsensitiveCompare("Web Registered") == .orderedSame else { return nil }
        let credits = Float(texts[texts.count - 3]) ?? 0
        return CourseDetail(title: trimmedTitle, teacher: texts[texts.count - 5], credits: credits)
    }

    private func parseRow(_ course: CourseDetail, _ cells: [String]) -> [Meeting] {
        guard (6...7).contains(cells.count) else { return [] }
        let offset = cells.count - 6
        let times = cells[offset].components(separatedBy: "-")
        guard times.count == 2,
              let startTime = Self.parseClock(times[0]), let endTime = Self.parseClock(times[1]),
              JwCourse.isValidTimeRange(startTime, endTime) else { return [] }
        let days = cells[offset + 1].uppercased().filter { !$0.isWhitespace }
        guard days.allSatisfy({ Self.weekdayLetters.contains($0) }) else { return [] }
        let dates = cells[offset + 3].components(separatedBy: " - ")
        guard dates.count == 2, let start = Self.parseDate(dates[0]), let end = Self.parseDate(dates[1]) else { return [] }
        guard end >= start, end < Self.addWeeks(Self.mondayOnOrBefore(start), Self.maxWeeks) else { return [] }
        let rawTeacher = cells[offset + 5]
        let teacher = (rawTeacher.isEmpty ? course.teacher : rawTeacher)
            .replacingOccurrences(of: "(P)", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [Meeting] = []
        for code in days {
            guard let index = Self.weekdayLetters.firstIndex(of: code) else { continue }
            let isoDay = Self.weekdayLetters.distance(from: Self.weekdayLetters.startIndex, to: index) + 1
            let first = Self.nextOrSame(start, isoWeekday: isoDay)
            guard first <= end else { continue }
            let last = Self.previousOrSame(end, isoWeekday: isoDay)
            out.append(Meeting(course: course, rangeStart: start, rangeEnd: end, first: first, last: last,
                startTime: startTime, endTime: endTime, location: cells[offset + 2], meetingType: cells[offset + 4],
                teacher: teacher))
        }
        return out
    }

    private struct CourseDetail { let title: String; let teacher: String; let credits: Float }

    private struct Meeting {
        let course: CourseDetail
        let rangeStart: Date
        let rangeEnd: Date
        let first: Date
        let last: Date
        let startTime: String
        let endTime: String
        let location: String
        let meetingType: String
        let teacher: String
    }

    // MARK: - 日期/星期工具（固定 UTC 公历，避免本地时区在日期边界引入偏差）

    private static let courseDetailAnchor = "schedule course detail"
    private static let meetingTimesAnchor = "scheduled meeting times"
    private static let weekdayLetters = Array("MTWRFSU")
    private static let maxWeeks = 366

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }

    private static func isoWeekday(_ date: Date) -> Int {
        let weekday = calendar.component(.weekday, from: date)   // 1=周日...7=周六
        return (weekday + 5) % 7 + 1                              // 1=周一...7=周日
    }

    private static func mondayOnOrBefore(_ date: Date) -> Date {
        calendar.date(byAdding: .day, value: -(isoWeekday(date) - 1), to: date) ?? date
    }

    private static func addWeeks(_ date: Date, _ weeks: Int) -> Date {
        calendar.date(byAdding: .weekOfYear, value: weeks, to: date) ?? date
    }

    private static func weeksBetween(_ start: Date, _ end: Date) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
            to: calendar.startOfDay(for: end)).day ?? 0
        return days / 7
    }

    private static func nextOrSame(_ date: Date, isoWeekday target: Int) -> Date {
        let diff = (target - isoWeekday(date) + 7) % 7
        return calendar.date(byAdding: .day, value: diff, to: date) ?? date
    }

    private static func previousOrSame(_ date: Date, isoWeekday target: Int) -> Date {
        let diff = (isoWeekday(date) - target + 7) % 7
        return calendar.date(byAdding: .day, value: -diff, to: date) ?? date
    }

    private static func stamp(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    private static let monthAbbreviations: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
        "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
    ]

    /// ← LocalDate.parse(text, MONTH_FIRST/DAY_FIRST) + ResolverStyle.STRICT：
    /// 正则切字段 + 月份表 + 往返比对校验，而非 DateFormatter 宽松解析（会把非法
    /// 日期顺延，参见 JwSourceCalendar.parseDate 同一惯例）。
    private static func parseDate(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let dayFirst = trimmed.contains("-")
        let pattern = dayFirst
            ? #"^(\d{1,2})-([A-Za-z]{3})-(\d{1,4})$"#
            : #"^([A-Za-z]{3})\s+(\d{1,2}),\s*(\d{1,4})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) else { return nil }
        func group(_ i: Int) -> String? {
            guard let r = Range(m.range(at: i), in: trimmed) else { return nil }
            return String(trimmed[r])
        }
        let day: Int?, monthText: String?, year: Int?
        if dayFirst {
            day = group(1).flatMap(Int.init); monthText = group(2); year = group(3).flatMap(Int.init)
        } else {
            monthText = group(1); day = group(2).flatMap(Int.init); year = group(3).flatMap(Int.init)
        }
        guard let d = day, let y = year, let monthKey = monthText?.lowercased(),
              let month = monthAbbreviations[monthKey], (1...9999).contains(y) else { return nil }
        var comp = DateComponents(); comp.year = y; comp.month = month; comp.day = d
        guard let date = calendar.date(from: comp) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == y, check.month == month, check.day == d else { return nil }
        return date
    }

    /// ← CLOCK_PATTERN.matchEntire + 12→24 小时换算。
    private static func parseClock(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"^(\d{1,2}):([0-5]\d)\s*(am|pm)$"#, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              m.range.length == (trimmed as NSString).length else { return nil }
        func group(_ i: Int) -> String { let r = Range(m.range(at: i), in: trimmed)!; return String(trimmed[r]) }
        guard let hour = Int(group(1)), (1...12).contains(hour) else { return nil }
        let minute = group(2)
        let hour24 = hour % 12 + (group(3).lowercased() == "pm" ? 12 : 0)
        return String(format: "%02d:%@", hour24, minute)
    }
}
