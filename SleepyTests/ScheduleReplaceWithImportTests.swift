// ScheduleReplaceWithImportTests.swift — ← Android ScheduleRepository.replaceTableWithImport
// 测试锁 (#571 恢复覆盖当前课表, GPL-3.0)。

import XCTest
import GRDB
@testable import Sleepy

final class ScheduleReplaceWithImportTests: XCTestCase {
    private var previousDepth = 5

    override func setUp() {
        super.setUp()
        previousDepth = Sleepy.UndoManager.shared.maxDepth
        Sleepy.UndoManager.shared.clear()
        Sleepy.UndoManager.shared.applyMaxDepth(5)
    }

    override func tearDown() {
        Sleepy.UndoManager.shared.clear()
        Sleepy.UndoManager.shared.applyMaxDepth(previousDepth)
        super.tearDown()
    }

    private func course(_ table: Int64, name: String = "Incoming", day: Int = 2,
                        node: Int = 1, step: Int = 1, endWeek: Int = 16,
                        groupId: String = "default-group") -> CourseEntity {
        CourseEntity(groupId: groupId, tableId: table, courseName: name,
            day: day, startNode: node, step: step, startWeek: 1, endWeek: endWeek, color: "#FF123456")
    }

    private struct Fixture {
        let database: AppDatabase
        let repository: ScheduleRepository
        let target: Int64
        let other: Int64
    }

    private func fixture(targetIsDefault: Bool = false) throws -> Fixture {
        let database = try AppDatabase.inMemory()
        let repository = ScheduleRepository(database)
        let target = try repository.insertTable(TimeTableEntity(name: "原课表", startDate: "2026-09-07", maxWeek: 16,
            nodesPerDay: 1, timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#, color: "#FFAABBCC",
            isDefault: targetIsDefault))
        let other = try repository.insertTable(TimeTableEntity(name: "另一张", startDate: "2026-09-07",
            isDefault: !targetIsDefault))
        _ = try repository.insertCourse(course(target, name: "旧课", day: 1, node: 1))
        // 未手动设置时, 非当前课表的提醒本来就算关闭, 直接关不会写库。先开再关, 才留下手动选择。
        try repository.setTableReminderEnabled(id: target, enabled: true)
        try repository.setTableReminderEnabled(id: target, enabled: false)
        Sleepy.UndoManager.shared.clear()
        return Fixture(database: database, repository: repository, target: target, other: other)
    }

    private func importedTable(name: String = "导入课表", startDate: String = "2026-10-05",
                               timeJson: String = #"[{"node":1,"start":"09:00","end":"09:45"}]"#) -> TimeTableEntity {
        TimeTableEntity(name: name, startDate: startDate, maxWeek: 20, nodesPerDay: 1, timeJson: timeJson)
    }

    /// 撤回必须完整还原三张表, 不是只有课表名或课程名对得上。
    private struct FullSnapshot: Equatable {
        let tables: [TimeTableEntity]
        let courses: [CourseEntity]
        let periods: [PeriodTableEntity]
    }

    private func fullSnapshot(_ f: Fixture) throws -> FullSnapshot {
        FullSnapshot(
            tables: try f.repository.getAllTables().sorted { $0.id < $1.id },
            courses: try f.database.courseDao.getAllCourses().sorted { $0.id < $1.id },
            periods: try f.repository.getAllPeriodTables().sorted { $0.id < $1.id })
    }

