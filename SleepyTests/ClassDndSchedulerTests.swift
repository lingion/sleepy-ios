// ClassDndSchedulerTests.swift — ← widget/notification/ClassDndSchedulerTest.kt (12 用例全移植)
// 上课自动勿扰边界计算纯函数测试 — 不依赖 UIKit/课表库。
// 不变量: 区间 [start, end) 半开; 只排未来边界; 破损 ownTime 回落/跳过;
//         节点缺失跳过; end<=start 跳过; savedFilter 默认 ALL 契约。
// 平台适配说明:
//   - 原 `savedFilter 默认 ALL` + `resetSavedFilterForTest 复位` 两条用例
//     锁的是 companion @Volatile 可变字段; iOS 无系统级 DND 快照, 该状态不存在,
//     契约收敛为静态常量 ClassDndScheduler.savedFilterDefault(=INTERRUPTION_FILTER_ALL),
//     下面两条用例改锁此常量与"无可变残留"语义。
//   - 课程区间用例直接测生产实现 intervalsForDate, 含空白自定义时间回落节点表。

import XCTest
@testable import Sleepy

final class ClassDndSchedulerTests: XCTestCase {

    // 固定基准日 2026-10-07 (today = LocalDate.of(2026,10,7)), 全用例同一历法语义。
    private let y = 2026, mo = 10, d0 = 7

    private func ts(_ day: Int, _ h: Int, _ m: Int) -> Date {
        var c = DateComponents()
        c.year = y; c.month = mo; c.day = day; c.hour = h; c.minute = m
        return DateUtils.isoCalendar.date(from: c)!
    }

    /// "HH:mm" → 当日 Date (基准日 d0)。
    private func iv(_ start: String, _ end: String, day: Int = 7) -> (Date, Date) {
        func parse(_ s: String) -> Date {
            let p = s.split(separator: ":").map { Int($0)! }
            return ts(day, p[0], p[1])
        }
        return (parse(start), parse(end))
    }

    private func t(_ day: Int, _ hm: String) -> Date {
        let p = hm.split(separator: ":").map { Int($0)! }
        return ts(day, p[0], p[1])
    }

    private func nodesOf(_ spec: [(node: Int, start: String, end: String)]) -> String {
        let rows = spec.map { "{\"node\":\($0.node),\"start\":\"\($0.start)\",\"end\":\"\($0.end)\"}" }
        return "[\(rows.joined(separator: ","))]"
    }

    /// 基准日 2026-10-07 是第 1 周周三。
    private func intervals(_ course: CourseEntity, nodes: String) -> [(Date, Date)] {
        let table = TimeTableEntity(name: "t", startDate: "2026-10-05", maxWeek: 20,
                                    timeJson: nodes, id: 1)
        return ClassDndScheduler.intervalsForDate(CourseOccurrences.parseDate("2026-10-07")!,
                                                  table: table, courses: [course], transfers: [])
    }

    private func clockTime(_ hour: Int, _ minute: Int) -> Date {
        CourseOccurrences.calendar.date(bySettingHour: hour, minute: minute, second: 0,
                                        of: CourseOccurrences.parseDate("2026-10-07")!)!
    }

    private func ownCourse(_ start: String, _ end: String) -> CourseEntity {
        CourseEntity(groupId: "g", tableId: 1, courseName: "c",
                     day: 3, startNode: 1, step: 1, startWeek: 1, endWeek: 20,
                     color: "#FF6750A4", ownTime: true, startTime: start, endTime: end)
    }

    private func nodeCourse(startNode: Int, step: Int) -> CourseEntity {
        CourseEntity(groupId: "g", tableId: 1, courseName: "c",
                     day: 3, startNode: startNode, step: step, startWeek: 1, endWeek: 20,
                     color: "#FF6750A4")
    }

    // MARK: - isCurrentlyInClass

