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
        let courses = try repo.getCourses(tableId)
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
        XCTAssertEqual(try repo.getCourses(tableId), stored)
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
        XCTAssertEqual(try repo.getCourses(tableId), stored)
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
}
