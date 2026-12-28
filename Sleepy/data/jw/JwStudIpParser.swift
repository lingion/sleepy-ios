// JwStudIpParser.swift — ← JwStudIpParser.kt
//
// Stud.IP（德语区高校）核心 REST 课表解析器。走包装后的 JSON（抓取脚本产物），非
// HTML 爬取。
//
// 协议：JwProtocol.TYPE_STUDIP = "studip"
// 字段语义核实自 Stud.IP 官方 trunk 镜像 tleilax/studip-trunk（GPL-2.0-or-later）的
// Schedule.php/schedule.php，并由三份 GPL-3.0 第三方客户端（tareksander/Stud.IP-App、
// elan-ev/StudIPAndroidApp、RedstoneMedia/stud-ip-scraper）交叉印证；代码为独立实现，
// 未转抄。
//
// 包装协议（抓取脚本产物，CAPTURE_SCRIPT_CONTRACT = "sleepyStudIp.v1"）：
//   { sleepyStudIp: true, schedule: {<0~6 或 1~7 的星期键>: {<entryId>: {type, start,
//     end, content, title}}}, semesterBegin: <epoch 秒>, semesterEnd: <epoch 秒> }
// 星期键是 0~6 还是 1~7 未经真实响应验证, 本解析器按 key.toInt()+1 统一折算为
// ISO 星期 1~7（若真值是 1~7, day 会右移一格——与安卓同一未决问题, 以线上验证为准）。
// virtual（仅收藏）课程以 type != "sem" 静默过滤。学期起止用 Europe/Berlin 时区换算
// 日历日，再在无时区的纯日历日空间里做周数/周一换算。
//
// 对上游偏离：JSON 键遍历顺序在 Swift Dictionary 下不保证插入序（与 org.json
// LinkedHashMap 不同），按星期键升序排序后再遍历，日级输出内容与安卓一致，仅在
// 全部核心字段相同输入下的课程排列顺序上可能有platform差异（不影响去重后的课程
// 集合）。

import Foundation

final class JwStudIpParser: JwParser, JwParserConfidenceReporting {

    let source: String

    init(_ source: String) {
        self.source = source
    }

    private lazy var root: [String: Any]? = {
        guard let data = source.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (obj[Self.wrapperFlag] as? Bool) == true else { return nil }
        return obj
    }()

    private lazy var term: TeachingPeriod? = root.flatMap(Self.teachingPeriod)

    private lazy var scheduleDict: [String: Any]? = {
        guard let value = root?[Self.keySchedule] else { return nil }
        if let dict = value as? [String: Any] { return dict }
        if let array = value as? [Any], (1...7).contains(array.count) {
            var out: [String: Any] = [:]
            for (index, element) in array.enumerated() { out[String(index)] = element }
            return out
        }
        return nil
    }()

    var confidenceValue: Int {
        guard term != nil, let sched = scheduleDict, Self.looksLikeScheduleObject(sched) else { return 0 }
        return 90
    }

    var matchedFeatureList: [String] { confidenceValue > 0 ? ["studip:wrapped-schedule-json"] : [] }

    func generateCourseList() throws -> [JwCourse] {
        guard let sched = scheduleDict, let period = term, Self.looksLikeScheduleObject(sched) else { return [] }
        var out: [JwCourse] = []
        for key in sched.keys.sorted() {
            guard let dayIndex = Int(key) else { continue }
            let day = dayIndex + 1
            let startWeek = day < period.firstDay ? 2 : 1
            let endWeek = period.weeks - (day > period.lastDay ? 1 : 0)
            guard startWeek <= endWeek, let entries = sched[key] as? [String: Any] else { continue }
            for entryId in entries.keys.sorted() {
                guard let entry = entries[entryId] as? [String: Any],
                      let course = Self.parseEntry(entry, day: day, startWeek: startWeek, endWeek: endWeek) else { continue }
                out.append(course)
            }
        }
        return out
    }

    // MARK: - 字段解析

