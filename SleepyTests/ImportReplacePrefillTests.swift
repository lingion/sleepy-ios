// ImportReplacePrefillTests.swift — ← Android ImportPreviewTest.kt (replacePrefill / replacedMaxWeek)
// #571/undeclared: 覆盖已有课表时, 解析器没声明的名称、开学日期、总周数要沿用原课表,
// 不能写成解析器自己的占位文案、今天的日期或课程算出来的周数。

import XCTest
@testable import Sleepy

final class ImportReplacePrefillTests: XCTestCase {

    override func setUp() { super.setUp(); Sleepy.UndoManager.shared.clear() }
    override func tearDown() { Sleepy.UndoManager.shared.clear(); super.tearDown() }

    private func course(_ table: Int64 = 0, endWeek: Int = 16, name: String = "高数") -> CourseEntity {
        CourseEntity(groupId: "g", tableId: table, courseName: name, day: 1,
                     startNode: 1, step: 1, startWeek: 1, endWeek: endWeek, color: "#FF123456")
    }

    private func table(name: String = "原课表", startDate: String = "2026-09-07",
                       timeJson: String = #"[{"node":1,"start":"08:00","end":"08:45"}]"#,
                       periodTableId: Int64? = nil) -> TimeTableEntity {
        TimeTableEntity(name: name, startDate: startDate, maxWeek: 16, nodesPerDay: 1,
                        timeJson: timeJson, periodTableId: periodTableId)
    }

    // ---- replacePrefill: 名称 / 开学日期 ----

    func testUndeclaredNameAndStartDateFallBackToExistingTable() {
        let parsed = ScheduleParser.ParseResult(tableName: "导入的课表", startDate: "2026-12-28",
            courses: [course()], undeclared: [.name, .startDate])
        let prefill = replacePrefill(parsed, table: table(), bound: nil)
        XCTAssertEqual(prefill.tableName, "原课表", "名称没声明, 必须沿用原课表, 不能用解析器的占位文案")
        XCTAssertEqual(prefill.startDate, "2026-09-07", "开学日期没声明, 必须沿用原课表, 不能用今天的日期")
    }

    func testDeclaredNameAndStartDateWin() {
        let parsed = ScheduleParser.ParseResult(tableName: "新课表", startDate: "2027-02-22",
            courses: [course()], undeclared: [])
        let prefill = replacePrefill(parsed, table: table(), bound: nil)
        XCTAssertEqual(prefill.tableName, "新课表")
        XCTAssertEqual(prefill.startDate, "2027-02-22")
    }

    func testBlankNameOrStartDateFallsBackEvenWhenNotMarkedUndeclared() {
        // 防御性: 哪怕调用方忘了标 undeclared, 空字符串也不能真的写进课表。
        let parsed = ScheduleParser.ParseResult(tableName: "", startDate: "", courses: [course()])
        let prefill = replacePrefill(parsed, table: table(), bound: nil)
        XCTAssertEqual(prefill.tableName, "原课表")
        XCTAssertEqual(prefill.startDate, "2026-09-07")
    }

    // ---- replacePrefill: 共享作息表保留 / 解绑 ----

