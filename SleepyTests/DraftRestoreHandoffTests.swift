import XCTest
@testable import Sleepy

/// 草稿列表 sheet 与教务导入 sheet 挂在同一页面, 点「恢复」时不能在同一帧内连续
/// 挂载两个 sheet(SwiftUI 可能吞掉后一个), 改为记下待恢复编号、等列表关闭动画走完
/// (onDismiss)再取出 — 见 ImportSheet.swift 的 DraftRestoreHandoff。
final class DraftRestoreHandoffTests: XCTestCase {
    func testTakeReturnsTheValueAndClearsIt() {
        var pending: String? = "draft-1"
        XCTAssertEqual(DraftRestoreHandoff.take(&pending), "draft-1")
        XCTAssertNil(pending)
    }

    func testTakeReturnsNilWhenNothingIsPending() {
        var pending: String? = nil
        XCTAssertNil(DraftRestoreHandoff.take(&pending))
        XCTAssertNil(pending)
    }

    func testTakeIsIdempotentAfterFirstCall() {
        var pending: String? = "draft-2"
        _ = DraftRestoreHandoff.take(&pending)
        XCTAssertNil(DraftRestoreHandoff.take(&pending))
    }
}
