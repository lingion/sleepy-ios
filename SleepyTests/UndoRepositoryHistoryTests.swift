import XCTest
import GRDB
@testable import Sleepy

/// 真实 GRDB 事务验收; 失败恢复用例依赖 docs/undo-v1063-integration.md 的 Repository 补丁。
final class UndoRepositoryHistoryTests: XCTestCase {
    private var db: AppDatabase!
    private var repo: ScheduleRepository!
    private var previousDepth = 5
    private var notifications = 0
    private let history = Sleepy.UndoManager.shared

    override func setUpWithError() throws {
        previousDepth = history.maxDepth
        history.clear()
        history.restoring = false
        history.applyMaxDepth(5)
        db = try AppDatabase.inMemory()
        repo = ScheduleRepository(db)
        notifications = 0
        repo.onDataChangedHook = { [weak self] in self?.notifications += 1 }
    }

    override func tearDown() {
        history.clear()
        history.restoring = false
        history.applyMaxDepth(previousDepth)
        repo = nil
        db = nil
        super.tearDown()
    }

    private func seedThreeActions() throws {
        for name in ["A", "B", "C"] {
            try repo.insertTable(TimeTableEntity(name: name, startDate: "2026-09-07"))
        }
    }

    private func names() throws -> [String] {
        try repo.getAllTables().map(\.name).sorted()
    }

    private func blockSnapshotInsertion() throws {
        try db.dbQueue.write { db in
            try db.execute(sql: """
                CREATE TRIGGER undo_test_restore_failure BEFORE INSERT ON time_tables
                BEGIN SELECT RAISE(ABORT, 'injected undo restore failure'); END;
                """)
        }
    }

    private func unblockSnapshotInsertion() throws {
        try db.dbQueue.write { try $0.execute(sql: "DROP TRIGGER undo_test_restore_failure") }
    }

    func testThreeRepositoryActionsUndoRedoInOrderAndNewWriteDropsRedo() throws {
        try seedThreeActions()
        for expected in [["A", "B"], ["A"], []] {
            XCTAssertTrue(try repo.restoreLastSnapshot())
            XCTAssertEqual(try names(), expected)
        }
        XCTAssertFalse(try repo.restoreLastSnapshot())
        for expected in [["A"], ["A", "B"], ["A", "B", "C"]] {
            XCTAssertTrue(try repo.redoLastUndo())
            XCTAssertEqual(try names(), expected)
        }
        XCTAssertFalse(try repo.redoLastUndo())
        XCTAssertTrue(try repo.restoreLastSnapshot())
        try repo.insertTable(TimeTableEntity(name: "D", startDate: "2026-09-07"))
        XCTAssertEqual(try names(), ["A", "B", "D"])
        XCTAssertFalse(try repo.redoLastUndo())
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A", "B"])
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A"])
    }

