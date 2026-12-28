import XCTest
@testable import Sleepy

// 改组色草稿语义 (与安卓 #487 同构): 确认后只进编辑页草稿, 保存课程时才随同一事务落库;
// 不保存直接退出即丢弃。新建模式与编辑模式都覆盖。
final class GroupColorDraftCommitTests: XCTestCase {
    private let json = #"[{"node":1,"start":"08:00","end":"08:45"},{"node":2,"start":"09:00","end":"09:45"}]"#
    private var previousDepth = 5

    override func setUp() {
        super.setUp()
        let history = Sleepy.UndoManager.shared
        previousDepth = history.maxDepth
        history.clear()
        history.restoring = false
        history.applyMaxDepth(5)
    }

    override func tearDown() {
        let history = Sleepy.UndoManager.shared
        history.clear()
        history.restoring = false
        history.applyMaxDepth(previousDepth)
        super.tearDown()
    }

    private func makeRepository() throws -> (ScheduleRepository, Int64, String, [CourseEntity]) {
        let repo = ScheduleRepository(try AppDatabase.inMemory())
        let tableId = try repo.insertTable(TimeTableEntity(name: "Table", startDate: "2026-09-07", isDefault: true))
        let group = "math"
        try repo.insertCourse(CourseEntity(groupId: group, tableId: tableId, courseName: "数学",
            day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: ""))
        try repo.insertCourse(CourseEntity(groupId: group, tableId: tableId, courseName: "数学",
            day: 3, startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: ""))
        // AUTO 行不跟组色
        try repo.insertCourse(CourseEntity(groupId: group, tableId: tableId, courseName: "数学",
            day: 5, startNode: 1, step: 2, startWeek: 1, endWeek: 16,
            color: "", colorMode: CourseColorMode.AUTO))
        // 查询返回序随环境不同(CI 实证 id 1,4,2,3), 基线固定按 id 排序 — 锁逐字段还原, 不锁返回序
        let courses = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        return (repo, tableId, group, courses)
    }

    func testPendingGroupColorCommitsOnlyWithCourseSaveAndUndoRestoresBoth() throws {
        let (repo, tableId, group, stored) = try makeRepository()
        let drafts = stored.map { row -> CourseEntity in
            var copy = row
            copy.note = "改了备注"
            return copy
        }
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts,
                                  pendingGroupColorHex: "#FF00AA33")
        let saved = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        XCTAssertEqual(saved.filter { $0.colorMode == CourseColorMode.GROUP }.map(\.color),
                       Array(repeating: "#FF00AA33", count: 2))
        XCTAssertTrue(saved.filter { $0.colorMode == CourseColorMode.AUTO }.allSatisfy { $0.color.isEmpty })
        XCTAssertEqual(saved.filter { $0.id == stored[0].id }.first?.note, "改了备注")