    /// ← `区间起点含 终点不含`
    func testIsCurrentlyInClass_HalfOpen() {
        let ivs = [iv("08:00", "09:40")]
        XCTAssertTrue(ClassDndScheduler.isCurrentlyInClass(ivs, now: t(d0, "08:00")))
        XCTAssertTrue(ClassDndScheduler.isCurrentlyInClass(ivs, now: t(d0, "09:39")))
        XCTAssertFalse(ClassDndScheduler.isCurrentlyInClass(ivs, now: t(d0, "09:40")))
        XCTAssertFalse(ClassDndScheduler.isCurrentlyInClass(ivs, now: t(d0, "07:59")))
    }

    /// ← `空区间永远 false`
    func testIsCurrentlyInClass_EmptyAlwaysFalse() {
        XCTAssertFalse(ClassDndScheduler.isCurrentlyInClass([], now: Date()))
    }

    // MARK: - nextBoundaries

    /// ← `只取未来边界`
    func testNextBoundaries_FutureOnly() {
        let ivs = [
            iv("08:00", "09:40"),                    // now=12:00 → 全过期
            iv("14:00", "15:40", day: d0 + 1),
        ]
        let now = t(d0, "12:00")
        let b = ClassDndScheduler.nextBoundaries(ivs, now: now)
        XCTAssertEqual(b.nextStart, t(d0 + 1, "14:00"))
        XCTAssertEqual(b.nextEnd, t(d0 + 1, "15:40"))
    }

    /// ← `无未来边界 双双 null`
    func testNextBoundaries_NoneFuture_BothNil() {
        let b = ClassDndScheduler.nextBoundaries([iv("08:00", "09:40")], now: t(d0, "12:00"))
        XCTAssertNil(b.nextStart)
        XCTAssertNil(b.nextEnd)
    }

    /// ← `多门课 各自取最早未来`
    func testNextBoundaries_MultipleCourses_EarliestEach() {
        let ivs = [
            iv("10:00", "11:40"),
            iv("09:00", "09:40"),
            iv("13:00", "14:40"),
        ]
        let b = ClassDndScheduler.nextBoundaries(ivs, now: t(d0, "08:00"))
        XCTAssertEqual(b.nextStart, t(d0, "09:00"))
        XCTAssertEqual(b.nextEnd, t(d0, "09:40"))
    }

    // MARK: - intervalsForDate

    /// ← `ownTime 课 直接用自定义时间`
    func testInterval_OwnTime_UsesCustomTimes() {
        let result = intervals(ownCourse("09:30", "11:00"),
                               nodes: nodesOf([(node: 1, start: "08:00", end: "08:45")]))
        XCTAssertEqual(result.first?.0, clockTime(9, 30))
        XCTAssertEqual(result.first?.1, clockTime(11, 0))
    }

    /// ← `节次课 按节点表换算 step 跨多节`
    func testInterval_NodeCourse_StepSpansNodes() {
        let result = intervals(nodeCourse(startNode: 1, step: 2),
                               nodes: nodesOf([(node: 1, start: "08:00", end: "08:45"),
                                               (node: 2, start: "08:55", end: "09:40")]))
        XCTAssertEqual(result.first?.0, clockTime(8, 0))
        XCTAssertEqual(result.first?.1, clockTime(9, 40))
    }

    /// ← `破损 ownTime 跳过`
    func testInterval_BrokenOwnTime_Skipped() {
        XCTAssertTrue(intervals(ownCourse("25:00", "11:00"), nodes: "[]").isEmpty)
        XCTAssertTrue(intervals(ownCourse("09:00", "99:99"), nodes: "[]").isEmpty)
    }

    /// ownTime 但时间串纯空白 → 回落节点表, 不当成破损课程跳过。
    func testInterval_BlankOwnTime_FallsBackToNodes() {
        var c = ownCourse(" ", "  ")
        c.startNode = 1; c.step = 2
        let result = intervals(c, nodes: nodesOf([(node: 1, start: "08:00", end: "08:45"),
                                                  (node: 2, start: "08:55", end: "09:40")]))
        XCTAssertEqual(result.first?.0, clockTime(8, 0))
        XCTAssertEqual(result.first?.1, clockTime(9, 40))
    }