    func testBatchWithTableAndCoursesConsumesExactlyOneHistoryStep() throws {
        try repo.insertTable(TimeTableEntity(name: "A", startDate: "2026-09-07"))
        history.beginBatch()
        do {
            defer { history.endBatch() }
            let id = try repo.insertTable(TimeTableEntity(name: "B", startDate: "2026-09-07"))
            for name in ["数学", "英语"] {
                try repo.insertCourse(CourseEntity(groupId: name, tableId: id, courseName: name,
                                                   day: 1, startNode: 1, step: 2,
                                                   startWeek: 1, endWeek: 16, color: ""))
            }
        }
        XCTAssertEqual(try db.courseDao.getAllCourses().count, 2)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A"])
        XCTAssertTrue(try db.courseDao.getAllCourses().isEmpty)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), [])
        XCTAssertFalse(try repo.restoreLastSnapshot())
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B"])
        XCTAssertEqual(try db.courseDao.getAllCourses().map(\.courseName).sorted(), ["数学", "英语"])
        XCTAssertFalse(try repo.redoLastUndo())
    }

    func testUndoAndRedoOfTableDeletionCarryHolidayTransfers() throws {
        let id = try repo.insertTable(TimeTableEntity(name: "调休", startDate: "2026-09-07"))
        let calendar = DateUtils.isoCalendar
        let source = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 1)))
        let target = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 10)))
        AppPrefs.shared.setHolidayTransfers(id, [HolidayTransferEntry(sourceDate: source, targetDate: target, segmentId: "s")])
        defer { AppPrefs.shared.clearHolidayTransfers(id) }
        let saved = AppPrefs.shared.getHolidayTransfers(id)
        try repo.deleteTable(id)
        XCTAssertTrue(AppPrefs.shared.getHolidayTransfers(id).isEmpty)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(AppPrefs.shared.getHolidayTransfers(id), saved)
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertTrue(AppPrefs.shared.getHolidayTransfers(id).isEmpty)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(AppPrefs.shared.getHolidayTransfers(id), saved)
    }

    func testUndoKeepsTheDefaultTableChosenAfterTheEdit() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        let b = try repo.insertTable(TimeTableEntity(name: "乙", startDate: "2026-09-07"))
        var edited = try XCTUnwrap(repo.getTable(a))
        edited.name = "甲改名"
        try repo.updateTable(edited)
        try repo.setDefault(b)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getTable(a)?.name, "甲")
        XCTAssertEqual(try repo.getDefaultTable()?.id, b)
    }

    func testUndoOfDeletingTheDefaultTableRestoresItAsDefault() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        let b = try repo.insertTable(TimeTableEntity(name: "乙", startDate: "2026-09-07"))
        let c = try repo.insertTable(TimeTableEntity(name: "丙", startDate: "2026-09-07"))
        try repo.deleteTable(a)
        let fallback = try XCTUnwrap(repo.getDefaultTable()?.id)
        try repo.setDefault(fallback == b ? c : b)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getDefaultTable()?.id, a)
    }

    func testRedoKeepsTheDefaultTableChosenAfterTheUndo() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        let b = try repo.insertTable(TimeTableEntity(name: "乙", startDate: "2026-09-07"))
        var edited = try XCTUnwrap(repo.getTable(a))
        edited.name = "甲改名"
        try repo.updateTable(edited)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        try repo.setDefault(b)
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try repo.getTable(a)?.name, "甲改名")
        XCTAssertEqual(try repo.getDefaultTable()?.id, b)
    }

    /// ← 对齐安卓 deletingTheDefaultTableHandsDefaultAndCurrentToTheNewestRemaining:
    /// 删的是默认表且恰为当前表时, 默认表与当前课表偏好都要同步交给继任表,
    /// 不依赖调用方(界面层)另行处理。
    func testDeletingTheDefaultTableHandsDefaultAndCurrentToTheNewestRemaining() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        _ = try repo.insertTable(TimeTableEntity(name: "乙较旧", startDate: "2026-09-07", createdAt: 1))
        let c = try repo.insertTable(TimeTableEntity(name: "丙较新", startDate: "2026-09-07", createdAt: 2))
        AppPrefs.shared.setCurrentTableId(a)
        defer { AppPrefs.shared.clearCurrentTableId() }
        try repo.deleteTable(a)
        XCTAssertEqual(try repo.getDefaultTable()?.id, c)
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), c)
    }

    /// ← 对齐安卓 undoingACurrentTableDeletionReselectsItAndRedoHandsOverAgain:
    /// 撤回删除当前课表后, 当前课表偏好要跟着这张表一起回来; 取消撤回时再还给继任表。
    func testUndoingACurrentTableDeletionReselectsItAndRedoHandsOverAgain() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        let b = try repo.insertTable(TimeTableEntity(name: "乙", startDate: "2026-09-07"))
        AppPrefs.shared.setCurrentTableId(a)
        defer { AppPrefs.shared.clearCurrentTableId() }
        try repo.deleteTable(a)
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), b)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), a)
        XCTAssertEqual(try repo.getDefaultTable()?.id, a)
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), b)
    }

    /// ← 对齐安卓 ScheduleRepository.deleteTable: 删除的是当前课表但不是默认表时,
    /// 当前课表偏好也要换到库里现有的默认表, 不止是"删的恰好是默认表"这一种情形
    /// 才更新当前表 — 这正是旧实现漏掉的分支。
    func testDeletingTheCurrentNonDefaultTableHandsCurrentToTheExistingDefault() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        let b = try repo.insertTable(TimeTableEntity(name: "乙", startDate: "2026-09-07"))
        AppPrefs.shared.setCurrentTableId(b)
        defer { AppPrefs.shared.clearCurrentTableId() }
        try repo.deleteTable(b)
        XCTAssertEqual(try repo.getDefaultTable()?.id, a, "甲本就是默认表, 删除乙不应改变默认表")
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), a, "删的是当前表(乙), 当前课表偏好要交给现有默认表(甲)")
    }

    /// ← 对齐安卓 ScheduleRepository.deleteTable: 删掉最后一张课表(当前且默认)后,
    /// 库里已没有默认表可接, 当前课表记录要清空, 不能残留指向已删 id。
    func testDeletingTheLastTableClearsTheCurrentTableRecord() throws {
        let a = try repo.insertTable(TimeTableEntity(name: "甲", startDate: "2026-09-07", isDefault: true))
        AppPrefs.shared.setCurrentTableId(a)
        defer { AppPrefs.shared.clearCurrentTableId() }
        try repo.deleteTable(a)
        XCTAssertNil(try repo.getDefaultTable())
        XCTAssertNil(AppPrefs.shared.getCurrentTableId(), "删的是最后一张表, 当前课表记录要清空")
    }

    func testUndoApplyFailureRollsBackDatabaseAndKeepsBothHistoryStacks() throws {
        try seedThreeActions()
        XCTAssertTrue(try repo.restoreLastSnapshot())
        let before = notifications
        try blockSnapshotInsertion()
        XCTAssertThrowsError(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A", "B"], "恢复删除已经发生, 事务仍必须完整回滚")
        XCTAssertEqual(try repo.getDefaultTable()?.name, "A")
        XCTAssertEqual(notifications, before)
        XCTAssertFalse(history.restoring)
        try unblockSnapshotInsertion()
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A"], "失败那一步仍可重试, 不能跳到空库")
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B"])
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B", "C"])
        XCTAssertFalse(try repo.redoLastUndo())
    }

    func testRedoApplyFailureRollsBackDatabaseAndKeepsBothHistoryStacks() throws {
        try seedThreeActions()
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertTrue(try repo.restoreLastSnapshot())
        let before = notifications
        try blockSnapshotInsertion()
        XCTAssertThrowsError(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A"])
        XCTAssertEqual(notifications, before)
        XCTAssertFalse(history.restoring)
        try unblockSnapshotInsertion()
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B"], "重做失败不能丢掉 B 这一步")
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B", "C"])
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A", "B"])
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A"])
    }

    func testUndoSnapshotReadFailureDoesNotConsumeHistory() throws {
        try seedThreeActions()
        XCTAssertTrue(try repo.restoreLastSnapshot())
        try db.dbQueue.write {
            try $0.execute(sql: "ALTER TABLE period_tables RENAME TO unavailable_period_tables")
        }
        XCTAssertThrowsError(try repo.restoreLastSnapshot())
        XCTAssertFalse(history.restoring)
        try db.dbQueue.write {
            try $0.execute(sql: "ALTER TABLE unavailable_period_tables RENAME TO period_tables")
        }
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A"])
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B"])
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B", "C"])
    }

    func testRedoSnapshotReadFailureDoesNotConsumeHistory() throws {
        try seedThreeActions()
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertTrue(try repo.restoreLastSnapshot())
        try db.dbQueue.write {
            try $0.execute(sql: "ALTER TABLE period_tables RENAME TO unavailable_period_tables")
        }
        XCTAssertThrowsError(try repo.redoLastUndo())
        XCTAssertFalse(history.restoring)
        try db.dbQueue.write {
            try $0.execute(sql: "ALTER TABLE unavailable_period_tables RENAME TO period_tables")
        }
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B"])
        XCTAssertTrue(try repo.redoLastUndo())
        XCTAssertEqual(try names(), ["A", "B", "C"])
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try names(), ["A", "B"])
    }
}
