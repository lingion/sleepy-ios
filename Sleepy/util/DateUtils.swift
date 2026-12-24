// DateUtils.swift — ← util/DateUtils.kt 逐行翻译 (GPL-3.0)
// LocalDate → Foundation Date(当日零点,语义同 Kotlin LocalDate)

import Foundation

/// 日期/周次工具 — 完全不依赖 UI,单元测试方便。
enum DateUtils {

    static let shanghaiTimeZone = TimeZone(identifier: "Asia/Shanghai")!

    private static let gregorianCST: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = shanghaiTimeZone
        return c
    }()

    static let isoCalendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.firstWeekday = 2  // Monday
        c.minimumDaysInFirstWeek = 1
        return c
    }()

    /// 课表民事日的唯一历法。民事日一律用「上海当日零点」表示,
    /// 与 parseDate / fullDate 同口径; 固定时区也避免跨夏令时偏移。
    static let civilCalendar: Calendar = {
        var c = isoCalendar
        c.timeZone = shanghaiTimeZone
        return c
    }()

    /// 把任意 Date 归一成民事日键。
    /// 已是上海零点的值本身就是民事日键(parseDate/dateOfWeek 的产物), 原样保留;
    /// 其余视为设备上的时刻, 取设备时区的年月日再按上海零点重建。
    static func civilDay(_ date: Date, deviceZone: TimeZone = NSTimeZone.default) -> Date {
        if civilCalendar.startOfDay(for: date) == date { return date }
        var device = Calendar(identifier: .gregorian)
        device.timeZone = deviceZone
        return gregorianCST.date(from: device.dateComponents([.year, .month, .day], from: date)) ?? date
    }

    private static let dateCacheLock = NSLock()
    private static var parsedDateCache: [String: Date] = [:]
    private static var dateOfWeekCache: [DateOfWeekCacheKey: Date] = [:]

    private struct DateOfWeekCacheKey: Hashable {
        let startDate: String
        let week: Int
        let dayOfWeek: Int
    }

    static func parseDate(_ s: String) -> Date? {
        dateCacheLock.lock()
        if let hit = parsedDateCache[s] {
            dateCacheLock.unlock()
            return hit
        }
        dateCacheLock.unlock()

        let year: Int
        let month: Int
        let day: Int
        let bytes = Array(s.utf8)
        if bytes.count == 10, bytes[4] == 45, bytes[7] == 45,
           let y0 = (bytes[0] >= 48 && bytes[0] <= 57) ? Int(bytes[0] - 48) : nil,
           let y1 = (bytes[1] >= 48 && bytes[1] <= 57) ? Int(bytes[1] - 48) : nil,
           let y2 = (bytes[2] >= 48 && bytes[2] <= 57) ? Int(bytes[2] - 48) : nil,
           let y3 = (bytes[3] >= 48 && bytes[3] <= 57) ? Int(bytes[3] - 48) : nil,
           let m0 = (bytes[5] >= 48 && bytes[5] <= 57) ? Int(bytes[5] - 48) : nil,
           let m1 = (bytes[6] >= 48 && bytes[6] <= 57) ? Int(bytes[6] - 48) : nil,
           let d0 = (bytes[8] >= 48 && bytes[8] <= 57) ? Int(bytes[8] - 48) : nil,
           let d1 = (bytes[9] >= 48 && bytes[9] <= 57) ? Int(bytes[9] - 48) : nil {
            year = y0 * 1000 + y1 * 100 + y2 * 10 + y3
            month = m0 * 10 + m1
            day = d0 * 10 + d1
        } else {
            let parts = s.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            year = parts[0]; month = parts[1]; day = parts[2]
        }
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day
        guard let parsed = gregorianCST.date(from: comps) else { return nil }
        dateCacheLock.lock()
        if parsedDateCache.count >= 512 { parsedDateCache.removeAll(keepingCapacity: true) }
        parsedDateCache[s] = parsed
        dateCacheLock.unlock()
        return parsed
    }

    static func dayStart(_ d: Date, calendar: Calendar = isoCalendar) -> Date {
        calendar.startOfDay(for: d)
    }

    enum SemesterStatus { case beforeStart, inRange, afterEnd }

    static func semesterStatus(startDate: String, maxWeek: Int, today: Date = AppClock.now) -> SemesterStatus {
        guard let raw = parseDate(startDate) else { return .inRange }
        // 与 currentWeek 同一归一口径: 非周一 startDate 必须落到所在周周一,
        // 否则 raw 比较与周数计算劈叉 (issue #5: startDate=周二, currentWeek 说第 2 周
        // 而 semesterStatus 说「未开始」) ← DateUtils.kt:20-32
        let start = mondayOf(raw)
        let cal = civilCalendar
        let todayStart = civilDay(today)
        if todayStart < start { return .beforeStart }
        let days = cal.dateComponents([.day], from: start, to: todayStart).day ?? 0
        if days / 7 + 1 > maxWeek { return .afterEnd }
        return .inRange
    }

    /// 计算当前是学期第几周（1-based）；学期外统一钳制到可浏览范围。
    static func currentWeek(startDate: String, today: Date = AppClock.now) -> Int {
        guard let raw = parseDate(startDate) else { return 1 }
        let start = mondayOf(raw)  // ← DateUtils.kt:37 归一到所在周周一 (issue #5)
        let days = civilCalendar.dateComponents([.day], from: start, to: civilDay(today)).day ?? 0
        return max(1, days / 7 + 1)
    }

    /// 今天是星期几（1=周一, 7=周日）
    static func todayDayOfWeek(today: Date = AppClock.now) -> Int {
        // Java DayOfWeek.MONDAY = 1 ... SUNDAY = 7
        let weekday = civilCalendar.component(.weekday, from: civilDay(today))  // Sunday=1 ... Saturday=7
        return weekday == 1 ? 7 : weekday - 1
    }

    /// 归一到该日期所在周的周一。
    /// 应用约定 startDate 必须是周一（day=1 对应周一），但历史数据/用户手填可能是任意日期，
    /// 直接使用会导致整周日期偏移（issue #5: 2026-09-01 周二被当周一）。
    /// ← DateUtils.kt:56 previousOrSame(DayOfWeek.MONDAY)
    static func mondayOf(_ date: Date) -> Date {
        let day = civilDay(date)
        return civilCalendar.date(byAdding: .day, value: 1 - todayDayOfWeek(today: day), to: day) ?? day
    }

    /// 归一 yyyy-MM-dd 字符串到其所在周周一；解析失败原样返回。写库前统一走这里。
    /// ← DateUtils.kt:60-65 normalizeStartDate(mondayOf + fullDate, catch → 原样)。
    /// 回格式化比对 == 原文 = Java LocalDate.parse 的严格语义(2026-13-45 / 2026-09-1
    /// 这类非法/欠宽输入必须原样返回, 不许 Calendar 宽松顺延成别的日期)。
    static func normalizeStartDate(_ startDate: String) -> String {
        guard let parsed = parseDate(startDate),
              fullDate(parsed) == startDate else { return startDate }
        return fullDate(mondayOf(parsed))
    }

    /// 比较具体日历日期，不把 weekday 当作跨周的“今天”标记。
    /// ← DateUtils.kt:80 isDateToday(date == today)（LocalDate 民事日相等 = 同文件
    /// 其余日比较口径: 两侧归到当日零点再比）
    static func isDateToday(_ date: Date, _ today: Date = AppClock.now) -> Bool {
        civilDay(date) == civilDay(today)
    }

    /// 从周数和星期几得到具体日期
    static func dateOfWeek(startDate: String, week: Int, dayOfWeek: Int) -> Date? {
        let key = DateOfWeekCacheKey(startDate: startDate, week: week, dayOfWeek: dayOfWeek)
        dateCacheLock.lock()
        if let hit = dateOfWeekCache[key] {
            dateCacheLock.unlock()
            return hit
        }
        dateCacheLock.unlock()
        guard let raw = parseDate(startDate) else { return nil }
        let start = mondayOf(raw)  // ← DateUtils.kt:69 锚定所在周周一 (issue #5)
        let cal = civilCalendar
        guard let resolved = cal.date(byAdding: DateComponents(day: dayOfWeek - 1 + (week - 1) * 7), to: start) else { return nil }
        dateCacheLock.lock()
        if dateOfWeekCache.count >= 1024 { dateOfWeekCache.removeAll(keepingCapacity: true) }
        dateOfWeekCache[key] = resolved
        dateCacheLock.unlock()
        return resolved
    }

    /// 同一周内指定星期几的日期（以 ref 为参照，1=周一 7=周日）
    static func dateOfWeekDay(ref: Date, dayOfWeek: Int) -> Date {
        let day = civilDay(ref)
        let offset = dayOfWeek - todayDayOfWeek(today: day)
        return civilCalendar.date(byAdding: .day, value: offset, to: day) ?? day
    }

    /// ISO 周编号
    static func isoWeekNumber(_ date: Date) -> Int {
        civilCalendar.component(.weekOfYear, from: civilDay(date))
    }

    private static func makeDisplayFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = isoCalendar
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }

    private static let shortDateFormatter = makeDisplayFormatter("MM-dd")
    private static let fullDateFormatter = makeDisplayFormatter("yyyy-MM-dd")
    private static let isoDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = isoCalendar
        f.timeZone = isoCalendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let shortDateLock = NSLock()
    private static let fullDateLock = NSLock()
    private static let formatCacheLock = NSLock()
    private static var shortDateCache: [TimeInterval: String] = [:]
    private static var fullDateCache: [TimeInterval: String] = [:]

    /// 短日期 (MM-dd)
    static func shortDate(_ date: Date) -> String {
        let date = civilDay(date)
        let key = date.timeIntervalSinceReferenceDate
        formatCacheLock.lock()
        if let hit = shortDateCache[key] {
            formatCacheLock.unlock()
            return hit
        }
        formatCacheLock.unlock()
        shortDateLock.lock()
        let str = shortDateFormatter.string(from: date)
        shortDateLock.unlock()
        formatCacheLock.lock()
        if shortDateCache.count >= 1024 { shortDateCache.removeAll(keepingCapacity: true) }
        shortDateCache[key] = str
        formatCacheLock.unlock()
        return str
    }

    /// 完整日期 (yyyy-MM-dd)
    static func fullDate(_ date: Date) -> String {
        let key = date.timeIntervalSinceReferenceDate
        formatCacheLock.lock()
        if let hit = fullDateCache[key] {
            formatCacheLock.unlock()
            return hit
        }
        formatCacheLock.unlock()
        fullDateLock.lock()
        let str = fullDateFormatter.string(from: date)
        fullDateLock.unlock()
        formatCacheLock.lock()
        if fullDateCache.count >= 1024 { fullDateCache.removeAll(keepingCapacity: true) }
        fullDateCache[key] = str
        formatCacheLock.unlock()
        return str
    }

    fileprivate static func cachedIsoString(_ d: Date) -> String {
        fullDateLock.lock()
        defer { fullDateLock.unlock() }
        return isoDateFormatter.string(from: d)
    }

    /// 中文星期
    static func chineseDay(_ dayOfWeek: Int) -> String {
        switch dayOfWeek {
        case 1: return "周一"
        case 2: return "周二"
        case 3: return "周三"
        case 4: return "周四"
        case 5: return "周五"
        case 6: return "周六"
        case 7: return "周日"
        default: return ""
        }
    }

    /// Locale-aware 星期 — day_names 数组键(L10n.dayName)
    static func localizedDay(_ dayOfWeek: Int) -> String {
        let idx = dayOfWeek - 1
        return (0...6).contains(idx) ? L10n.dayName(idx) : ""
    }

    /// 短日期格式 M/d（无前导零）
    static func shortDateSlash(_ date: Date) -> String {
        let c = civilCalendar.dateComponents([.month, .day], from: civilDay(date))
        return "\(c.month ?? 1)/\(c.day ?? 1)"
    }

    /// 中文短日期 M月d日（无前导零）
    /// v1.0.62 B5b: ← DateUtils.kt shortDateChinese — 周视图日期「·M月d日」用;
    /// 现有 shortDate 是 "MM-dd" 口径不能复用, 新增函数。
    static func shortDateChinese(_ date: Date) -> String {
        let c = civilCalendar.dateComponents([.month, .day], from: civilDay(date))
        return "\(c.month ?? 1)月\(c.day ?? 1)日"
    }
}

