import XCTest
import Combine
import GRDB
@testable import Sleepy

/// 测试与宿主 App 共用 AppPrefs.shared, 而内存库的课表 id 从 1 开始。
/// 建立时清掉选中记录, restore() 写回原值, 避免用例之间以及与宿主数据互相影响。
final class SavedTableSelection {
    private let original = AppPrefs.shared.getCurrentTableId()

    init() { AppPrefs.shared.clearCurrentTableId() }

    func restore() {
        if let original { AppPrefs.shared.setCurrentTableId(original) }
        else { AppPrefs.shared.clearCurrentTableId() }
    }
}

/// ← app/src/test/java/com/lingion/sleepy/ui/screen/schedule/TableSelectionTest.kt (逐条件)
final class TableSelectionTests: XCTestCase {
    private func table(_ id: Int64, isDefault: Bool = false) -> TimeTableEntity {
        TimeTableEntity(name: "Table \(id)", startDate: "2026-09-07", isDefault: isDefault, id: id)
    }

    private func check(_ name: String, _ expected: Int64?, _ tables: [TimeTableEntity],
                       selected: Int64?, previousDefault: Int64?, preserve: Bool,
                       line: UInt = #line) {
        XCTAssertEqual(resolveSelectedTableId(tables: tables, selectedTableId: selected,
            previousDefaultTableId: previousDefault, preserveSelection: preserve),
            expected, name, line: line)
    }

    func testSelectionFollowsNewDefaultButKeepsManualChoiceAndSurvivesDeletion() {
        let old = table(2)
        let oldDefault = table(1, isDefault: true)
        check("新默认表盖过之前选中的表", 3, [table(3, isDefault: true), old, table(1)],
              selected: 2, previousDefault: 1, preserve: true)
        check("没有手动选择时用默认表", 1, [table(3), old, oldDefault],
              selected: 1, previousDefault: 1, preserve: false)
        check("更新的表不抢走选中", 1, [old, oldDefault],
              selected: 1, previousDefault: 1, preserve: true)
        check("手动选择后, 默认标记还没写完", 2, [table(3), old, oldDefault],
              selected: 2, previousDefault: 1, preserve: true)
        check("手动选择后, 默认标记已写完", 2, [table(3), table(2, isDefault: true), table(1)],
              selected: 2, previousDefault: 1, preserve: true)
        check("选中的课表被删, 回到默认表", 1, [table(3), oldDefault],
              selected: 2, previousDefault: 1, preserve: true)
        check("没有课表", nil, [], selected: 2, previousDefault: 1, preserve: true)
        check("重启后用默认表而不是最新的表", 1, [old, oldDefault],
              selected: nil, previousDefault: nil, preserve: false)
    }
}

@MainActor
final class TableSelectionPersistenceTests: XCTestCase {
    private var selection: SavedTableSelection!
    private var previousDepth = 0

    override func setUp() async throws {
        try await super.setUp()
        selection = SavedTableSelection()
        previousDepth = Sleepy.UndoManager.shared.maxDepth
        Sleepy.UndoManager.shared.clear()
        Sleepy.UndoManager.shared.applyMaxDepth(5)
    }

    override func tearDown() async throws {
        selection.restore()
        Sleepy.UndoManager.shared.clear()
        Sleepy.UndoManager.shared.applyMaxDepth(previousDepth)
        try await super.tearDown()
    }

    private func wait(_ vm: ScheduleViewModel, _ condition: @escaping (ScheduleState) -> Bool) async {
        let ready = expectation(description: "课表状态已更新")
        let token = vm.$state.filter(condition).prefix(1).sink { _ in ready.fulfill() }
        await fulfillment(of: [ready], timeout: 3)
        token.cancel()
    }

    /// A 是默认表, B 不是; 两张表都没有课。
    private func makeRepo() throws -> (repo: ScheduleRepository, a: Int64, b: Int64) {
        let repo = ScheduleRepository(try AppDatabase.inMemory())
        let a = try repo.insertTable(TimeTableEntity(name: "A", startDate: "2026-09-07", isDefault: true))
        let b = try repo.insertTable(TimeTableEntity(name: "B", startDate: "2026-09-07"))
        return (repo, a, b)
    }

