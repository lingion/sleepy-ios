// ExternalImportTargetTests.swift — ← Android ExternalImportTargetTest.kt
// (externalAppendTarget 纯函数部分, GPL-3.0)。
//
// 安卓版的测试是 Robolectric + Compose UI 测试, 大半在断言弹窗/按钮渲染,
// iOS 这边把其中真正的"判断逻辑"抽成纯函数 externalAppendTarget(tables:shownTableId:
// savedTableId:), 在这里逐条单测; UI 装配(ExternalImportTargetDialog 弹出时机、
// 新建/追加/取消三个按钮分别触发什么)靠通读 ImportSheet.swift 里的接线并在报告里
// 对照说明, 本仓库同类导入功能一贯也是这样处理(纯逻辑单测 + UI 走读)。

import XCTest
@testable import Sleepy

final class ExternalImportTargetTests: XCTestCase {

    private func table(_ id: Int64, name: String = "课表", isDefault: Bool = false) -> TimeTableEntity {
        var t = TimeTableEntity(name: name, startDate: "2026-09-07", isDefault: isDefault)
        t.id = id
        return t
    }

    /// ← Android targetIsTheSelectedTableThenTheDefaultOne 的"没有任何课表"一支:
    /// 调用方据此直接走新建, 不弹选择。
    func testNoTablesReturnsNil() {
        XCTAssertNil(externalAppendTarget(tables: [], shownTableId: nil, savedTableId: nil))
    }

    /// ← Android 同测试: "没有选过课表时用默认课表"。
    func testNoSelectionFallsBackToDefaultTable() {
        let tables = [table(1, name: "默认课表", isDefault: true), table(2, name: "另一张")]
        let target = externalAppendTarget(tables: tables, shownTableId: nil, savedTableId: nil)
        XCTAssertEqual(target?.id, 1)
    }

    /// ← Android 同测试: 保存过的选择(2L)存在时用它, 不用默认课表。
    func testSavedSelectionWinsOverDefaultTable() {
        let tables = [table(1, name: "默认课表", isDefault: true), table(2, name: "另一张")]
        let target = externalAppendTarget(tables: tables, shownTableId: nil, savedTableId: 2)
        XCTAssertEqual(target?.id, 2)
    }

    /// ← Android 同测试: "选过的课表已删除时回到默认课表"(99 不存在)。
    func testDeletedSavedSelectionFallsBackToDefaultTable() {
        let tables = [table(1, name: "默认课表", isDefault: true), table(2, name: "另一张")]
        let target = externalAppendTarget(tables: tables, shownTableId: nil, savedTableId: 99)
        XCTAssertEqual(target?.id, 1, "保存的选择已删除时必须回到默认课表, 不能返回 nil 或崩溃")
    }

    /// ← Android appendTargetFollowsTheHomePageAfterAnImportSwitchedIt: 首页当前正在看
    /// 的课表(shownTableId, 实时)优先于保存下来的旧选择(savedTableId, 可能已经过期)。
    func testShownTableIdTakesPriorityOverStaleSavedSelection() {
        let tables = [table(1, name: "默认课表", isDefault: true), table(2, name: "另一张")]
        let target = externalAppendTarget(tables: tables, shownTableId: 1, savedTableId: 2)
        XCTAssertEqual(target?.id, 1, "首页实时选中的课表要盖过保存下来的旧选择")
    }

    /// shownTableId 指向的课表也可能已被删除 —— 这种情况退回 savedTableId, 不是直接
    /// 跳到默认课表(安卓同款优先级链, 逐级退回而不是一步到底)。
    func testDeletedShownTableFallsBackToSavedSelectionBeforeDefault() {
        let tables = [table(1, name: "默认课表", isDefault: true), table(2, name: "另一张")]
        let target = externalAppendTarget(tables: tables, shownTableId: 99, savedTableId: 2)
        XCTAssertEqual(target?.id, 2, "shownTableId 已删除时先退 savedTableId, 不是直接跳到默认课表")
    }

    /// shownTableId、savedTableId 都没给(两者皆 nil)也都不存在时, 最终兜底到默认课表。
    func testBothIdsDeletedFallsBackToDefaultTable() {
        let tables = [table(1, name: "默认课表", isDefault: true), table(2, name: "另一张")]
        let target = externalAppendTarget(tables: tables, shownTableId: 98, savedTableId: 99)
        XCTAssertEqual(target?.id, 1)
    }

    /// 没有任何课表被标记为默认(数据异常兜底), 三条线索都找不到时仍然安全返回 nil,
    /// 不崩溃 —— 调用方据此照旧走新建。
    func testNoDefaultTableAmongExistingTablesReturnsNilWhenIdsDontMatch() {
        let tables = [table(1, name: "甲"), table(2, name: "乙")]
        XCTAssertNil(externalAppendTarget(tables: tables, shownTableId: 99, savedTableId: 98))
    }
}