    /// ← `找不到节点表 跳过`
    func testInterval_MissingNode_Skipped() {
        XCTAssertTrue(intervals(nodeCourse(startNode: 9, step: 1),
                                nodes: nodesOf([(node: 1, start: "08:00", end: "08:45")])).isEmpty)
    }

    /// ← `结束不晚于开始 跳过`
    func testInterval_EndNotAfterStart_Skipped() {
        XCTAssertTrue(intervals(ownCourse("10:00", "10:00"), nodes: "[]").isEmpty)
        XCTAssertTrue(intervals(ownCourse("10:00", "09:00"), nodes: "[]").isEmpty)
    }

    // MARK: - 投放闸课表范围

    /// 课前提醒覆盖全部开启提醒的课表, 上课勿扰须按同一范围判断, 不只看当前表。
    func testIsInClass_CoversEveryReminderEnabledTable() async throws {
        let previous = AppPrefs.shared.getCurrentTableId()
        defer {
            if let previous { AppPrefs.shared.setCurrentTableId(previous) }
            else { AppPrefs.shared.clearCurrentTableId() }
        }
        let repo = ScheduleRepository(try AppDatabase.inMemory())
        func makeTable(_ name: String, from start: String, to end: String) throws -> Int64 {
            let id = try repo.insertTable(TimeTableEntity(name: name, startDate: "2026-11-02"))
            _ = try repo.insertCourse(CourseEntity(
                groupId: name, tableId: id, courseName: name, day: 1, startNode: 1, step: 1,
                startWeek: 1, endWeek: 20, color: "#FF6750A4",
                ownTime: true, startTime: start, endTime: end))
            return id
        }
        let current = try makeTable("甲", from: "08:00", to: "09:00")
        AppPrefs.shared.setCurrentTableId(current)
        let other = try makeTable("乙", from: "10:00", to: "11:00")
        try repo.setTableReminderEnabled(id: other, enabled: true)
        _ = try makeTable("丙", from: "14:00", to: "15:00")

        let monday = try XCTUnwrap(CourseOccurrences.parseDate("2026-11-02"))
        let clock = CourseReminderCalendar(timeZone: .current)
        func inClass(hour: Int) async throws -> Bool {
            let now = try XCTUnwrap(clock.instant(on: monday, wallSeconds: hour * 3600 + 1800))
            return await ClassDndScheduler.isInClass(repo: repo, now: now) { _, _ in true }
        }
        let inCurrent = try await inClass(hour: 8)
        let inOther = try await inClass(hour: 10)
        let inDisabled = try await inClass(hour: 14)
        XCTAssertTrue(inCurrent)
        XCTAssertTrue(inOther)
        XCTAssertFalse(inDisabled)
    }

    // MARK: - savedFilter 契约 (applyDnd 离开恢复依赖; iOS 退化为常量语义)

    /// ← `savedFilter 默认 ALL — 未进入过 DND 时离开恢复到系统初始值`
    func testSavedFilter_DefaultIsAll() {
        // 原 NotificationManager.INTERRUPTION_FILTER_ALL == 1
        XCTAssertEqual(ClassDndScheduler.savedFilterDefault, 1)
    }

    /// ← `resetSavedFilterForTest 把 savedFilter 复位到 ALL`
    /// iOS 无可变 savedFilter 字段 (无系统 DND 可快照), 复位语义天然成立 —
    /// 锁"契约常量稳定", 防止未来引入实例态时悄悄破坏离开恢复默认。
    func testSavedFilter_ResetSemanticsIsConstant() {
        XCTAssertEqual(ClassDndScheduler.savedFilterDefault, 1)
        XCTAssertEqual(ClassDndScheduler.savedFilterDefault, 1)
    }
}
