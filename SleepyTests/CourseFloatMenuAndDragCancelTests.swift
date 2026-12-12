import SwiftUI
import UIKit
import XCTest
@testable import Sleepy

/// ← FloatMenuEdgeColumnTest(#529+#533) + FloatDragRegressionTest(#530) 的 iOS 行为锁:
/// 末列长按菜单竖排双胶囊、非末列保持横排、拖拽手势取消浮卡回原位可继续拖、
/// 竖排菜单空档按槽命中放行空白点击。驱动真实 CourseDropTargetView 手势入口,
/// 用桩识别器注入触点,不依赖 XCUITest。
@MainActor
final class CourseFloatMenuAndDragCancelTests: XCTestCase {
    private var window: UIWindow!
    private var dropView: CourseDropTargetView!
    private var drag: CourseDragContext!
    private var table: TimeTableEntity!

    // 网格几何: 视口 500 宽,网格水平居中(positioned 不变量),7 列。
    private let gridFrame = CGRect(x: 76, y: 100, width: 348, height: 104)
    private let timeWidth: CGFloat = 36
    private let columnWidth: CGFloat = 40
    private let gap: CGFloat = 4

    override func setUp() {
        super.setUp()
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 500, height: 800))
        let root = UIViewController()
        window.rootViewController = root
        window.isHidden = false
        root.view.layoutIfNeeded()

        table = TimeTableEntity(name: "浮层", startDate: "2026-09-07", maxWeek: 3, id: 1)
        drag = CourseDragContext()
        drag.grids[1] = CourseDropGrid(frame: gridFrame, days: Array(1...7),
            timeWidth: timeWidth, columnWidth: columnWidth, gap: gap,
            rows: [.init(node: 1, top: 0, bottom: 48), .init(node: 2, top: 52, bottom: 100)])

        dropView = CourseDropTargetView(frame: root.view.bounds)
        dropView.drag = drag
        dropView.week = 1
        dropView.maxWeek = 3
        dropView.sortedDays = Array(1...7)
        dropView.table = table
        dropView.transfers = []
        dropView.enabled = true
        root.view.addSubview(dropView)
    }

    override func tearDown() {
        dropView.detach()
        drag.end()
        window.isHidden = true
        window.rootViewController = nil
        window = nil
        dropView = nil
        drag = nil
        table = nil
        super.tearDown()
    }

    // MARK: - 几何与驱动

    private func course(day: Int) -> CourseEntity {
        CourseEntity(groupId: "float", tableId: 1, courseName: "高数", day: day,
            startNode: 1, step: 2, startWeek: 1, endWeek: 3, color: "#FF6750A4", id: 42)
    }

    private func liftedFrame(day: Int) -> CGRect {
        CGRect(x: gridFrame.minX + timeWidth + gap + CGFloat(day - 1) * (columnWidth + gap),
               y: gridFrame.minY, width: columnWidth, height: 100)
    }

    private func registerCard(day: Int) {
        let card = course(day: day)
        drag.cards[UUID()] = .init(course: card, week: 1, frame: liftedFrame(day: day), isGrey: false)
        dropView.allCourses = [card]
    }

    private final class StubLongPress: UILongPressGestureRecognizer {
        var point: CGPoint = .zero
        override func location(in view: UIView?) -> CGPoint { point }
    }

    private final class StubPan: UIPanGestureRecognizer {
        var point: CGPoint = .zero
        var shift: CGPoint = .zero
        override func location(in view: UIView?) -> CGPoint { point }
        override func translation(in view: UIView?) -> CGPoint { shift }
    }

    private func setState(_ recognizer: UIGestureRecognizer, _ state: UIGestureRecognizer.State) {
        recognizer.setValue(state.rawValue, forKey: "state")
    }

    private func lift(day: Int) {
        registerCard(day: day)
        let frame = liftedFrame(day: day)
        let press = StubLongPress()
        press.point = CGPoint(x: frame.midX, y: frame.midY)
        setState(press, .began)
        dropView.perform(NSSelectorFromString("handleLongPress:"), with: press)
        XCTAssertNotNil(drag.source, "长按必须浮起课程")
    }

    private func floatingCard() -> UIView? {
        window.subviews.first { $0.accessibilityIdentifier == "course_float_card" }
    }

    private func actionBar() -> UIStackView? {
        window.subviews.compactMap { $0 as? UIStackView }.first
    }

    private func button(_ identifier: String) -> UIView? {
        actionBar()?.arrangedSubviews.first { $0 is UIButton && $0.accessibilityIdentifier == identifier }
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    // MARK: - 末列竖排(#533)

    func testLastColumnStacksEditAboveCardAndDeleteBelowCardBothCentered() throws {
        lift(day: 7)
        let bar = try XCTUnwrap(actionBar())
        XCTAssertEqual(bar.axis, .vertical, "末列必须竖排双胶囊")
        let card = try XCTUnwrap(floatingCard())
        let edit = try XCTUnwrap(button("course_float_edit"))
        let delete = try XCTUnwrap(button("course_float_delete"))
        XCTAssertEqual(edit.frame.midX, card.frame.midX, accuracy: 1, "「调整本次」必须水平居中于卡片")
        XCTAssertEqual(delete.frame.midX, card.frame.midX, accuracy: 1, "「删除本次」必须水平居中于卡片")
        XCTAssertLessThanOrEqual(edit.frame.maxY, card.frame.minY + 1, "「调整本次」必须在卡片上方")
        XCTAssertGreaterThanOrEqual(delete.frame.minY, card.frame.maxY - 1, "「删除本次」必须在卡片下方")
        XCTAssertLessThanOrEqual(edit.frame.maxX, window.bounds.width, "按钮不得伸出屏幕右缘")
        XCTAssertLessThanOrEqual(delete.frame.maxX, window.bounds.width, "按钮不得伸出屏幕右缘")
        XCTAssertNotEqual(edit.backgroundColor, .clear, "竖排每枚胶囊自带底色描边")
    }

    func testMiddleColumnKeepsTheFullHorizontalRowAboveTheCard() throws {
        lift(day: 3)
        let bar = try XCTUnwrap(actionBar())
        XCTAssertEqual(bar.axis, .horizontal, "非末列必须保持横向一排")
        let card = try XCTUnwrap(floatingCard())
        let edit = try XCTUnwrap(button("course_float_edit"))
        let delete = try XCTUnwrap(button("course_float_delete"))
        XCTAssertLessThan(edit.frame.minY, delete.frame.maxY, "两按钮纵向重叠")
        XCTAssertLessThan(delete.frame.minY, edit.frame.maxY, "两按钮纵向重叠")
        XCTAssertGreaterThan(delete.frame.midX, edit.frame.midX, "「删除本次」在「调整本次」右侧")
        XCTAssertLessThanOrEqual(bar.frame.maxY, card.frame.minY + 1, "整条菜单在卡片上方")
        XCTAssertGreaterThanOrEqual(bar.frame.minX, 16)
        XCTAssertLessThanOrEqual(bar.frame.maxX, window.bounds.width - 16, "整条菜单钳在屏幕内")
    }

    /// ← popupBoundsList(#533): 竖排两枚胶囊之间的空档不属于菜单,空白点击照常收层。
    func testStackedMenuGapBetweenCapsulesPassesOutsideTapThrough() throws {
        lift(day: 7)
        let card = try XCTUnwrap(floatingCard())
        let edit = try XCTUnwrap(button("course_float_edit"))
        let backdrop = try XCTUnwrap(window.subviews.first {
            NSStringFromClass(type(of: $0)).contains("CourseFloatingOutsideView")
        })
        let gap = CGPoint(x: card.frame.midX, y: (edit.frame.maxY + card.frame.minY) / 2)
        XCTAssertNotNil(backdrop.hitTest(gap, with: nil), "两枚胶囊之间的空档必须放行空白点击")
        XCTAssertNil(backdrop.hitTest(CGPoint(x: edit.frame.midX, y: edit.frame.midY), with: nil),
                     "点在「调整本次」胶囊上不得当空白消费")
    }

    // MARK: - 手势取消回原位(#530 FloatDragRegressionTest)

    func testCancelingDragGestureRestoresFloatingCardToOriginAndKeepsSession() throws {
        lift(day: 3)
        let origin = liftedFrame(day: 3)
        let pan = StubPan()
        pan.point = CGPoint(x: origin.midX, y: origin.midY)
        pan.shift = .zero
        setState(pan, .began)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        XCTAssertTrue(drag.isDragging)

        pan.point = CGPoint(x: origin.midX + 60, y: origin.midY)
        pan.shift = CGPoint(x: 60, y: 0)
        setState(pan, .changed)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)

        setState(pan, .cancelled)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        spin(0.6)

        let card = try XCTUnwrap(floatingCard(), "手势取消后浮卡必须存活")
        XCTAssertEqual(card.frame.minX, origin.minX, accuracy: 1, "浮卡回原位 X")
        XCTAssertEqual(card.frame.minY, origin.minY, accuracy: 1, "浮卡回原位 Y")
        XCTAssertNotNil(drag.source, "会话保留,可继续拖")
        XCTAssertFalse(drag.isDragging)
        let bar = try XCTUnwrap(actionBar())
        XCTAssertFalse(bar.isHidden, "回原位后菜单恢复可见")
        XCTAssertNil(drag.projection, "落点投影清空")
    }
}