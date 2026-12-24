// ReminderModeAndTableReminderTests.swift — v1.0.62 B3 闸门单测 (矩阵 §5)
//
// 覆盖两块:
//   1) 课前提醒形态互斥单源 (← AppPrefs.kt:302-316):
//      未写过新键时由旧 mode 键与 KEY_BEFORE_CLASS_FLUID 推导 (无损迁移)。
//   2) 每课表提醒开关 (← ScheduleRepository.kt:154-162 setTableReminderEnabled):
//      改值 → captureForUndo + UPDATE + onDataChanged (通知重排链);
//      同值/缺表 → no-op, 不抓 undo, 不触发 onDataChanged。

import XCTest
@testable import Sleepy

/// 课前提醒形态互斥 — banner|fluid 单源 + legacy 双开关迁移桥。
final class BeforeClassModePrefsTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var prefs: AppPrefs!

    override func setUp() {
        super.setUp()
        // suite 隔离 — AppPrefs 进程级语义, 测试间串扰需显式隔离 (LocaleAndL10nTests 同款)
        suiteName = "b3_mode_\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        prefs = AppPrefs(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testDefaultModeIsBanner() {
        XCTAssertTrue(prefs.isBeforeClassBannerEnabled())
        XCTAssertFalse(prefs.isBeforeClassFluidEnabled())
    }

    func testLegacyFluidKeyMigratesToFluidMode() {
        // ← 原版本: legacyFluid ? FLUID : BANNER — 旧双开关用户无损迁移
        defaults.set(true, forKey: AppPrefs.KEY_BEFORE_CLASS_FLUID)
        XCTAssertTrue(prefs.isBeforeClassFluidEnabled())
    }

    func testLegacyFluidKeyFalseMigratesToBannerMode() {
        defaults.set(false, forKey: AppPrefs.KEY_BEFORE_CLASS_FLUID)
        XCTAssertFalse(prefs.isBeforeClassFluidEnabled())
    }

    func testBannerSetterDoesNotDisableLiveActivities() {
        // watch 快照恢复侧兼容桥: banner=true ⇔ mode=banner;
        // false 侧无信息量, 不得覆盖既有 mode (AppPrefs.swift 桥注释口径)。
        prefs.setBeforeClassFluidEnabled(true)
        prefs.setBeforeClassBannerEnabled(false)
        XCTAssertTrue(prefs.isBeforeClassFluidEnabled(),
                       "false 侧不得把既有 fluid 模式覆盖回 banner")

        prefs.setBeforeClassBannerEnabled(true)
        XCTAssertTrue(prefs.isBeforeClassFluidEnabled())
        XCTAssertTrue(prefs.isBeforeClassBannerEnabled())
    }

    func testLegacyFluidSelectionKeepsDefaultNotificationFallback() {
        defaults.set(AppPrefs.BEFORE_CLASS_MODE_FLUID, forKey: AppPrefs.KEY_BEFORE_CLASS_MODE)
        XCTAssertTrue(prefs.isBeforeClassFluidEnabled())
        XCTAssertTrue(prefs.isBeforeClassBannerEnabled())
        defaults.set(false, forKey: AppPrefs.KEY_BEFORE_CLASS_BANNER)
        XCTAssertFalse(prefs.isBeforeClassBannerEnabled())
    }

    func testIndependentSwitchesRoundTripIncludingBothOff() {
        prefs.setBeforeClassFluidEnabled(true)
        XCTAssertTrue(prefs.isBeforeClassBannerEnabled())
        prefs.setBeforeClassBannerEnabled(false)
        XCTAssertTrue(prefs.isBeforeClassFluidEnabled())
        prefs.setBeforeClassFluidEnabled(false)
        let reloaded = AppPrefs(defaults: defaults)
        XCTAssertFalse(reloaded.isBeforeClassBannerEnabled())
        XCTAssertFalse(reloaded.isBeforeClassFluidEnabled())
    }
}

/// 每课表提醒开关 — repo 写语义 (读现值→no-op→capture+UPDATE→onDataChanged)。
final class TableReminderEnabledRepoTests: XCTestCase {

    private func makeRepo() throws -> (ScheduleRepository, AppDatabase) {
        let appdb = try AppDatabase.inMemory()
        return (ScheduleRepository(appdb), appdb)
    }

    func testFlipPersistsWithoutUndoAndFiresHook() throws {
        let (repo, appdb) = try makeRepo()
        var fired = 0
        repo.onDataChangedHook = { fired += 1 }

        let id = try repo.insertTable(TimeTableEntity(name: "T1", startDate: "2026-09-01"))
        // insertTable 自带 captureForUndo — 先清槽, 让下方断言只归 setTableReminderEnabled
        UndoManager.shared.clear()
        XCTAssertTrue(try appdb.timeTableDao.getById(id)!.reminderEnabled, "v11 旧行默认参与提醒")

        try repo.setTableReminderEnabled(id: id, enabled: false)
        XCTAssertFalse(try appdb.timeTableDao.getById(id)!.reminderEnabled)
        XCTAssertFalse(UndoManager.shared.hasSnapshot, "提醒开关不进撤回栈")
        XCTAssertEqual(1, fired, "有变化才 onDataChanged (widget 刷新 + 通知重排)")
    }

    func testSameValueIsNoOpWithoutUndoOrHook() throws {
        let (repo, appdb) = try makeRepo()
        var fired = 0
        repo.onDataChangedHook = { fired += 1 }

        let id = try repo.insertTable(TimeTableEntity(name: "T2", startDate: "2026-09-01"))
        // 同上: 清掉 insert 自带快照, 断言只归 setTableReminderEnabled
        UndoManager.shared.clear()
        try repo.setTableReminderEnabled(id: id, enabled: true) // 与默认值相同
        XCTAssertTrue(try appdb.timeTableDao.getById(id)!.reminderEnabled)
        XCTAssertFalse(UndoManager.shared.hasSnapshot, "同值 no-op 不得抓 undo (原 return@withTransaction false)")
        XCTAssertEqual(0, fired, "同值 no-op 不得触发 onDataChanged")
    }

    func testUndoingAnEarlierEditKeepsTheReminderSwitch() throws {
        let (repo, appdb) = try makeRepo()
        let id = try repo.insertTable(TimeTableEntity(name: "T3", startDate: "2026-09-01"))
        UndoManager.shared.clear()
        var edited = try XCTUnwrap(repo.getTable(id))
        edited.name = "T3 改名"
        try repo.updateTable(edited)
        try repo.setTableReminderEnabled(id: id, enabled: false)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try appdb.timeTableDao.getById(id)?.name, "T3")
        XCTAssertEqual(try appdb.timeTableDao.getById(id)?.reminderEnabled, false)
    }

    func testMissingTableIsNoOp() throws {
        let (repo, _) = try makeRepo()
        var fired = 0
        repo.onDataChangedHook = { fired += 1 }
        // 无 insert — 全新 inMemory 库 + clear 后槽为空
        UndoManager.shared.clear()

        try repo.setTableReminderEnabled(id: 424_242, enabled: false)
        XCTAssertFalse(UndoManager.shared.hasSnapshot)
        XCTAssertEqual(0, fired)
    }
}
