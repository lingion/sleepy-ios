// ClassDndScheduler.swift — ← widget/notification/ClassDndScheduler.kt
// 上课自动勿扰调度器 (参照 shiguang DndSchedulerWorker)。
//
// iOS 平台差异(适配而非省略):
//   - 原版本: 通知策略访问权限 + setInterruptionFilter(系统级 DND 切换)
//   - iOS: 无系统级勿扰写入 API(UNNotificationSettings 只读;
//     Focus 状态 NSSetUnabridged... 需要 Apple 授权的 Screen Time API)
//   - 等价适配: 上课区间内抑制本 app 自己的课前通知投放 — 投放闸即
//     shouldSuppressNotification(now:)。SleepyNotificationDelegate.willPresent
//     已接此闸，仅影响 App 前台收到的本 App 课前通知，不改变系统 Focus。
//     (iOS 通知即日历触发器, 无独立闹钟链可断 — 无需"两颗配对闹钟自续",
//     但保留纯函数边界计算供复用)
//
// 契约(保留):
//  - 枚举未来 WINDOW_DAYS 天的课程区间
//  - isCurrentlyInClass / nextBoundaries / intervalsForDate 纯函数, 可测
//  - iOS 不持有系统勿扰状态: 开关值在通知投放时实时读取, 无需进出状态记录

import Foundation

final class ClassDndScheduler {
    static let shared = ClassDndScheduler()

    /// 下一次课程区间边界; nil = 窗口内无未来边界。
    struct Boundaries {
        let nextStart: Date?
        let nextEnd: Date?
    }

    static let WINDOW_DAYS = 7

    /// ← 原 companion `savedFilter` 默认值 (NotificationManager.INTERRUPTION_FILTER_ALL)。
    /// iOS 无系统级 DND 可快照/恢复, 此常量只保留"离开时恢复到系统初始档"的契约语义,
    /// 供 SleepyTests/ClassDndSchedulerTests.swift 锁定默认值不变 (F128 issue#5)。
    static let savedFilterDefault = 1  // INTERRUPTION_FILTER_ALL

    /// ⚠ 必须在 AppDelegate.init 调用 (SleepyApp 注入 classDndScheduler):
    ///   ClassDndScheduler.shared.configure(repositoryProvider: { [weak self] in self?.repository })
    /// 否则 repositoryProvider 恒 nil, shouldSuppressNotification 短路返回。
    /// (共享文件 SleepyApp.swift 接线, 集成者负责 — F128 issue#2)
    private var repositoryProvider: (() -> ScheduleRepository?)?

    func configure(repositoryProvider: (() -> ScheduleRepository?)?) {
        self.repositoryProvider = repositoryProvider
    }

    // ==================== 纯函数边界计算 (JVM 可测, ← companion object) ====================

    /// 当前时刻是否处于某节课区间 [start, end) 内。
    static func isCurrentlyInClass(_ intervals: [(Date, Date)], now: Date) -> Bool {
        return intervals.contains { s, e in now >= s && now < e }
    }

    /// 未来边界: 只取 still-future 的最早开始/最早结束。
    static func nextBoundaries(_ intervals: [(Date, Date)], now: Date) -> Boundaries {
        let starts = intervals.map { $0.0 }.filter { $0 > now }
        let ends = intervals.map { $0.1 }.filter { $0 > now }
        return Boundaries(
            nextStart: starts.min(),
            nextEnd: ends.min()
        )
    }

    /// Kotlin `isNotBlank()` 等价 (← CourseEntity.isNotBlank 同语义):
    /// 纯空白串视为空 → ownTime 课程回落节点表, 而非直接判破损跳过 (原版本 同行为)。
    private static func isNotBlank(_ s: String) -> Bool {
        return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // ==================== 区间构建 (异步 — 节假日策略查缓存) ====================

    /// 与今日页、实况活动共用日期取课规则；定日课留在自然日，循环课跟随调休源周。
    static func intervalsForDate(_ date: Date, table: TimeTableEntity,
                                 courses: [CourseEntity], transfers: [HolidayTransferEntry],
                                 period: PeriodTableEntity? = nil,
                                 timeZone: TimeZone = CourseOccurrences.calendar.timeZone) -> [(Date, Date)] {
        let effective = table.hydratedWith(period, forDateKey: HolidayTransferOps.dayKey(date))
        let bells = ReminderBellTimes(effective.timeJson)
        let clock = CourseReminderCalendar(timeZone: timeZone)
        return CourseOccurrences.coursesForDate(date, startDate: table.startDate, maxWeek: table.maxWeek,
            courses: courses, transfers: transfers).compactMap { course in
                let own = bells.bounds(for: course)
                let fallback = bells.nodeBounds(for: course)
                // Preserve the fallback for old rows with a blank custom-time endpoint.
                let custom = course.ownTime || course.isIrregularTime
                let start = custom && !isNotBlank(course.startTime) ? fallback.start : own.start
                let end = custom && !isNotBlank(course.endTime) ? fallback.end : own.end
                guard let start = start, let end = end,
                      let begins = clock.instant(on: date, wallSeconds: start),
                      let finishes = clock.instant(on: date, wallSeconds: end),
                      finishes > begins else { return nil }
                return (begins, finishes)
            }
    }

    /// The notification gate checks absolute instants, with bounds in the device's wall-clock zone.
    private static func buildIntervals(repo: ScheduleRepository, table: TimeTableEntity, now: Date,
                                       allows: (Date, Int64) async -> Bool) async -> [(Date, Date)] {
        let zone = TimeZone.current
        let clock = CourseReminderCalendar(timeZone: zone)
        var result: [(Date, Date)] = []
        let courses = (try? repo.getCourses(table.id)) ?? []
        let period = table.periodTableId.flatMap { try? repo.getPeriodTable($0) }
        let transfers = HolidayTransferHelper.transfers(for: table.id)
        for date in clock.days(startingAt: now, count: Self.WINDOW_DAYS) {
            if !(await allows(date, table.id)) { continue }
            result += Self.intervalsForDate(date, table: table, courses: courses, transfers: transfers,
                                            period: period, timeZone: zone)
        }
        return result
    }

    // ==================== 投放闸 (delegate willPresent 调) ====================

    /// 任一开启提醒的课表此刻在上课 → true。课表范围与课前提醒排程一致。
    static func isInClass(repo: ScheduleRepository, now: Date,
                          allows: (Date, Int64) async -> Bool) async -> Bool {
        let tables = ((try? repo.getReminderTables()) ?? []).filter(\.reminderEnabled)
        var intervals: [(Date, Date)] = []
        for table in tables {
            intervals += await buildIntervals(repo: repo, table: table, now: now, allows: allows)
        }
        return isCurrentlyInClass(intervals, now: now)
    }

    /// 课前通知投放前查询: 上课勿扰开启且正处于课中 → true(抑制)。
    static func shouldSuppressNotification(now: Date = Date()) async -> Bool {
        guard AppPrefs.shared.isClassDndEnabled() else { return false }
        guard let repo = ClassDndScheduler.shared.repositoryProvider?() else { return false }
        return await isInClass(repo: repo, now: now) { date, tableId in
            await HolidayReminderPolicyAdapter.decide(date: date, tableId: tableId).allowReminder
        }
    }
}