/// ICS 解析用的 ISO 周工具(Swift Date 版 java.time.LocalDate 语义)
extension Calendar {
    /// 两个日期之间的整天数(b - a)
    static func isoDaysBetween(_ a: Date, _ b: Date) -> Int {
        let ca = DateUtils.isoCalendar.startOfDay(for: a)
        let cb = DateUtils.isoCalendar.startOfDay(for: b)
        return DateUtils.isoCalendar.dateComponents([.day], from: ca, to: cb).day ?? 0
    }

    /// 日期 + n 天
    static func isoAddDays(_ d: Date, _ n: Int) -> Date {
        DateUtils.isoCalendar.date(byAdding: .day, value: n, to: d) ?? d
    }

    /// 该日期所在 ISO 周的周一
    static func isoMondayOfWeek(_ d: Date) -> Date {
        let start = DateUtils.isoCalendar.startOfDay(for: d)
        let dow = DateUtils.isoCalendar.component(.weekday, from: start)  // 1=Sun..7=Sat
        let isoDow = dow == 1 ? 7 : dow - 1                               // 1=Mon..7=Sun
        return DateUtils.isoCalendar.date(byAdding: .day, value: -(isoDow - 1), to: start) ?? start
    }

    /// yyyy-MM-dd(无时区歧义,当日零点)
    static func isoString(_ d: Date) -> String {
        DateUtils.cachedIsoString(d)
    }

    // MARK: - epochDay ↔ Date (← Kotlin LocalDate.toEpochDay/ofEpochDay; 供 widget 导航态)
    // 取当日零点以来的天数; dateFromEpochDay 返回当日零点(语义同 LocalDate.ofEpochDay)。

    static func epochDay(_ d: Date) -> Int {
        // 当地零点距 epoch 的秒数 → 四舍五入到天(时区偏移 ≤±12h 时落在同一民事日,
        // 语义同 Kotlin LocalDate.toEpochDay 的 UTC 天序)
        let start = DateUtils.isoCalendar.startOfDay(for: d)
        return Int(floor(start.timeIntervalSince1970 / 86400.0 + 0.5))
    }

    static func dateFromEpochDay(_ epochDay: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(epochDay) * 86400.0)
    }
}