    func testRelaunchRestoresSavedSelection() async throws {
        let (repo, _, b) = try makeRepo()
        AppPrefs.shared.setCurrentTableId(b)
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }
        XCTAssertEqual(vm.state.selectedTableId, b)
    }

    func testMissingSavedTableFallsBackToDefault() async throws {
        let (repo, a, b) = try makeRepo()
        AppPrefs.shared.setCurrentTableId(b + 100)
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }
        XCTAssertEqual(vm.state.selectedTableId, a)
    }

    func testSelectingAndCreatingTablesSaveTheSelection() async throws {
        let (repo, _, b) = try makeRepo()
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }
        vm.selectTable(b)
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), b)

        _ = vm.createEmptyTable(commitSelection: false)
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), b, "未确认的新表不改变选中记录")
        let created = vm.createEmptyTable()
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), created)
    }

    func testDeletingEveryTableClearsTheSelection() async throws {
        let (repo, a, b) = try makeRepo()
        AppPrefs.shared.setCurrentTableId(b)
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }
        try repo.deleteTable(a)
        try repo.deleteTable(b)
        await wait(vm) { $0.tables.isEmpty && $0.selectedTableId == nil }
        XCTAssertNil(AppPrefs.shared.getCurrentTableId())
    }

    func testUndoingAnEarlierEditKeepsHomeWidgetAndReminderOnTheSelectedTable() async throws {
        let (repo, a, b) = try makeRepo()
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }
        var edited = try XCTUnwrap(repo.getTable(a))
        edited.name = "A 改名"
        try repo.updateTable(edited)
        vm.selectTable(b)
        await wait(vm) { $0.selectedTableId == b && $0.currentTable?.isDefault == true }

        XCTAssertTrue(vm.undoLastChange())
        await wait(vm) { state in state.tables.contains { $0.id == a && $0.name == "A" } }
        XCTAssertEqual(vm.state.selectedTableId, b)
        XCTAssertEqual(WidgetTableResolver.resolveCurrentTable(repo)?.id, b)
        XCTAssertEqual(try repo.getReminderTables().filter(\.reminderEnabled).map(\.id), [b])
    }

    func testDeletingTheSelectedDefaultTableHandsOverDefaultAndSelection() async throws {
        let (repo, a, b) = try makeRepo()
        AppPrefs.shared.setCurrentTableId(a)
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }
        vm.deleteTable(a)
        await wait(vm) { $0.tables.count == 1 && $0.selectedTableId == b }
        XCTAssertEqual(try repo.getDefaultTable()?.id, b)
        XCTAssertEqual(AppPrefs.shared.getCurrentTableId(), b)
    }

    func testWidgetFollowsTheSelectedTableBeforeDefaultAndCourseCount() throws {
        let (repo, a, b) = try makeRepo()
        _ = try repo.insertCourse(CourseEntity(groupId: "g", tableId: a, courseName: "课", day: 1,
            startNode: 1, step: 1, startWeek: 1, endWeek: 16, color: "#FF6750A4"))
        XCTAssertEqual(WidgetTableResolver.resolveCurrentTable(repo)?.id, a)
        AppPrefs.shared.setCurrentTableId(b)
        XCTAssertEqual(WidgetTableResolver.resolveCurrentTable(repo)?.id, b, "选中的表没有课也用它")
        AppPrefs.shared.setCurrentTableId(b + 100)
        XCTAssertEqual(WidgetTableResolver.resolveCurrentTable(repo)?.id, a, "选中记录失效时回到默认表")
    }

    func testSelectionReachesTheWidgetExtensionStore() throws {
        let names = (0..<2).map { _ in "table-selection-\(UUID().uuidString)" }
        let app = try XCTUnwrap(UserDefaults(suiteName: names[0]))
        let shared = try XCTUnwrap(UserDefaults(suiteName: names[1]))
        defer {
            app.removePersistentDomain(forName: names[0])
            shared.removePersistentDomain(forName: names[1])
        }
        let prefs = AppPrefs(defaults: app, widgetSharedDefaults: shared)
        let widget = AppPrefs(defaults: .standard, widgetSharedDefaults: shared, role: .widgetExtension)
        prefs.setCurrentTableId(7)
        XCTAssertEqual(widget.getCurrentTableId(), 7)
        prefs.clearCurrentTableId()
        XCTAssertNil(widget.getCurrentTableId())
    }

    func testDiscardingDraftTableKeepsUndoAndRedoHistory() async throws {
        let (repo, a, _) = try makeRepo()
        Sleepy.UndoManager.shared.clear()
        var edited = try XCTUnwrap(repo.getTable(a))
        edited.name = "A 改名"
        try repo.updateTable(edited)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.tables.count == 2 }

        let draft = vm.createEmptyTable(commitSelection: false)
        vm.discardNewTable(draft, fallbackId: a)
        await wait(vm) { $0.tables.count == 2 }

        XCTAssertEqual(try repo.getAllTables().count, 2)
        XCTAssertFalse(repo.canUndo, "放弃的空表不应进撤回栈")
        XCTAssertTrue(repo.canRedo, "建表前的重做记录应保留")
    }

    func testFailedTableInsertKeepsSelectionAndReportsIt() async throws {
        let db = try AppDatabase.inMemory()
        let repo = ScheduleRepository(db)
        let a = try repo.insertTable(TimeTableEntity(name: "A", startDate: "2026-09-07", isDefault: true))
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.selectedTableId == a }
        var failures: [String] = []
        let token = vm.writeFailures.sink { failures.append($0) }
        defer { token.cancel() }
        try await db.dbQueue.write {
            try $0.execute(sql: "CREATE TRIGGER block_insert BEFORE INSERT ON time_tables BEGIN SELECT RAISE(ABORT, 'x'); END")
        }

        XCTAssertEqual(vm.createEmptyTable(), 0)
        XCTAssertEqual(vm.state.selectedTableId, a)
        XCTAssertEqual(failures.count, 1)
    }

    func testFailedUndoIsNotReportedAsEmptyHistory() async throws {
        let db = try AppDatabase.inMemory()
        let repo = ScheduleRepository(db)
        let a = try repo.insertTable(TimeTableEntity(name: "A", startDate: "2026-09-07", isDefault: true))
        let vm = ScheduleViewModel(repo: repo)
        await wait(vm) { $0.selectedTableId == a }
        var failures: [String] = []
        let token = vm.writeFailures.sink { failures.append($0) }
        defer { token.cancel() }
        try await db.dbQueue.write {
            try $0.execute(sql: "CREATE TRIGGER block_delete BEFORE DELETE ON time_tables BEGIN SELECT RAISE(ABORT, 'x'); END")
        }

        XCTAssertTrue(vm.undoLastChange(), "写库失败不能当作没有可撤回的操作")
        XCTAssertEqual(failures.count, 1)
    }

    func testNewTableStartDateIsGregorianLastMonday() throws {
        let wednesday = try XCTUnwrap(DateUtils.parseDate("2026-12-23"))
        XCTAssertEqual(ScheduleViewModel.newTableStartDate(now: wednesday), "2026-12-14")
    }

    func testWatchPayloadCarriesTheSelectionAndOlderPayloadsStillDecode() throws {
        let (repo, _, b) = try makeRepo()
        AppPrefs.shared.setCurrentTableId(b)
        let context = WatchSyncSnapshot.encodeToApplicationContext(WatchSyncSnapshot.capture(repo: repo))
        XCTAssertEqual(try XCTUnwrap(WatchSyncSnapshot.decode(from: context)).prefs?.selectedTableId, b)

        var older = context
        var payload = try XCTUnwrap(older[WatchSyncSnapshot.keySyncPayload] as? [String: Any])
        var prefs = try XCTUnwrap(payload["prefs"] as? [String: Any])
        prefs.removeValue(forKey: "selectedTableId")
        payload["prefs"] = prefs
        older[WatchSyncSnapshot.keySyncPayload] = payload
        let decoded = try XCTUnwrap(WatchSyncSnapshot.decode(from: older))
        XCTAssertNotNil(decoded.prefs)
        XCTAssertNil(decoded.prefs?.selectedTableId)
    }
}

