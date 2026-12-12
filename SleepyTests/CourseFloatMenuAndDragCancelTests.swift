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
        // UIStackView fillEqually/竖排重排在下一布局 pass 才落 frame;
        // 断言前让布局真跑,不读 .zero 帧。
        settleLayout()
    }

    private func settleLayout() {
        window.layoutIfNeeded()
        spin(0.05)
        window.layoutIfNeeded()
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
    /// 锁 window 级真实命中链:bar 是 window 直接子视图,若 bar 自身吞掉空档,
    /// backdrop 收不到点击,收层路径断裂 — 必须 window.hitTest 穿透到 backdrop。
    /// button.frame 是 bar 局部坐标,window 级断言一律先 convert 到 window 坐标系。
    func testStackedMenuGapBetweenCapsulesPassesOutsideTapThrough() throws {
        lift(day: 7)
        settleLayout()
        let card = try XCTUnwrap(floatingCard())
        let edit = try XCTUnwrap(button("course_float_edit"))
        XCTAssertFalse(edit.frame.isEmpty, "布局必须已落 frame")
        let backdrop = try XCTUnwrap(window.subviews.first {
            NSStringFromClass(type(of: $0)).contains("CourseFloatingOutsideView")
        })
        let editWin = edit.convert(edit.bounds, to: window)
        let gap = CGPoint(x: card.frame.midX, y: (editWin.maxY + card.frame.minY) / 2)
        let gapHit = window.hitTest(gap, with: nil)
        XCTAssertTrue(gapHit === backdrop || gapHit === card || gapHit?.isDescendant(of: card) == true,
                      "空档点击必须穿透菜单容器到收层/卡路径,实际命中 \(String(describing: gapHit))")
        let editHit = window.hitTest(CGPoint(x: editWin.midX, y: editWin.midY), with: nil)
        XCTAssertTrue(editHit === edit || editHit?.isDescendant(of: edit) == true,
                      "点在「调整本次」胶囊上必须命中按钮")
        XCTAssertFalse(dropView.shouldInterceptOutsideTap(at: CGPoint(x: editWin.midX, y: editWin.midY)),
                       "胶囊命中不得当空白消费")
        XCTAssertTrue(dropView.shouldInterceptOutsideTap(at: CGPoint(x: 5, y: 700)),
                      "远离浮层的空白必须拦截收层")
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

    /// ← 复审补充(#530 chipPending 语义): 落卡进待审批窗口后 settleFloating 已清
    /// isHolding,收层守卫必须并上 awaitingConfirmation——窗口内手动翻到别的周,
    /// 浮卡与 pending 确认不得被收掉;审批取消回原位后守卫恢复按活周比较。
    func testPendingConfirmationWindowSurvivesManualWeekChangeUntilResolved() throws {
        lift(day: 3)
        dropView.onMove = { _, _, _, _, _, _, _ in true } // 受理,停在待审批
        let origin = liftedFrame(day: 3)
        let pan = StubPan()
        pan.point = CGPoint(x: origin.midX, y: origin.midY)
        pan.shift = .zero
        setState(pan, .began)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        // 拖到 day 5 槽位(两列 88pt)后松手 → 走 finishDrag(commit: true) 审批路径。
        pan.point = CGPoint(x: origin.midX + 88, y: origin.midY)
        pan.shift = CGPoint(x: 88, y: 0)
        setState(pan, .changed)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        setState(pan, .ended)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        settleLayout()

        XCTAssertTrue(drag.awaitingConfirmation, "落卡必须停在待审批窗口")
        XCTAssertFalse(drag.isHolding, "settleFloating 已清 isHolding,窗口只剩 awaitingConfirmation")
        XCTAssertNotNil(drag.source)
        XCTAssertFalse(CourseFloatWeekPolicy.shouldDismiss(cardWeek: drag.week, selectedWeek: 3,
            isHolding: drag.isHolding || drag.awaitingConfirmation),
            "待审批窗口内手动翻到别的周不得收层(单看 isHolding 会误收,pending move 悬空)")
        XCTAssertNotNil(floatingCard(), "浮卡存活")

        // 审批取消 → returnToOrigin,awaitingConfirmation 落 false,守卫恢复。
        drag.resolveConfirmation(saved: false)
        spin(0.6)
        XCTAssertFalse(drag.awaitingConfirmation)
        XCTAssertNotNil(drag.source, "取消后会话保留可续拖")
        XCTAssertTrue(CourseFloatWeekPolicy.shouldDismiss(cardWeek: drag.week, selectedWeek: 2,
            isHolding: drag.isHolding || drag.awaitingConfirmation),
            "审批结束后手动换周守卫恢复按活周比较")
    }

    /// ← 复审补充: 审批完成(saved: true)走 finishDrag(commit: false) → context.end,
    /// 活周/会话全清,守卫因 cardWeek=nil 恒不收(无浮卡可收)。
    func testConfirmedMoveEndsSessionAndClearsLiveWeek() throws {
        lift(day: 3)
        dropView.onMove = { _, _, _, _, _, _, _ in true }
        let origin = liftedFrame(day: 3)
        let pan = StubPan()
        pan.point = CGPoint(x: origin.midX, y: origin.midY)
        pan.shift = .zero
        setState(pan, .began)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        pan.point = CGPoint(x: origin.midX + 88, y: origin.midY)
        pan.shift = CGPoint(x: 88, y: 0)
        setState(pan, .changed)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        setState(pan, .ended)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        settleLayout()
        XCTAssertTrue(drag.awaitingConfirmation)

        drag.resolveConfirmation(saved: true)
        spin(0.3)
        XCTAssertFalse(drag.awaitingConfirmation)
        XCTAssertNil(drag.source, "审批完成后会话结束")
        XCTAssertNil(drag.week, "活周随 end 清空")
        XCTAssertFalse(CourseFloatWeekPolicy.shouldDismiss(cardWeek: drag.week, selectedWeek: 2,
            isHolding: drag.isHolding || drag.awaitingConfirmation))
    }

    /// ← 侦察缺口第 5 条(#530): 边缘翻页推进活周后无落点松手,浮卡回原位几何,
    /// 但活周停留在目的周(源周不变);手动翻回源周必须收层,按源周比较会残留。
    func testReturnToOriginKeepsLiveWeekAtDestinationForDismissGuard() throws {
        lift(day: 3)
        XCTAssertEqual(drag.week, 1)
        XCTAssertEqual(drag.source?.displayWeek, 1)
        let origin = liftedFrame(day: 3)
        let pan = StubPan()
        pan.point = CGPoint(x: origin.midX, y: origin.midY)
        pan.shift = .zero
        setState(pan, .began)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        XCTAssertTrue(drag.isDragging)
        // 边缘翻页推进(updateLocation 翻页分支同款赋值):活周与视图周同步到 2。
        dropView.week = 2
        drag.week = 2

        setState(pan, .cancelled)
        dropView.perform(NSSelectorFromString("moveFloating:"), with: pan)
        spin(0.6)

        XCTAssertNotNil(drag.source, "回原位后会话保留")
        XCTAssertEqual(drag.source?.displayWeek, 1, "源身份不改写")
        XCTAssertEqual(drag.week, 2, "活周停留在目的周")
        XCTAssertFalse(drag.isDragging)
        XCTAssertTrue(CourseFloatWeekPolicy.shouldDismiss(cardWeek: drag.week, selectedWeek: 1,
                                                          isHolding: drag.isDragging),
                      "手动翻回源周 1:按活周 2 判必须收层(旧实现按源周判 1==1 残留)")
        XCTAssertFalse(CourseFloatWeekPolicy.shouldDismiss(cardWeek: drag.week, selectedWeek: 2,
                                                           isHolding: drag.isDragging),
                       "选中周与活周一致时不收")
    }
}
