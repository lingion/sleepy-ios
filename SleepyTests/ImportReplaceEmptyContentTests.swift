// ImportReplaceEmptyContentTests.swift — 「覆盖当前课表」没有课程时不能写入
// (← 对齐安卓 ImportSheet.kt acceptPreview 的 courses.isEmpty 分支, GPL-3.0)。
//
// 背景: 安卓侧在接受一份解析结果、还没弹出预览/确认框之前就先判断
// `value.parseResult.courses.isEmpty` —— 没有课程就直接报"内容为空", 根本不让用户
// 走到"覆盖当前课表"这个选项。iOS 这一支(targetTableId 为 nil 的通用导入入口)原来
// 没有这层拦截, 会让一份空解析结果进预览弹窗, 「覆盖当前课表」按钮仍然可以点,
// 点下去才在仓库层 throw 一个没有本地化文案的系统错误。

import XCTest
@testable import Sleepy

final class ImportReplaceEmptyContentTests: XCTestCase {

    override func setUp() { super.setUp(); Sleepy.UndoManager.shared.clear() }
    override func tearDown() { Sleepy.UndoManager.shared.clear(); super.tearDown() }

    private func course(_ table: Int64 = 0, name: String = "新课") -> CourseEntity {
        CourseEntity(groupId: "g", tableId: table, courseName: name, day: 1,
                     startNode: 1, step: 1, startWeek: 1, endWeek: 16, color: "#FF123456")
    }

    // ---- parseResultShowableInPreview: 纯函数, 直接锁行为 ----

    func testEmptyCoursesWithoutPeriodTableIsNotShowable() {
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07", courses: [])
        XCTAssertFalse(parseResultShowableInPreview(parsed), "没有课程也没有作息表区块, 没什么可预览的")
    }

    func testNonEmptyCoursesIsShowable() {
        let parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07", courses: [course()])
        XCTAssertTrue(parseResultShowableInPreview(parsed))
    }

    /// 纯作息导入是既有的合法例外: 课程为空但带着作息表区块, 走 PurePeriodImportDialog,
    /// 不该被这里的空内容拦截误伤。
    func testEmptyCoursesWithPeriodTableStaysShowable() {
        var parsed = ScheduleParser.ParseResult(tableName: "x", startDate: "2026-09-07", courses: [])
        parsed.periodTable = ScheduleParser.ParsedPeriodTable(sourceId: 0, name: "纯作息",
            nodesPerDay: 1, timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#)
        XCTAssertTrue(parseResultShowableInPreview(parsed), "纯作息导入不应被当成空内容拦截")
    }

    // ---- applyImportPreview(.replaceCurrent) 的仓库层兜底: 就算绕过预览弹窗直接调用,
    //      没有课程也必须拒绝写入并给出和 acceptPreview 一致的提示, 不是一句本地化不到
    //      的系统错误 ----

    func testApplyImportPreviewReplaceCurrentRejectsEmptyCourses() throws {
        let database = try AppDatabase.inMemory()
        let repository = ScheduleRepository(database)
        let target = try repository.insertTable(TimeTableEntity(name: "原课表", startDate: "2026-09-07",
            maxWeek: 16, nodesPerDay: 1, timeJson: #"[{"node":1,"start":"08:00","end":"08:45"}]"#,
            isDefault: true))
        _ = try repository.insertCourse(course(target, name: "旧课"))
        let beforeCourseNames = try repository.getCourses(target).map(\.courseName)

        let emptyParsed = ScheduleParser.ParseResult(tableName: "导入的课表", startDate: "2026-10-05", courses: [])
        let preview = try XCTUnwrap(ImportSheet.buildImportPreview(emptyParsed, targetTableId: target, repository: repository))

        var reportedError: String?
        let savedId = ImportSheet.applyImportPreview(preview: preview, mode: .replaceCurrent,
            confirmedStartDateRaw: "2026-10-05", confirmedTableName: "导入的课表", confirmedTimeJson: emptyParsed.timeJson,
            onImported: { XCTFail("没有课程, 不应该走到写入成功回调") },
            onError: { reportedError = $0 }, repository: repository)

        XCTAssertNil(savedId)
        XCTAssertEqual(reportedError, L10n.format("import_content_empty"),
            "必须提示内容为空, 和预览弹窗之前的拦截用同一句文案")
        XCTAssertEqual(try repository.getTable(target)?.name, "原课表", "原课表没有被改动")
        XCTAssertEqual(try repository.getCourses(target).map(\.courseName), beforeCourseNames, "原课程原样保留")
    }
}