        // 一次撤销同时回退组色与课程改动
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, stored)
    }

    func testNoDraftLeavesGroupColorUntouchedWhenCourseSaves() throws {
        let (repo, tableId, group, stored) = try makeRepository()
        let drafts = stored.map { row -> CourseEntity in
            var copy = row
            copy.note = "只改备注"
            return copy
        }
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts)
        let saved = try repo.getCourses(tableId)
        XCTAssertTrue(saved.filter { $0.colorMode == CourseColorMode.GROUP }.allSatisfy { $0.color.isEmpty })
        XCTAssertEqual(saved.filter { $0.id == stored[0].id }.first?.note, "只改备注")
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, stored)
    }

    func testNewCourseDraftAppliesGroupColorToFollowRowsOnly() throws {
        let hex = "#FF112233"
        let block = MeetingBlockDraft(id: 1, days: [1, 2], startNode: 1, step: 2,
                                      startTime: "08:00", endTime: "08:45",
                                      startWeek: 1, endWeek: 16, weekType: 0)
        let follow = AddCourseScreen.buildCourseEntity(tableId: 1, groupId: "g", courseName: "新建",
            day: 1, block: block)
        XCTAssertEqual(follow.colorMode, CourseColorMode.GROUP)
        var custom = follow
        custom.colorMode = CourseColorMode.CUSTOM
        custom.color = "#FF445566"
        let applied = AddCourseScreen.applyGroupColorDraft([follow, custom], groupColorHex: hex)
        XCTAssertEqual(applied[0].color, hex)
        XCTAssertEqual(applied[1].color, "#FF445566")
        XCTAssertEqual(AddCourseScreen.applyGroupColorDraft([follow], groupColorHex: nil).first?.color,
                       follow.color)
    }

    // ==== 安卓 #521 金标向量 (SavedGroupColorFollowTest / ApplyGroupColorDraftTest / GroupColorSavePipelineTest) ====

    private static let groupColor = "#FF3399DD"
    private static let ownColor = "#FFAA0000"
    private static let unset = "#FF6750A4"

    private func followRow(_ id: Int64, mode: Int, color: String) -> CourseEntity {
        var row = CourseEntity(groupId: "math", tableId: 1, courseName: "Math", day: 1,
                               startNode: 1, step: 2, startWeek: 1, endWeek: 16,
                               color: color, colorMode: mode)
        row.id = id
        return row
    }

    /// SavedGroupColorFollowTest.rowsThatFollowTheGroupWithoutAColorTakeTheSavedGroupColor
    func testSavedGroupColorFillsUncoloredFollowRowsOnly() {
        let rows = [followRow(1, mode: CourseColorMode.GROUP, color: ""),
                    followRow(2, mode: CourseColorMode.GROUP, color: Self.unset),
                    followRow(3, mode: CourseColorMode.GROUP, color: Self.unset.lowercased())]
        let filled = AddCourseScreen.applySavedGroupColorToUncoloredRows(rows, groupColorHex: Self.groupColor)
        XCTAssertEqual(filled.map(\.color), Array(repeating: Self.groupColor, count: 3))
        // 只改颜色值, 颜色模式和其它字段原样
        XCTAssertEqual(rows.map { row -> CourseEntity in var c = row; c.color = ""; return c },
                       filled.map { row -> CourseEntity in var c = row; c.color = ""; return c })
    }

    /// SavedGroupColorFollowTest.rowsThatAlreadyCarryAColorAreReturnedAsTheyAre
    func testSavedGroupColorLeavesColoredRowsUntouched() {
        let rows = [followRow(1, mode: CourseColorMode.GROUP, color: "#FF112233"),
                    followRow(2, mode: CourseColorMode.GROUP, color: Self.groupColor),
                    followRow(3, mode: CourseColorMode.AUTO, color: ""),
                    followRow(4, mode: CourseColorMode.CUSTOM, color: Self.ownColor)]
        XCTAssertEqual(AddCourseScreen.applySavedGroupColorToUncoloredRows(rows, groupColorHex: Self.groupColor),
                       rows)
    }

    /// SavedGroupColorFollowTest.withoutASavedGroupColorTheRowsAreReturnedUntouched
    func testSavedGroupColorNilReturnsRowsUntouched() {
        let rows = [followRow(1, mode: CourseColorMode.GROUP, color: Self.unset)]
        XCTAssertEqual(AddCourseScreen.applySavedGroupColorToUncoloredRows(rows, groupColorHex: nil), rows)
    }

    /// ApplyGroupColorDraftTest: GROUP×2 + AUTO + CUSTOM, 漂移组两行都落新色, nil 原样
    func testApplyGroupColorDraftGoldenVectors() {
        let drafts = [followRow(1, mode: CourseColorMode.GROUP, color: Self.groupColor),
                      followRow(2, mode: CourseColorMode.GROUP, color: Self.groupColor),
                      followRow(3, mode: CourseColorMode.AUTO, color: ""),
                      followRow(4, mode: CourseColorMode.CUSTOM, color: Self.ownColor)]
        let applied = AddCourseScreen.applyGroupColorDraft(drafts, groupColorHex: "#FF00FF00")
        XCTAssertEqual(applied[0].color, "#FF00FF00")
        XCTAssertEqual(applied[1].color, "#FF00FF00")
        XCTAssertEqual(applied[2].color, "")
        XCTAssertEqual(applied[2].colorMode, CourseColorMode.AUTO)
        XCTAssertEqual(applied[3].color, Self.ownColor)
        XCTAssertEqual(applied[3].colorMode, CourseColorMode.CUSTOM)
        var drifted = drafts
        drifted[1].color = "#FF112233"
        let healed = AddCourseScreen.applyGroupColorDraft(drifted, groupColorHex: "#FF00FF00")
        XCTAssertEqual(healed[0].color, "#FF00FF00")
        XCTAssertEqual(healed[1].color, "#FF00FF00")
        XCTAssertEqual(AddCourseScreen.applyGroupColorDraft(drafts, groupColorHex: nil), drafts)
    }

    /// 同组四行 originals (GroupColorSavePipelineTest 常量): 两行 GROUP 组色 + CUSTOM + AUTO
    private func makePipelineRepository() throws -> (ScheduleRepository, Int64, String, [CourseEntity]) {
        let repo = ScheduleRepository(try AppDatabase.inMemory())
        let tableId = try repo.insertTable(TimeTableEntity(name: "Table", startDate: "2026-09-07", isDefault: true))
        let group = "math"
        func row(_ day: Int, _ node: Int, _ color: String, _ mode: Int) -> CourseEntity {
            CourseEntity(groupId: group, tableId: tableId, courseName: "Math", day: day,
                         startNode: node, step: 2, startWeek: 1, endWeek: 16, color: color, colorMode: mode)
        }
        _ = try repo.insertCourse(row(1, 1, Self.groupColor, CourseColorMode.GROUP))
        _ = try repo.insertCourse(row(3, 3, Self.groupColor, CourseColorMode.GROUP))
        _ = try repo.insertCourse(row(5, 5, Self.ownColor, CourseColorMode.CUSTOM))
        _ = try repo.insertCourse(row(2, 7, "", CourseColorMode.AUTO))
        let originals = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        Sleepy.UndoManager.shared.clear() // 预置数据不算用户操作
        return (repo, tableId, group, originals)
    }

    /// 编辑页新增时段卡 → buildCourseEntity 产物 (GROUP, 空色落哨兵)
    private func addedSlotDraft(tableId: Int64, groupId: String) -> CourseEntity {
        let block = MeetingBlockDraft(id: 2, days: [2], startNode: 3, step: 2,
                                      startTime: "10:00", endTime: "11:40",
                                      startWeek: 1, endWeek: 16, weekType: 0)
        return AddCourseScreen.buildCourseEntity(tableId: tableId, groupId: groupId,
                                                 courseName: "Math", day: 2, block: block)
    }

    /// 契约1: 改组色确认+保存 → GROUP 行落新色, CUSTOM/AUTO 原样, 一次撤销整体回退后无可再撤
    func testPipelineContract1ChangeColorCommitsAndSingleUndoRestoresAll() throws {
        let (repo, tableId, group, originals) = try makePipelineRepository()
        let picked = "#FF00FF00"
        var drafts = AddCourseScreen.applyGroupColorPipeline(originals, isEditing: true,
                                                             draftGroupColorHex: picked,
                                                             savedGroupColorHex: Self.groupColor)
        drafts = drafts.map { row -> CourseEntity in var c = row; c.note = "同笔编辑"; return c }
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts,
                                  pendingGroupColorHex: picked)
        let saved = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        XCTAssertEqual(saved[0].color, picked)
        XCTAssertEqual(saved[1].color, picked)
        XCTAssertEqual(saved[2].color, Self.ownColor)
        XCTAssertEqual(saved[2].colorMode, CourseColorMode.CUSTOM)
        XCTAssertEqual(saved[3].color, "")
        XCTAssertEqual(saved[3].colorMode, CourseColorMode.AUTO)
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, originals)
        XCTAssertFalse(repo.canUndo)
    }

    /// 契约2/3 库侧: 不保存退出/确认弹窗取消都不触发落库 — 库逐行原样且无撤回快照。
    /// 修零操作恒真(deferred minor 收口): 先造真实草稿差异(改色+改备注)并断言差异存在,
    /// 再走「退出/取消 = 仓库零调用」路径断言库不动; 末尾正对照把同一份草稿真保存一次,
    /// 证明库断言与 canUndo 断言对真实写入敏感(写入即红), 不是恒真摆设。
    func testPipelineContract2And3LeavingOrCancellingWritesNothing() throws {
        let (repo, tableId, group, originals) = try makePipelineRepository()
        let picked = "#FF00FF00"
        var drafts = AddCourseScreen.applyGroupColorPipeline(originals, isEditing: true,
                                                             draftGroupColorHex: picked,
                                                             savedGroupColorHex: Self.groupColor)
        drafts = drafts.map { row -> CourseEntity in var c = row; c.note = "暂存未提交"; return c }
        // 差异真实存在: 草稿相对库行已改色+改备注, 不是零操作输入
        XCTAssertNotEqual(drafts, originals, "前置: 草稿必须与库行存在真实差异")
        XCTAssertEqual(drafts.filter { $0.colorMode == CourseColorMode.GROUP }.map(\.color),
                       Array(repeating: picked, count: 2), "前置: 改色已进草稿")

        // 契约2 不保存退出 / 契约3 确认弹窗取消: 只动页面 @State(见 AlignmentV110SmallTests
        // 源码契约), 草稿丢弃, 仓库零调用 — 库逐行原样且无撤回快照
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, originals)
        XCTAssertFalse(repo.canUndo, "不保存就退出, 不得留下撤回快照")

        // 正对照: 同一份草稿真保存 → 上面的断言必须能变红(写入可被检测), 再撤销还原
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts,
                                  pendingGroupColorHex: picked)
        let saved = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        XCTAssertNotEqual(saved, originals, "正对照: 真保存必须改变库行 — 否则本测试断言对写入失明")
        XCTAssertEqual(saved.filter { $0.colorMode == CourseColorMode.GROUP }.map(\.color),
                       Array(repeating: picked, count: 2))
        XCTAssertTrue(repo.canUndo, "正对照: 真保存必须留下撤回快照")
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, originals)
    }

    /// 契约4: 没碰组色直接保存 → 行与保存前逐字节一致
    func testPipelineContract4UntouchedSaveLeavesRowsByteIdentical() throws {
        let (repo, tableId, group, originals) = try makePipelineRepository()
        let drafts = AddCourseScreen.applyGroupColorPipeline(originals, isEditing: true,
                                                             draftGroupColorHex: nil,
                                                             savedGroupColorHex: Self.groupColor)
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts)
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, originals)
    }

    /// 契约6: 编辑中新增时段保存 → 新行 GROUP + 已落库组色, 渲染与既有节次同色, 原四行不动
    func testPipelineContract6AddedSlotFollowsSavedGroupColor() throws {
        let (repo, tableId, group, originals) = try makePipelineRepository()
        var drafts = originals
        drafts.append(addedSlotDraft(tableId: tableId, groupId: group))
        drafts = AddCourseScreen.applyGroupColorPipeline(drafts, isEditing: true,
                                                         draftGroupColorHex: nil,
                                                         savedGroupColorHex: Self.groupColor)
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts)
        let rows = try repo.getCourses(tableId)
        let added = try XCTUnwrap(rows.first { $0.day == 2 && $0.startNode == 3 })
        XCTAssertEqual(added.colorMode, CourseColorMode.GROUP)
        XCTAssertEqual(added.color, Self.groupColor)
        let first = try XCTUnwrap(rows.first { $0.id == originals[0].id })
        XCTAssertEqual(CourseColorUtil.pickCourseColorIntWithGroupRows(first, groupRows: rows,
                                                                       isDark: false, neutralColorInt: 0),
                       CourseColorUtil.pickCourseColorIntWithGroupRows(added, groupRows: rows,
                                                                       isDark: false, neutralColorInt: 0))
        XCTAssertEqual(rows.filter { $0.id <= originals[3].id }.sorted { $0.id < $1.id }, originals)
    }

    /// 契约6b: 库里遗留「跟随组色却没有颜色值」的行(旧版本新增时段), 保存时补上组色
    func testPipelineContract6SavingFillsLegacyUncoloredRow() throws {
        let (repo, tableId, group, originals) = try makePipelineRepository()
        _ = try repo.insertCourse(CourseEntity(groupId: group, tableId: tableId, courseName: "Math",
            day: 4, startNode: 1, step: 2, startWeek: 1, endWeek: 16,
            color: Self.unset, colorMode: CourseColorMode.GROUP))
        Sleepy.UndoManager.shared.clear()
        let stored = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        let drafts = AddCourseScreen.applyGroupColorPipeline(stored, isEditing: true,
                                                             draftGroupColorHex: nil,
                                                             savedGroupColorHex: Self.groupColor)
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts)
        let rows = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        XCTAssertEqual(rows[4].color, Self.groupColor)
        XCTAssertEqual(Array(rows.prefix(4)), originals)
    }

    /// 契约6c: 本课节次都不跟随组色时, 组色源=首行自己的颜色; 新增时段落该显示色
    func testPipelineContract6NoGroupRowsUsesShownGroupColor() throws {
        let repo = ScheduleRepository(try AppDatabase.inMemory())
        let tableId = try repo.insertTable(TimeTableEntity(name: "Table", startDate: "2026-09-07", isDefault: true))
        let group = "math"
        _ = try repo.insertCourse(CourseEntity(groupId: group, tableId: tableId, courseName: "Math",
            day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16,
            color: Self.ownColor, colorMode: CourseColorMode.CUSTOM))
        _ = try repo.insertCourse(CourseEntity(groupId: group, tableId: tableId, courseName: "Math",
            day: 3, startNode: 3, step: 2, startWeek: 1, endWeek: 16,
            color: "", colorMode: CourseColorMode.AUTO))
        let existing = try repo.getCourses(tableId).sorted { $0.id < $1.id }
        Sleepy.UndoManager.shared.clear()
        let shown = CourseColorUtil.groupSourceColorHex(existing)
        XCTAssertEqual(shown, Self.ownColor)
        var drafts = existing
        drafts.append(addedSlotDraft(tableId: tableId, groupId: group))
        drafts = AddCourseScreen.applyGroupColorPipeline(drafts, isEditing: true,
                                                         draftGroupColorHex: nil,
                                                         savedGroupColorHex: shown)
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts)
        let rows = try repo.getCourses(tableId)
        let added = try XCTUnwrap(rows.first { $0.day == 2 && $0.startNode == 3 })
        XCTAssertEqual(added.colorMode, CourseColorMode.GROUP)
        XCTAssertEqual(added.color, Self.ownColor)
        XCTAssertEqual(rows.filter { $0.id <= existing[1].id }.sorted { $0.id < $1.id }, existing)
    }

    /// #521 守卫: 重置草稿 "" 确认+保存 → 同组 GROUP 行(含新增时段)全 "", AUTO/CUSTOM 不动,
    /// 新增无色行不得被旧落库组色回填; 一次撤销整体回退。
    func testResetDraftClearsGroupRowsAndBlocksOldColorBackfill() throws {
        let (repo, tableId, group, originals) = try makePipelineRepository()
        var drafts = originals
        drafts.append(addedSlotDraft(tableId: tableId, groupId: group))
        drafts = AddCourseScreen.applyGroupColorPipeline(drafts, isEditing: true,
                                                         draftGroupColorHex: "",
                                                         savedGroupColorHex: Self.groupColor)
        XCTAssertTrue(drafts.allSatisfy { $0.colorMode != CourseColorMode.GROUP || $0.color.isEmpty },
                      "重置草稿存在时不得用旧落库组色回填新增无色行")
        try repo.saveCourseDrafts(tableId: tableId, editingGroupId: group, drafts: drafts,
                                  pendingGroupColorHex: "")
        let rows = try repo.getCourses(tableId)
        XCTAssertTrue(rows.filter { $0.colorMode == CourseColorMode.GROUP }.allSatisfy { $0.color.isEmpty })
        XCTAssertEqual(rows.first { $0.colorMode == CourseColorMode.CUSTOM }?.color, Self.ownColor)
        XCTAssertEqual(rows.first { $0.colorMode == CourseColorMode.AUTO }?.color, "")
        XCTAssertTrue(try repo.restoreLastSnapshot())
        XCTAssertEqual(try repo.getCourses(tableId).sorted { $0.id < $1.id }, originals)
    }

    /// #521 守卫: 显式改色草稿存在时同样跳过旧色回填 — 新增无色行落新色而非旧落库色
    func testExplicitColorDraftBlocksOldColorBackfill() {
        var drafts = [followRow(1, mode: CourseColorMode.GROUP, color: Self.groupColor)]
        var fresh = followRow(2, mode: CourseColorMode.GROUP, color: Self.unset)
        fresh.day = 2
        drafts.append(fresh)
        let picked = "#FF00FF00"
        let applied = AddCourseScreen.applyGroupColorPipeline(drafts, isEditing: true,
                                                              draftGroupColorHex: picked,
                                                              savedGroupColorHex: Self.groupColor)
        XCTAssertEqual(applied.map(\.color), [picked, picked])
        // 未改组色但落库组色非自定义(空/哨兵) → 不回填
        let noCustom = AddCourseScreen.applyGroupColorPipeline([fresh], isEditing: true,
                                                               draftGroupColorHex: nil,
                                                               savedGroupColorHex: Self.unset)
        XCTAssertEqual(noCustom, [fresh])
        let emptySaved = AddCourseScreen.applyGroupColorPipeline([fresh], isEditing: true,
                                                                 draftGroupColorHex: nil,
                                                                 savedGroupColorHex: "")
        XCTAssertEqual(emptySaved, [fresh])
    }

    // MARK: - 组色展示文案 (← 本轮核对: 改组色确认弹窗补色块预览后, 弹窗与
    // GroupColorSection 两处改为共用同一个文案判断, 这里锁住两处共用的那份逻辑)

    func testGroupColorDisplayLabelShowsHexForCustomColor() {
        XCTAssertEqual(AddCourseScreen.groupColorDisplayLabel("#FF00FF00"), "#FF00FF00")
    }

    func testGroupColorDisplayLabelShowsAutoTextWhenNotCustom() {
        let autoText = L10n.format("color_group_auto")
        XCTAssertEqual(AddCourseScreen.groupColorDisplayLabel(""), autoText)
        XCTAssertEqual(AddCourseScreen.groupColorDisplayLabel(Self.unset), autoText)
    }
}