/// 审计回归: 删表确认的课程数取被编辑课表, 不取主页当前选中课表。
@MainActor
final class TableDeletionCourseCountTests: XCTestCase {
    private var selection: SavedTableSelection!

    override func setUp() async throws {
        try await super.setUp()
        selection = SavedTableSelection()
    }

    override func tearDown() async throws {
        selection.restore()
        try await super.tearDown()
    }

    func testCountFollowsEditedTableNotSelectedTable() throws {
        let db = try AppDatabase.inMemory()
        let repo = ScheduleRepository(db)
        let selected = try db.timeTableDao.insert(
            TimeTableEntity(name: "当前课表", startDate: "2026-09-07", isDefault: true))
        let edited = try db.timeTableDao.insert(
            TimeTableEntity(name: "另一张课表", startDate: "2026-09-07"))
        for day in 1...3 {
            _ = try db.courseDao.insert(CourseEntity(
                groupId: UUID().uuidString, tableId: edited, courseName: "课程\(day)",
                day: day, startNode: 1, step: 1, startWeek: 1, endWeek: 16, color: "#FF123456"))
        }
        let vm = ScheduleViewModel(repo: repo)

        XCTAssertEqual(vm.courseCountForDeletion(tableId: edited), 3)
        XCTAssertEqual(vm.courseCountForDeletion(tableId: selected), 0)
    }
}