    func testReplaceSwapsFieldsAndCoursesButKeepsIdColorAndReminder() throws {
        let f = try fixture()
        let before = try XCTUnwrap(f.repository.getTable(f.target))
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0, name: "新课", day: 3, node: 1)])
        let after = try XCTUnwrap(f.repository.getTable(f.target))
        XCTAssertEqual(after.id, before.id)
        XCTAssertEqual(after.color, before.color, "颜色沿用原课表")
        XCTAssertEqual(before.reminderOverride, false, "准备数据须带有手动关闭的提醒")
        XCTAssertEqual(after.reminderOverride, before.reminderOverride, "手动提醒选择沿用原课表")
        XCTAssertEqual(after.reminderEnabled, before.reminderEnabled, "提醒设置沿用原课表")
        XCTAssertEqual(after.name, "导入课表")
        XCTAssertEqual(after.startDate, "2026-10-05")
        XCTAssertEqual(after.maxWeek, 20)
        XCTAssertEqual(after.timeJson, #"[{"node":1,"start":"09:00","end":"09:45"}]"#)
        let courses = try f.repository.getCourses(f.target)
        XCTAssertEqual(courses.map(\.courseName), ["新课"])
    }

    func testReplaceKeepsOriginalNameWhenImportedNameMatches() throws {
        let f = try fixture()
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(name: "原课表"),
            courses: [course(0)])
        XCTAssertEqual(try f.repository.getTable(f.target)?.name, "原课表")
    }

    func testReplaceRenamesToAvoidCollisionWithAnotherTable() throws {
        let f = try fixture()
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(name: "另一张"),
            courses: [course(0)])
        XCTAssertEqual(try f.repository.getTable(f.target)?.name, "另一张2", "与现有课表重名时取一个不冲突的名字")
    }

    func testReplaceAlwaysMakesTheTableDefault() throws {
        let f = try fixture(targetIsDefault: false)
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0)])
        XCTAssertEqual(try f.repository.getDefaultTable()?.id, f.target, "覆盖的是正在展示的课表, 覆盖后应成为默认表")
    }

    func testReplaceRejectsEmptyCourses() throws {
        let f = try fixture()
        XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: []))
    }

    func testReplaceRejectsNonPositiveWeekCount() throws {
        let f = try fixture()
        var bad = importedTable(); bad.maxWeek = 0
        XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target, imported: bad, courses: [course(0)]))
    }

    func testReplaceThrowsForMissingTable() throws {
        let f = try fixture()
        XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target + 999, imported: importedTable(),
            courses: [course(0)]))
    }

    func testReplaceThrowsForMissingBoundPeriodTable() throws {
        let f = try fixture()
        XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0)], bindPeriodTableId: 999))
    }

    func testReplaceRejectsCoursesOutsideTheIncomingSchedule() throws {
        let f = try fixture()
        XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0, node: 5)]), "导入课程超出导入作息覆盖的节次时拒绝写入")
    }

    /// ← Android CourseUpdateRepositoryTest.rejectedReplacementLeavesTheTimetableUntouched:
    /// 没有课程、或课程排到了导入作息覆盖不到的节次, 两种情况都必须在没有发生任何写入的
    /// 前提下被拒绝 —— 哪怕调用方要求先备份, 校验失败也不能真的多出一张备份表;
    /// 既然什么都没写, 撤回栈也不该多出一层可撤回的记录。
    func testRejectedReplacementLeavesTheTimetableUntouchedAndDoesNotCreateABackupOrUndoEntry() throws {
        let f = try fixture()
        let beforeTable = try XCTUnwrap(f.repository.getTable(f.target))
        let beforeCourses = try f.repository.getCourses(f.target)
        let beforeTableCount = try f.repository.getAllTables().count

        let rejections: [[CourseEntity]] = [[], [course(0, node: 9)]]
        for courses in rejections {
            XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
                courses: courses, backupName: "Before import"))
        }

        XCTAssertEqual(try f.repository.getTable(f.target), beforeTable, "原课表逐字段原样保留")
        XCTAssertEqual(try f.repository.getCourses(f.target), beforeCourses, "原课程原样保留")
        XCTAssertEqual(try f.repository.getAllTables().count, beforeTableCount,
            "校验失败在写入之前, 哪怕传了 backupName 也不该多出一张备份表")
        XCTAssertFalse(f.repository.canUndo, "什么都没写入, 撤回栈不该多出一层")
    }

    func testReplaceRebindsExistingSharedPeriodTableWithoutEditingIt() throws {
        let f = try fixture()
        let period = try f.repository.insertPeriodTable(PeriodTableEntity(name: "共享作息", nodesPerDay: 2,
            timeJson: #"[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"09:00","end":"09:45"}]"#))
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0, node: 1)],
            bindPeriodTableId: period)
        let after = try XCTUnwrap(f.repository.getTable(f.target))
        XCTAssertEqual(after.periodTableId, period)
        let periodAfter = try XCTUnwrap(f.repository.getPeriodTable(period))
        XCTAssertEqual(periodAfter.name, "共享作息", "共享作息表只重新绑定, 不被就地改写")
    }

    func testReplaceInsertsAndBindsANewPeriodTableWhenGiven() throws {
        let f = try fixture()
        let newPeriod = PeriodTableEntity(name: "新作息", nodesPerDay: 1,
            timeJson: #"[{"node":1,"start":"09:00","end":"09:45"}]"#)
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0)],
            periodTable: newPeriod)
        let after = try XCTUnwrap(f.repository.getTable(f.target))
        let boundId = try XCTUnwrap(after.periodTableId)
        let bound = try XCTUnwrap(f.repository.getPeriodTable(boundId))
        XCTAssertEqual(bound.name, "新作息")
        XCTAssertEqual(bound.timeJson, newPeriod.timeJson)
    }

    func testReplaceClearsThePreBindSnapshot() throws {
        let f = try fixture()
        var edited = try XCTUnwrap(f.repository.getTable(f.target))
        edited.preBindSnapshotJson = "{\"t\":\"x\"}"
        try f.repository.updateTable(edited)
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0)])
        XCTAssertEqual(try f.repository.getTable(f.target)?.preBindSnapshotJson, "")
    }

    func testReplaceKeepsColorForSameNamedCourseAcrossTheOverwrite() throws {
        let f = try fixture()
        let oldCourses = try f.repository.getCourses(f.target)
        XCTAssertEqual(oldCourses.map(\.courseName), ["旧课"])
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0, name: "旧课", day: 5, node: 1, groupId: "incoming-placeholder")])
        let after = try f.repository.getCourses(f.target)
        XCTAssertEqual(after.first?.groupId, oldCourses.first?.groupId,
            "导入内容里同名课程按名字认亲, 沿用原课程组, 颜色跟着保留")
    }

    func testReplaceKeepsProvidedGroupIdsWhenKeepGroupsIsTrue() throws {
        let f = try fixture()
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0, name: "新课", groupId: "authoritative-group")], keepGroups: true)
        let after = try f.repository.getCourses(f.target)
        XCTAssertEqual(after.first?.groupId, "authoritative-group")
    }

    func testReplaceCanBeBackedUpAndUndone() throws {
        let f = try fixture()
        var authorized = try XCTUnwrap(f.repository.getTable(f.target))
        authorized.jwSchoolSourceJson = JwImportDraftCodec.toSchoolSourceJson(
            JwSchoolInfo(sortKey: "Q", name: "示例大学", url: "https://jw.example.edu.cn"))
        authorized.jwSchoolSourceVerified = true
        try f.repository.updateTable(authorized)
        let originalCourseNames = try f.repository.getCourses(f.target).map(\.courseName)
        let before = try fullSnapshot(f)
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0, name: "新课")], backupName: "备份名")
        XCTAssertEqual(try f.repository.getCourses(f.target).map(\.courseName), ["新课"])
        let backup = try XCTUnwrap(f.repository.getAllTables().first { $0.name == "备份名" })
        XCTAssertEqual(try f.repository.getCourses(backup.id).map(\.courseName), originalCourseNames)
        XCTAssertFalse(backup.isDefault)
        XCTAssertFalse(backup.reminderEnabled, "备份表不参与提醒")
        // ← 对齐安卓 insertImportBackup: 备份表不继承教务认证来源, 否则会被
        //   误判成"已验证学校"走进教务更新入口。
        XCTAssertEqual(backup.jwSchoolSourceJson, "")
        XCTAssertFalse(backup.jwSchoolSourceVerified)

        XCTAssertTrue(try f.repository.restoreLastSnapshot())
        // ← 撤回必须完整还原 time_tables/courses/period_tables 三张表,
        //   不能只比课表名或课程名对得上; 备份表也要随撤回一起消失。
        XCTAssertEqual(try fullSnapshot(f), before, "撤回后三张表必须逐行逐字段还原")
        XCTAssertNil(try f.repository.getAllTables().first { $0.name == "备份名" }, "撤回连备份表一起撤销")
    }

    /// 覆盖时没有指定已有作息表, 传入一张全新作息表并绑定; 撤回必须连同
    /// 这张新插入的作息表一起撤销, 三张表恢复到覆盖之前的原样。
    func testUndoOfReplaceThatCreatedANewPeriodTableRestoresFullState() throws {
        let f = try fixture()
        let before = try fullSnapshot(f)
        let newPeriod = PeriodTableEntity(name: "新作息", nodesPerDay: 1,
            timeJson: #"[{"node":1,"start":"09:00","end":"09:45"}]"#)
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0, name: "新课")],
            periodTable: newPeriod)
        let after = try XCTUnwrap(f.repository.getTable(f.target))
        XCTAssertNotNil(after.periodTableId)
        XCTAssertEqual(try f.repository.getAllPeriodTables().count, 1)

        XCTAssertTrue(try f.repository.restoreLastSnapshot())
        XCTAssertEqual(try fullSnapshot(f), before, "撤回必须连同新插入的作息表一起撤销")
    }

    /// 覆盖时改绑到一张已存在的共享作息表(而不是新建); 撤回必须把目标课表的
    /// 绑定、课程与那张共享作息表本身全部还原到覆盖之前, 共享作息表不能
    /// 被就地改写也不能被撤回连带删除(它在覆盖前就已存在于库里)。
    func testUndoOfReplaceThatRebindsAnExistingSharedPeriodTableRestoresFullState() throws {
        let f = try fixture()
        let sharedPeriod = try f.repository.insertPeriodTable(PeriodTableEntity(name: "共享作息", nodesPerDay: 2,
            timeJson: #"[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"09:00","end":"09:45"}]"#))
        Sleepy.UndoManager.shared.clear()
        let before = try fullSnapshot(f)
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0, name: "新课", node: 1)],
            bindPeriodTableId: sharedPeriod)
        let after = try XCTUnwrap(f.repository.getTable(f.target))
        XCTAssertEqual(after.periodTableId, sharedPeriod)
        XCTAssertEqual(try f.repository.getAllPeriodTables().count, 1, "改绑不新建作息表")

        XCTAssertTrue(try f.repository.restoreLastSnapshot())
        XCTAssertEqual(try fullSnapshot(f), before,
            "撤回必须把目标课表的绑定、课程与共享作息表本身全部还原")
    }

    func testReplaceFiresOnDataChangedExactlyOnce() throws {
        let f = try fixture()
        var changed = 0
        f.repository.onDataChangedHook = { changed += 1 }
        try f.repository.replaceTableWithImport(f.target, imported: importedTable(), courses: [course(0)])
        XCTAssertEqual(changed, 1)
    }

    /// ← 覆盖写入必须在一个事务里完成: 旧课程已删、新课程已插、备份表已建之后才
    /// 失败, 整笔事务(含备份表)必须原样回滚, 不是只有"写库之前就抛错"这一种
    /// 失败路径才安全。用一个只在 UPDATE time_tables 时才触发的 ABORT 触发器,
    /// 逼失败发生在 table.update(db) 这一步(排在删课/插课/插备份/补色之后、
    /// setDefaultInDb 之前)。
    private func colorFingerprints(_ database: AppDatabase) throws -> [String] {
        try database.dbQueue.read { db in
            try CourseColorEntity.fetchAll(db,
                sql: "SELECT tableKey, groupId, hue FROM course_colors ORDER BY tableKey, groupId")
        }.map { "\($0.tableKey)|\($0.groupId)|\($0.hue)" }
    }

    func testReplaceRollsBackEverythingWhenTheWriteFailsAfterCoursesAreDeleted() throws {
        let f = try fixture()
        let beforeTables = try f.repository.getAllTables()
        let beforeCourses = try f.repository.getCourses(f.target)
        let beforePeriodTables = try f.repository.getAllPeriodTables()
        let beforeColors = try colorFingerprints(f.database)
        var changed = 0
        f.repository.onDataChangedHook = { changed += 1 }

        try f.database.dbQueue.write { db in
            try db.execute(sql: """
                CREATE TRIGGER replace_import_block_update BEFORE UPDATE ON time_tables
                BEGIN SELECT RAISE(ABORT, 'injected replace failure'); END;
                """)
        }
        defer {
            try? f.database.dbQueue.write { try $0.execute(sql: "DROP TRIGGER IF EXISTS replace_import_block_update") }
        }

        XCTAssertThrowsError(try f.repository.replaceTableWithImport(f.target, imported: importedTable(),
            courses: [course(0, name: "新课")], backupName: "备份名"),
            "删旧课程、插新课程、建备份都已执行之后, 更新课表这一步失败, 事务必须整体回滚")

        XCTAssertEqual(try f.repository.getAllTables(), beforeTables, "失败后课表整表必须与之前逐字段相同, 不留下备份表")
        XCTAssertEqual(try f.repository.getCourses(f.target), beforeCourses, "失败后课程必须与之前逐字段相同")
        XCTAssertEqual(try f.repository.getAllPeriodTables(), beforePeriodTables, "失败后作息表必须与之前逐字段相同")
        XCTAssertEqual(try colorFingerprints(f.database), beforeColors, "失败后课程颜色表必须与之前逐字段相同")
        XCTAssertEqual(changed, 0, "写入失败不应触发 onDataChanged")
    }
}