    private static func parseEntry(_ entry: [String: Any], day: Int, startWeek: Int, endWeek: Int) -> JwCourse? {
        guard (entry["type"] as? String) == "sem" else { return nil }
        guard let startRaw = intValue(entry["start"]), let endRaw = intValue(entry["end"]) else { return nil }
        guard let startTime = hhmmToClock(startRaw), let endTime = hhmmToClock(endRaw),
              JwCourse.isValidTimeRange(startTime, endTime) else { return nil }
        guard let contentRaw = entry["content"] as? String else { return nil }
        let content = contentRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return nil }
        let (name, teacher) = splitContent(content)
        guard !name.isEmpty else { return nil }
        let title = ((entry["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return JwCourse(name: name, room: extractRooms(title), teacher: teacher, day: day, startNode: 1, endNode: 2,
            startWeek: startWeek, endWeek: endWeek, type: 0, startTime: startTime, endTime: endTime)
    }

    struct TeachingPeriod { let monday: Date; let firstDay: Int; let lastDay: Int; let weeks: Int }

    static let wrapperFlag = "sleepyStudIp"
    static let keySchedule = "schedule"
    static let keySemesterBegin = "semesterBegin"
    static let keySemesterEnd = "semesterEnd"
    static let captureScriptContract = "sleepyStudIp.v1"

    private static let contentNumberPrefix = try! NSRegularExpression(pattern: #"^([0-9][0-9.\-]*)\s+(.+)$"#)
    private static let trailingParenGroup = try! NSRegularExpression(pattern: #"\(([^()]*)\)\s*$"#)
    private static let anyParenGroup = try! NSRegularExpression(pattern: #"\(([^()]*)\)"#)

    private static func looksLikeScheduleObject(_ obj: [String: Any]) -> Bool {
        let keys = Array(obj.keys)
        guard keys.allSatisfy({ $0.count == 1 && ("0"..."6").contains($0) }) else { return false }
        return keys.contains { key in
            guard let bucket = obj[key] as? [String: Any] else { return false }
            return bucket.values.contains { entryAny in
                guard let e = entryAny as? [String: Any] else { return false }
                return e["start"] != nil && e["end"] != nil && e["content"] != nil && e["title"] != nil
            }
        }
    }

    private static func hhmmToClock(_ value: Int) -> String? {
        guard value >= 0 else { return nil }
        let hour = value / 100, minute = value % 100
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    /// content = "<编号> <课程名> (<教师, ...>)"；编号前缀与教师括号都可能不存在。
    static func splitContent(_ content: String) -> (String, String) {
        var withoutNumber = content
        if let m = contentNumberPrefix.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)),
           let r2 = Range(m.range(at: 2), in: content) {
            withoutNumber = String(content[r2])
        }
        if let m = trailingParenGroup.firstMatch(in: withoutNumber, range: NSRange(withoutNumber.startIndex..., in: withoutNumber)),
           let g1 = Range(m.range(at: 1), in: withoutNumber), let whole = Range(m.range, in: withoutNumber) {
            let teacher = String(withoutNumber[g1]).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = String(withoutNumber[withoutNumber.startIndex..<whole.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (name, teacher)
        }
        return (withoutNumber.trimmingCharacters(in: .whitespacesAndNewlines), "")
    }

    /// title = "<课型描述>(<教室>)[, (<教室2>)...]"；描述与教室都可能缺失。
    static func extractRooms(_ title: String) -> String {
        let matches = anyParenGroup.matches(in: title, range: NSRange(title.startIndex..., in: title))
        let parts = matches.compactMap { m -> String? in
            guard let r = Range(m.range(at: 1), in: title) else { return nil }
            let text = String(title[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        return parts.joined(separator: "/")
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return Int(n.stringValue) }
        if let s = value as? String { return Int(s) }
        return nil
    }

    private static let berlin = TimeZone(identifier: "Europe/Berlin")!
    private static var utcCalendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c
    }

    private static func berlinCalendarDate(epochSeconds: Int) -> Date? {
        var berlinCalendar = Calendar(identifier: .gregorian)
        berlinCalendar.timeZone = berlin
        let instant = Date(timeIntervalSince1970: TimeInterval(epochSeconds))
        let comps = berlinCalendar.dateComponents([.year, .month, .day], from: instant)
        guard let y = comps.year, let m = comps.month, let d = comps.day else { return nil }
        var pure = DateComponents(); pure.year = y; pure.month = m; pure.day = d
        return utcCalendar.date(from: pure)
    }

    private static func isoWeekday(_ date: Date) -> Int {
        let weekday = utcCalendar.component(.weekday, from: date)   // 1=周日...7=周六
        return (weekday + 5) % 7 + 1                                 // 1=周一...7=周日
    }

    /// ← teachingPeriod(root)：seminars_begin/end 换算典型周数与首周周一。
    static func teachingPeriod(_ root: [String: Any]) -> TeachingPeriod? {
        guard (root[wrapperFlag] as? Bool) == true else { return nil }
        // 授课期只接受 JSON 数字；字符串形式按缺少日期处理。
        guard let begin = intValue(root[keySemesterBegin] as? NSNumber),
              let end = intValue(root[keySemesterEnd] as? NSNumber),
              begin > 0, end > begin else { return nil }
        guard let first = berlinCalendarDate(epochSeconds: begin),
              let last = berlinCalendarDate(epochSeconds: end) else { return nil }
        let firstIso = isoWeekday(first)
        guard let monday = utcCalendar.date(byAdding: .day, value: -(firstIso - 1), to: first) else { return nil }
        let days = utcCalendar.dateComponents([.day], from: monday, to: last).day ?? 0
        let weeks = days / 7 + 1
        guard (1...EXPLICIT_SCHEDULE_RESOURCE_BOUND).contains(weeks) else { return nil }
        return TeachingPeriod(monday: monday, firstDay: firstIso, lastDay: isoWeekday(last), weeks: weeks)
    }
}