    func testBoundPeriodKeptWhenImportDoesNotDeclareItsOwnTime() {
        let bound = PeriodTableEntity(name: "共享作息", nodesPerDay: 1,
            timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#, id: 7)
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course()], timeJson: "", undeclared: [])
        let prefill = replacePrefill(parsed, table: table(periodTableId: 7), bound: bound)
        XCTAssertEqual(prefill.bindPeriodTableId, 7, "导入没带自己的作息, 继续绑着原共享作息表")
    }

    func testBoundPeriodKeptWhenImportDeclaresTheSameSlots() {
        let slots = #"[{"node":1,"start":"08:00","end":"08:45"}]"#
        let bound = PeriodTableEntity(name: "共享作息", nodesPerDay: 1, timeJson: slots, id: 7)
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course()], timeJson: slots, undeclared: [])
        let prefill = replacePrefill(parsed, table: table(periodTableId: 7), bound: bound)
        XCTAssertEqual(prefill.bindPeriodTableId, 7, "导入声明的节次与共享作息一致, 不因换季解绑")
    }

    func testBoundPeriodReleasedWhenImportDeclaresDifferentSlots() {
        let bound = PeriodTableEntity(name: "共享作息", nodesPerDay: 1,
            timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#, id: 7)
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course()], timeJson: #"[{"node":1,"start":"09:00","end":"09:45"}]"#, undeclared: [])
        let prefill = replacePrefill(parsed, table: table(periodTableId: 7), bound: bound)
        XCTAssertNil(prefill.bindPeriodTableId, "导入声明了不同的节次, 不再续绑原共享作息表")
    }

    // ---- replacedMaxWeek ----

    func testDeclaredMaxWeekWins() {
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course(endWeek: 10)], maxWeek: 18, undeclared: [])
        XCTAssertEqual(replacedMaxWeek(parsed, currentMaxWeek: 25), 18)
    }

    func testUndeclaredMaxWeekFallsBackToCurrentNotParserPlaceholder() {
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course(endWeek: 10)], maxWeek: 20, undeclared: [.maxWeek])
        XCTAssertEqual(replacedMaxWeek(parsed, currentMaxWeek: 25), 25,
            "总周数没声明, 20 是解析器自己的占位值, 必须沿用原课表的 25")
    }

    func testMaxWeekNeverShrinksBelowCourseReachEvenWhenDeclaredSmaller() {
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course(endWeek: 24)], maxWeek: 5, undeclared: [])
        XCTAssertEqual(replacedMaxWeek(parsed, currentMaxWeek: 25), 24,
            "课程实际排到 24 周, 声明的 5 周不能把课程截断")
    }

    func testMaxWeekLengthensWhenCoursesReachFurtherThanCurrent() {
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07",
            courses: [course(endWeek: 24)], maxWeek: 0, undeclared: [.maxWeek])
        XCTAssertEqual(replacedMaxWeek(parsed, currentMaxWeek: 5), 24,
            "没声明周数可以把课表延长, 不能让课程超出周数范围")
    }

    // ---- 端到端: applyImportPreview(.replaceCurrent) 必须真正走 replacePrefill/
    //      replacedMaxWeek 并改用 replaceTableWithImport(带备份), 不是老的
    //      replaceImportedTable(从不备份、周数直接信解析结果) ----

    func testApplyImportPreviewReplaceCurrentGoesThroughReplacePrefillAndBacksUpTheOldTable() throws {
        let database = try AppDatabase.inMemory()
        let repository = ScheduleRepository(database)
        let target = try repository.insertTable(TimeTableEntity(name: "原课表", startDate: "2026-09-07",
            maxWeek: 16, nodesPerDay: 1, timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#,
            isDefault: true))
        _ = try repository.insertCourse(course(target, name: "旧课"))

        // 纯文本格式: 没有名称、开学日期这两列, 总周数也没声明; 解析器填的是占位文案、
        // 今天的日期和课程算出来的周数 —— 这里先重放 UI 在弹确认框前做的
        // replacePrefill/replacedMaxWeek 运算, 和 ImportSheet.swift 真正传给
        // applyImportPreview 的参数保持一致。
        let parsed = ScheduleParser.ParseResult(tableName: "导入的课表", startDate: "2026-12-28",
            courses: [course(0, endWeek: 20, name: "新课")], timeJson: "", maxWeek: 20,
            undeclared: [.name, .startDate, .maxWeek])
        let existingTable = try XCTUnwrap(repository.getTable(target))
        let prefill = replacePrefill(parsed, table: existingTable, bound: nil)
        let preview = try XCTUnwrap(ImportSheet.buildImportPreview(parsed, targetTableId: target, repository: repository))

        let savedId = ImportSheet.applyImportPreview(preview: preview, mode: .replaceCurrent,
            confirmedStartDateRaw: prefill.startDate, confirmedTableName: prefill.tableName,
            confirmedTimeJson: prefill.timeJson, onImported: {}, onError: { XCTFail($0) },
            bindPeriodTableId: prefill.bindPeriodTableId, repository: repository)

        XCTAssertEqual(savedId, target)
        let after = try XCTUnwrap(repository.getTable(target))
        XCTAssertEqual(after.name, "原课表", "名称没声明, 走一遍 replacePrefill 之后覆盖结果必须还是原课表的名字")
        XCTAssertEqual(after.startDate, "2026-09-07", "开学日期没声明, 覆盖结果必须还是原课表的日期")
        XCTAssertEqual(after.maxWeek, 20, "总周数没声明, 20 是课程实际排到的周次, 不是解析器的占位值")

        let backupName = L10n.format("import_backup_name", "原课表")
        let backup = try XCTUnwrap(repository.getAllTables().first { $0.name == backupName },
            "覆盖当前课表必须像安卓 #571 一样在同一事务内先备份原表")
        XCTAssertEqual(try repository.getCourses(backup.id).map(\.courseName), ["旧课"], "备份表必须带着原课程")
    }
}
