// PeriodHeaderColumnSizingTests.swift — ← ui/component/PeriodHeaderColumnSizingTest.kt 逐行翻译 (GPL-3.0)
// 左侧节次栏列宽/字号求解的纯函数锁: 默认值等于原宽度、放大受行高限制、收窄先耗余量再缩字。

import XCTest
@testable import Sleepy

final class PeriodHeaderColumnSizingTests: XCTestCase {

    // MARK: - solve: 默认值(fontScale=1, widthScale=1)完全复现未接入此设置前的宽度与字号

    func testDefaultScalesReproduceOriginalReservedWidthAndUnscaledText() {
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 1, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        XCTAssertEqual(result.widthDp, 60, accuracy: 0.001)
        XCTAssertEqual(result.textScale, 1, accuracy: 0.001)
    }

    // MARK: - widthScale 收窄: 先用掉预留余量, 不够才缩字

    func testNarrowingWidthScaleShrinksTextOnlyAfterSlackIsUsedUp() {
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 0.8, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        XCTAssertEqual(result.widthDp, 48, accuracy: 0.001)
        // room = 48-6=42 < text(60-6=54) → shrink = 42/54
        XCTAssertEqual(result.textScale, 42.0 / 54.0, accuracy: 0.001)
    }

    func testMildNarrowingStaysAboveMinTextScaleFloor() {
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 0.95, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        XCTAssertGreaterThan(result.textScale, PeriodHeaderColumnSizing.minTextScale)
        XCTAssertLessThan(result.textScale, 1)
    }

    // MARK: - fontScale 放大: 受行高给出的 maxTextScale 硬顶限制, 不会超出装得下的字号

    func testEnlargingFontScaleIsCappedByRowHeightWhenRowIsTooShort() {
        // maxTextScale = 1 (行高装不下比默认更大的字) → 即使请求放大 30%, 实际字号也锁在 1。
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1.3, widthScale: 1, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        XCTAssertEqual(result.textScale, 1, accuracy: 0.001)
    }

