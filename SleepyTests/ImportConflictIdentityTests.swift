// ImportConflictIdentityTests.swift — CourseConflict.id 稳定且唯一性测试锁
// (本轮新增, GPL-3.0)。
//
// 背景: 导入预览阶段 incoming 课程尚未写库, CourseEntity.id 恒为 0。旧实现
// `"\(incoming.id)-\(existing.id)"` 在同一门已存在课程同时与多条不同导入行冲突时
// (例如同教室同时段被两门不同课占用)会产出完全相同的字符串, SwiftUI `ForEach`
// 按 `id` 去重后其中一条冲突行会"凭空消失"。本测试锁定改为内容摘要后的行为。

import XCTest
@testable import Sleepy

final class ImportConflictIdentityTests: XCTestCase {

    private func course(name: String, day: Int = 1, node: Int = 1, id: Int64 = 0) -> CourseEntity {
        var c = CourseEntity(groupId: "g-\(name)", tableId: 1, courseName: name,
            day: day, startNode: node, step: 1, startWeek: 1, endWeek: 16, color: "#FF123456")
        c.id = id
        return c
    }

    /// 同一门已存在课程(existing.id 相同)被两条不同的导入行(incoming.id 都还是 0)撞上 ——
    /// 旧实现的 id 字符串完全相同, 新实现必须按 incoming 的实际内容区分开。
    func testDifferentIncomingCoursesAgainstSameExistingGetDistinctIds() {
        let existing = course(name: "已存在的课", id: 42)
        let incomingA = course(name: "导入课A", day: 2)
        let incomingB = course(name: "导入课B", day: 3)
        XCTAssertEqual(incomingA.id, 0)
        XCTAssertEqual(incomingB.id, 0)

        let conflictA = CourseConflict(incoming: incomingA, existing: existing)
        let conflictB = CourseConflict(incoming: incomingB, existing: existing)

        XCTAssertNotEqual(conflictA.id, conflictB.id,
            "existing 相同、incoming.id 都是 0 时, 两条冲突行的标识不能撞在一起")
    }

    /// 同一个 CourseConflict 值反复取 id 必须拿到完全相同的字符串(ForEach 需要的"稳定")。
    func testSameConflictProducesStableId() {
        let existing = course(name: "已存在的课", id: 7)
        let incoming = course(name: "导入课", day: 4)
        let conflict = CourseConflict(incoming: incoming, existing: existing)

        XCTAssertEqual(conflict.id, conflict.id)
        let rebuilt = CourseConflict(incoming: incoming, existing: existing)
        XCTAssertEqual(conflict.id, rebuilt.id, "内容完全相同的冲突, 多次构造的 id 也应一致")
    }

    /// 一整份预览里的冲突列表(真实 buildImportPreview 场景: 多条 incoming 命中多条 existing)
    /// 作为 ForEach 的数据源时, 所有 id 必须互不相同。
    func testConflictListFromDistinctPairsHasUniqueIds() {
        let existingX = course(name: "已存在X", id: 1)
        let existingY = course(name: "已存在Y", id: 2)
        let conflicts = [
            CourseConflict(incoming: course(name: "导入1", day: 1), existing: existingX),
            CourseConflict(incoming: course(name: "导入2", day: 2), existing: existingX),
            CourseConflict(incoming: course(name: "导入3", day: 3), existing: existingY),
            CourseConflict(incoming: course(name: "导入4", day: 4), existing: existingY),
        ]
        let ids = Set(conflicts.map(\.id))
        XCTAssertEqual(ids.count, conflicts.count, "每条冲突在 ForEach 里都应保留, 不能因为 id 重复被吞掉")
    }

    /// existing 不同但 incoming 内容相同时, existing.id 仍要把两条冲突区分开。
    func testSameIncomingAgainstDifferentExistingStaysDistinct() {
        let incoming = course(name: "导入课", day: 5)
        let conflictX = CourseConflict(incoming: incoming, existing: course(name: "已存在X", id: 10))
        let conflictY = CourseConflict(incoming: incoming, existing: course(name: "已存在Y", id: 11))
        XCTAssertNotEqual(conflictX.id, conflictY.id)
    }
}
