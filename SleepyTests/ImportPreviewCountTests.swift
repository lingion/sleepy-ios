import XCTest
@testable import Sleepy

/// 对齐安卓 #571 审查发现的回归: 预览阶段课程尚未入库, CourseEntity.id 全为 0,
/// `cleanCount` 按 id 判断冲突时把所有课程都当成同一条, "可追加"永远显示 0。
/// 这里用整行内容(CourseEntity 已是 Hashable)重算, 并让三个门数都走与
/// 我的页/管理页同一个 `groupCoursesForList` 入口。
final class ImportPreviewCountTests: XCTestCase {
    private func makeCourse(name: String, groupId: String, day: Int, startNode: Int = 1) -> CourseEntity {
        CourseEntity(groupId: groupId, tableId: 0, courseName: name, day: day,
                     startNode: startNode, step: 1, startWeek: 1, endWeek: 16, color: "#FF6750A4")
    }

    private func preview(courses: [CourseEntity], conflicts: [CourseConflict]) -> ImportPreview {
        let parsed = ScheduleParser.ParseResult(tableName: "外部课表", startDate: "2026-11-02",
                                                 courses: courses, timeJson: "", nodesPerDay: 12)
        return ImportPreview(targetTableId: 0, targetTableName: "", parseResult: parsed,
                              existingCourses: [], conflicts: conflicts)
    }

    /// 预览阶段所有课程 id 都是默认值 0, 旧实现 `Set(conflicts.map(\.incoming.id))` 只会
    /// 得到 {0}, 三门课全部"冲突", 可追加永远是 0。
    func testThreeCoursesOneConflictKeepsTwoAppendable() {
        let math = makeCourse(name: "数学", groupId: "g1", day: 1)
        let physics = makeCourse(name: "物理", groupId: "g2", day: 2)
        let chemistry = makeCourse(name: "化学", groupId: "g3", day: 3)
        let existing = makeCourse(name: "数学(已存在)", groupId: "g1-existing", day: 1)
        let p = preview(courses: [math, physics, chemistry],
                        conflicts: [CourseConflict(incoming: math, incomingIndex: 0, existing: existing)])

        XCTAssertEqual(p.incomingCount, 3)
        XCTAssertEqual(p.conflictCount, 1)
        XCTAssertEqual(p.cleanCount, 2, "math 的 id 和 physics/chemistry 一样都是 0, 不能把它们也当成冲突")
    }

    /// 同名课程两行(同一门课的两次上课安排), 只有一行冲突: 该课程名应该同时计入
    /// 冲突门数和可追加门数(与"仅追加无冲突时段"的实际写入行为一致)。
    func testSameNameTwoRowsOnlyOneConflictingCountsBothSides() {
        let mondayRow = makeCourse(name: "英语", groupId: "g-en", day: 1)
        let wednesdayRow = makeCourse(name: "英语", groupId: "g-en", day: 3)
        let existing = makeCourse(name: "英语(已存在)", groupId: "g-en-existing", day: 1)
        let p = preview(courses: [mondayRow, wednesdayRow],
                        conflicts: [CourseConflict(incoming: mondayRow, incomingIndex: 0, existing: existing)])

        XCTAssertEqual(p.incomingCount, 1, "两行同名只算一门课")
        XCTAssertEqual(p.conflictCount, 1, "周一那行冲突, 这门课要计入冲突门数")
        XCTAssertEqual(p.cleanCount, 1, "周三那行不冲突, 这门课也要计入可追加门数")
    }
}