    func testEnlargingFontScaleGrowsTextWhenRowHeightAllowsIt() {
        // maxTextScale = 1.5 (行高富余) → fontScale 1.3 在上限以内, 全额生效。
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1.3, widthScale: 1, maxTextScale: 1.5,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            drawnWidthAt: { scale in 60 * scale }, reservedWidthAt: { scale in 60 * scale })
        XCTAssertEqual(result.textScale, 1.3, accuracy: 0.01)
    }

    func testWidthNeverExceedsMaxWidthFractionOfTotalWidth() {
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 2, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        // widest = max(300*0.35, defaultWidth 60) = 105; widthScale=2 请求 120, 被夹到 105。
        XCTAssertEqual(result.widthDp, 300 * PeriodHeaderColumnSizing.maxWidthFraction, accuracy: 0.001)
    }

    func testTextScaleNeverShrinksBelowTheReadabilityFloorEvenWhenColumnIsForcedVeryNarrow() {
        // widthScale 极小时列宽先耗尽预留余量, 再把字缩到 minTextScale 封顶, 不再继续缩。
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 0.1, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        XCTAssertEqual(result.textScale, PeriodHeaderColumnSizing.minTextScale, accuracy: 0.001)
    }

    // MARK: - widest 与 narrowest 冲突时的钳制顺序, 必须与安卓 coerceAtMost→coerceAtLeast 一致

    func testWidthClampConflictResolvesToNarrowestLikeAndroidCoerceOrder() {
        // reservedWidthAt(1) = 10 → defaultWidth/widest 很小; reservedWidthAt(0.5) = 1000 →
        // reserved/drawnWidth 很大, narrowest 随之很大(1000), 构造出 widest(10) < narrowest(1000)
        // 的真实冲突。安卓 (reserved*widthScale).coerceAtMost(widest).coerceAtLeast(narrowest)
        // 在这种冲突下以后调用的 coerceAtLeast(narrowest) 为准, 结果应该是 1000 而不是 10。
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 0.5, widthScale: 1, maxTextScale: 1,
            minWidthDp: 0, horizontalPadDp: 0, totalWidthDp: 0,
            reservedWidthAt: { scale in abs(scale - 0.5) < 0.001 ? 1000 : 10 })
        XCTAssertEqual(result.widthDp, 1000, accuracy: 0.01,
            "widest(10) 与 narrowest(1000) 冲突时应以 narrowest 为准, 与安卓的钳制顺序一致")
    }

    // MARK: - drawnWidthAt 非等比收窄时, 按解出字号重测的实际宽度仍不该超过列宽

    func testNonProportionalDrawnWidthAtStillFitsAfterShrink() {
        // 人工构造一个不按比例收窄的 drawnWidthAt(含一个不随字号缩放的常数项, 近似
        // iOS 系统字体缩小后字宽不严格等比的情形): width(t) = 10 + 90*t。
        // 按 solve 原本"等比假设"算出的 shrink 会把字号缩到按此公式实测仍装不进列宽的
        // 程度(82 > 列宽 55), 需要 solve 按新字号重新实测并继续收窄才能放得下。
        func nonProportionalDrawnWidth(_ textScale: CGFloat) -> CGFloat {
            10 + 90 * textScale
        }
        let result = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 0.5, maxTextScale: 1,
            minWidthDp: 0, horizontalPadDp: 0, totalWidthDp: 1000,
            drawnWidthAt: nonProportionalDrawnWidth,
            reservedWidthAt: { _ in 100 })
        let actualWidth = nonProportionalDrawnWidth(result.textScale)
        XCTAssertLessThanOrEqual(actualWidth, result.widthDp + 0.01,
            "drawnWidthAt 不按比例收窄时, 按解出字号重测的实际宽度仍不该超过解出的列宽")
    }

    func testProportionalDrawnWidthAtUnaffectedByShrinkRefinement() {
        // drawnWidthAt 严格等比(width(t) = 60*t)时, 重测迭代应该立即判定已经放得下,
        // 结果与不传 drawnWidthAt(退化为按 reservedWidthAt 等比假设)完全一样。
        let withDrawnWidthAt = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 0.8, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            drawnWidthAt: { scale in 60 * scale }, reservedWidthAt: { _ in 60 })
        let withoutDrawnWidthAt = PeriodHeaderColumnSizing.solve(
            fontScale: 1, widthScale: 0.8, maxTextScale: 1,
            minWidthDp: 46, horizontalPadDp: 6, totalWidthDp: 300,
            reservedWidthAt: { _ in 60 })
        XCTAssertEqual(withDrawnWidthAt.widthDp, withoutDrawnWidthAt.widthDp, accuracy: 0.001)
        XCTAssertEqual(withDrawnWidthAt.textScale, withoutDrawnWidthAt.textScale, accuracy: 0.001)
    }

    // MARK: - maxTextScale

    func testMaxTextScaleHideTimeBranchIsHeightOverLabelLineHeight() {
        // legacyLabelLineSp = 12*1.25 = 15; contentHeightDp=30 → 30/15 = 2
        let scale = PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: 30, scale: 1, systemFontScale: 1, threeLineLabelSp: nil, hideTime: true)
        XCTAssertEqual(scale, 2, accuracy: 0.001)
    }

    func testMaxTextScaleLegacyBranchReturnsOneWhenRowExactlyFitsBothLines() {
        // lines = (12*1.25 + 11*1.25) = 28.75; withGap = (30.75 - 2)/28.75 = 1.0
        let scale = PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: 30.75, scale: 1, systemFontScale: 1, threeLineLabelSp: nil, hideTime: false)
        XCTAssertEqual(scale, 1, accuracy: 0.001)
    }

    func testMaxTextScaleLegacyBranchShrinksBelowOneWhenRowIsShort() {
        let scale = PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: 16, scale: 1, systemFontScale: 1, threeLineLabelSp: nil, hideTime: false)
        XCTAssertEqual(scale, 16.0 / 28.75, accuracy: 0.001)
        XCTAssertLessThan(scale, 1)
    }

    func testMaxTextScaleThreeLineBranchUsesLabelSpForHeight() {
        // labelSpForHeight(42.5) = (42.5+2.5)/3.75 = 12; threeLineLabelSp = 12 → scale = 1
        let scale = PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: 42.5, scale: 1, systemFontScale: 1, threeLineLabelSp: 12, hideTime: false)
        XCTAssertEqual(scale, 1, accuracy: 0.001)
    }

    func testMaxTextScaleScalesInverselyWithGridAndSystemFontScale() {
        // spPerDp 翻倍 → 可用的 sp 高度减半 → maxTextScale 减半 (hideTime 分支, 公式最直接)
        let base = PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: 30, scale: 1, systemFontScale: 1, threeLineLabelSp: nil, hideTime: true)
        let doubled = PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: 30, scale: 2, systemFontScale: 1, threeLineLabelSp: nil, hideTime: true)
        XCTAssertEqual(doubled, base / 2, accuracy: 0.001)
    }
}
