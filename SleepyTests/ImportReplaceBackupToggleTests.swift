// ImportReplaceBackupToggleTests.swift — 「覆盖当前课表」先备份原课表的可选开关
// (← 对齐安卓 ImportSheet.kt:1386/1667/2311 的默认开关, #571 补充, GPL-3.0)。
//
// 背景: applyImportPreview(.replaceCurrent) 原来固定传 backupName, 用户永远会多出
// 一张备份表。安卓侧这是一个默认打开、用户可关掉的开关。本测试锁定: 开关打开时
// (默认)照旧备份; 关掉时 backupName 传 nil, repository 层不建备份表; 以及确认前
// 目标课表被删除时不写入、走友好提示, 不是裸抛一个本地化不到的系统错误。

import XCTest
@testable import Sleepy

final class ImportReplaceBackupToggleTests: XCTestCase {

    override func setUp() { super.setUp(); Sleepy.UndoManager.shared.clear() }
    override func tearDown() { Sleepy.UndoManager.shared.clear(); super.tearDown() }

    private func course(_ table: Int64 = 0, endWeek: Int = 16, name: String = "新课") -> CourseEntity {
        CourseEntity(groupId: "g", tableId: table, courseName: name, day: 1,
                     startNode: 1, step: 1, startWeek: 1, endWeek: endWeek, color: "#FF123456")
    }

    private struct Fixture {
        let repository: ScheduleRepository
        let target: Int64
        let preview: ImportPreview
    }

    /// 和 ImportReplacePrefillTests 同样的套路: 先建一张带课的原课表, 再解析出一份
    /// 覆盖用的预览, 直接喂给 applyImportPreview(.replaceCurrent)。
    private func fixture() throws -> Fixture {
        let database = try AppDatabase.inMemory()
        let repository = ScheduleRepository(database)
        let target = try repository.insertTable(TimeTableEntity(name: "原课表", startDate: "2026-09-07",
            maxWeek: 16, nodesPerDay: 1, timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#,
            isDefault: true))
        _ = try repository.insertCourse(course(target, name: "旧课"))
        let parsed = ScheduleParser.ParseResult(tableName: "导入的课表", startDate: "2026-10-05",
            courses: [course(0, name: "新课")], timeJson: #"[{"node":1,"start":"09:00","end":"09:45"}]"#,
            maxWeek: 18, undeclared: [])
        let preview = try XCTUnwrap(ImportSheet.buildImportPreview(parsed, targetTableId: target, repository: repository))
        return Fixture(repository: repository, target: target, preview: preview)
    }

    func testBackupOriginalDefaultsToTrueAndCreatesBackupTable() throws {
        let f = try fixture()
        let backupName = L10n.format("import_backup_name", "原课表")

        let savedId = ImportSheet.applyImportPreview(preview: f.preview, mode: .replaceCurrent,
            confirmedStartDateRaw: f.preview.parseResult.startDate,
            confirmedTableName: f.preview.parseResult.tableName,
            confirmedTimeJson: f.preview.parseResult.timeJson,
            // 不传 backupOriginal — 必须跟安卓默认值一样是"开"。
            onImported: {}, onError: { XCTFail($0) }, repository: f.repository)

        XCTAssertEqual(savedId, f.target)
        let backup = f.repository.try_firstTableNamed(backupName)
        XCTAssertNotNil(backup, "默认(不传开关)必须像以前一样先备份原课表")
        XCTAssertEqual(try f.repository.getCourses(try XCTUnwrap(backup).id).map(\.courseName), ["旧课"])
    }

    func testBackupOriginalFalseSkipsBackupTable() throws {
        let f = try fixture()
        let backupName = L10n.format("import_backup_name", "原课表")
        let beforeTableCount = try f.repository.getAllTables().count

        let savedId = ImportSheet.applyImportPreview(preview: f.preview, mode: .replaceCurrent,
            confirmedStartDateRaw: f.preview.parseResult.startDate,
            confirmedTableName: f.preview.parseResult.tableName,
            confirmedTimeJson: f.preview.parseResult.timeJson,
            backupOriginal: false,
            onImported: {}, onError: { XCTFail($0) }, repository: f.repository)

        XCTAssertEqual(savedId, f.target)
        XCTAssertNil(f.repository.try_firstTableNamed(backupName), "关掉备份开关后不应该多出备份表")
        XCTAssertEqual(try f.repository.getAllTables().count, beforeTableCount,
            "关掉备份开关是整表替换, 不新增也不减少课表行数")
        let after = try XCTUnwrap(f.repository.getTable(f.target))
        XCTAssertEqual(after.name, "导入的课表", "备份开关只影响是否备份, 覆盖写入本身照常生效")
        XCTAssertEqual(try f.repository.getCourses(f.target).map(\.courseName), ["新课"])
    }

    /// 确认框打开期间(比如用户在另一个窗口删了这张课表)目标课表已经不存在 —— 不能再
    /// 建一张空壳课表糊弄过去, 也不能让用户看到一句本地化不到的系统错误文案。
    func testApplyImportPreviewRejectsWhenTargetTableDeletedBeforeConfirm() throws {
        let f = try fixture()
        let beforeTableCount = try f.repository.getAllTables().count
        try f.repository.deleteTable(f.target)
        XCTAssertNil(try f.repository.getTable(f.target), "前置条件: 目标课表确实已经被删除")

        var reportedError: String?
        let savedId = ImportSheet.applyImportPreview(preview: f.preview, mode: .replaceCurrent,
            confirmedStartDateRaw: f.preview.parseResult.startDate,
            confirmedTableName: f.preview.parseResult.tableName,
            confirmedTimeJson: f.preview.parseResult.timeJson,
            onImported: { XCTFail("目标课表已删除, 不应该走到写入成功回调") },
            onError: { reportedError = $0 }, repository: f.repository)

        XCTAssertNil(savedId, "目标课表已删除, 不能返回一个\"写入成功\"的 id")
        XCTAssertEqual(reportedError, L10n.format("edit_table_not_found"),
            "必须提示课表数据未找到, 不是裸的系统错误文案")
        XCTAssertEqual(try f.repository.getAllTables().count, beforeTableCount - 1,
            "既没有把已删除的表复活, 也没有意外多建一张新表")
    }
}

private extension ScheduleRepository {
    /// 测试专用: 按名称找表, 找不到就返回 nil(不像 getTable(id) 那样需要已知 id)。
    func try_firstTableNamed(_ name: String) -> TimeTableEntity? {
        (try? getAllTables())?.first { $0.name == name }
    }
}
