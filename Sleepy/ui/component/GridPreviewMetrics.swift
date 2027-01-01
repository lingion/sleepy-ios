// GridPreviewMetrics.swift — ← ui/component/GridMetrics.kt(GridEnvironment/GridPreviewMetrics 部分) 逐行翻译 (GPL-3.0)
// 设置页预览与真实周视图网格共用的尺寸取样: 网格最近一次显示时只记外部条件(宽高/行高输入),
// 不记算好的尺寸 — 之后在设置里改字号/栏宽/缩放等设置, 预览按当前设置重新计算;
// 网格还没显示过时用十二节课的样例; 旋转或分屏后按屏幕尺寸变化量推算。

import Foundation
import CoreGraphics
import UIKit

/// 网格最近一次显示时所处的环境。只记外部条件, 不记算好的尺寸。
struct GridEnvironment {
    var outerWidth: CGFloat
    var outerHeight: CGFloat
    var navExtra: CGFloat
    var screenWidthDp: CGFloat
    var screenHeightDp: CGFloat
    var slots: [TimeSlot]
    var slotWeights: [CGFloat]
    var mealBandCount: Int

    /// 旋转或分屏后网格还没重新显示时, 按屏幕尺寸的变化量推算。
    func resizedTo(screenWidthDp: CGFloat, screenHeightDp: CGFloat) -> GridEnvironment {
        var copy = self
        copy.outerWidth += screenWidthDp - self.screenWidthDp
        copy.outerHeight += screenHeightDp - self.screenHeightDp
        copy.screenWidthDp = screenWidthDp
        copy.screenHeightDp = screenHeightDp
        return copy
    }

    private static let lock = NSLock()
    private static var stored: GridEnvironment?

    /// 真实网格显示期间写入(CardsGridView, 屏外预热页不写), 设置页预览读取 ← 原版本 @Volatile var last。
    static var last: GridEnvironment? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }

    /// 网格还没显示过时的样例: 占满屏宽, 十二节课。
    static func sample(screenWidthDp: CGFloat, screenHeightDp: CGFloat) -> GridEnvironment {
        let slots: [TimeSlot] = (0..<12).map { i in
            let startTotal = 8 * 60 + 55 * i
            let endTotal = startTotal + 45
            return TimeSlot(label: "\(i + 1)", startHour: startTotal / 60, startMinute: startTotal % 60,
                             endHour: endTotal / 60, endMinute: endTotal % 60, nodeStart: i + 1)
        }
        return GridEnvironment(
            outerWidth: screenWidthDp, outerHeight: max(screenHeightDp - 200, 0), navExtra: 0,
            screenWidthDp: screenWidthDp, screenHeightDp: screenHeightDp,
            slots: slots, slotWeights: Array(repeating: 1, count: slots.count), mealBandCount: 0)
    }
}

/// 设置页预览用的网格尺寸, 与真实网格同一套计算 ← Android GridPreviewMetrics。
struct GridPreviewMetrics {
    let scale: CGFloat
    let cornerRatio: CGFloat
    let slots: [TimeSlot]
    let slotWeights: [CGFloat]
    let contentWidth: CGFloat
    let rowHeight: CGFloat
    let dayCount: Int
    let systemFontScale: CGFloat

    private var sampleIndex: Int {
        slots.lastIndex { !$0.isPlaceholder } ?? max(slots.count - 1, 0)
    }

    /// 预览展示的节次: 网格里的最后一节, 节号通常最宽。
    var sampleSlot: TimeSlot { slots[sampleIndex] }

    var headerCardHeight: CGFloat {
        let weight = sampleIndex < slotWeights.count ? slotWeights[sampleIndex] : 1
        return max(rowHeight * weight - TimetableViewportPolicy.ROW_GAP_DP * scale, 0)
    }

    func header(layout: String, style: String, hangingUnits: CGFloat, showX: Bool, hideTime: Bool,
                centerTime: Bool, fontScale: CGFloat, widthScale: CGFloat) -> GridHeaderColumn {
        gridHeaderColumn(
            slots: slots, layout: layout, style: style, hangingUnits: hangingUnits, showX: showX,
            hideTime: hideTime, centerTime: centerTime, scale: scale, systemFontScale: systemFontScale,
            contentHeightDp: gridHeaderContentHeight(slots: slots, slotWeights: slotWeights,
                                                      rowHeight: rowHeight, scale: scale),
            totalWidthDp: contentWidth, fontScale: fontScale, widthScale: widthScale)
    }

    /// 占 [periods] 节课的课程卡高度。
    func courseCardHeight(periods: Int) -> CGFloat {
        TimetableViewportPolicy.longBreakCardHeightDp(
            naturalSpanDp: rowHeight * CGFloat(periods), gapDp: TimetableViewportPolicy.ROW_GAP_DP * scale)
    }

    func courseCardWidth(headerWidth: CGFloat) -> CGFloat {
        // ← gridDayWidth: gapW = 5×scale(与 CardsGridView 的 gapW 同值)
        max((contentWidth - headerWidth - 5 * scale * CGFloat(dayCount + 1)) / CGFloat(dayCount), 0)
    }
}

/// 构造当前设置页预览所需的 GridPreviewMetrics: 优先用网格最近一次真实显示的环境
/// (按当前屏幕尺寸的变化量推算), 否则退化为十二节课样例 ← 原版本 rememberGridPreviewMetrics()。
func currentGridPreviewMetrics() -> GridPreviewMetrics {
    let screenSize = UIScreen.main.bounds.size
    let resized = GridEnvironment.last?.slots.contains { !$0.isPlaceholder } == true
        ? GridEnvironment.last?.resizedTo(screenWidthDp: screenSize.width, screenHeightDp: screenSize.height)
        : nil
    let environment = resized ?? GridEnvironment.sample(screenWidthDp: screenSize.width, screenHeightDp: screenSize.height)

    let scale = CGFloat(AppPrefs.shared.getGridScale())
    // ← gridOuterPadding(scale)×2; 预览非像素级, 省略取整到像素那一步。
    let padding = 2 * (8 * scale)
    let systemFontScale = systemFontScaleProxy
    // ← gridMealBandHeight: 预览与网格 GeometryReader 内的 CourseGridRowLayout 不同源,
    // 没有逐实例的真实 mealGapExtra, 用同一固定公式近似(与安卓 rememberGridPreviewMetrics 同口径)。
    let mealBand: CGFloat = AppPrefs.shared.isGridLongBreakSpacing() ? 24 * scale * systemFontScale : 0
    let contentWidth = max(environment.outerWidth - padding, 0)
    let availableGridHeight = max(
        environment.outerHeight - padding - 52 * scale - TimetableViewportPolicy.ROW_GAP_DP * scale
            - environment.navExtra - mealBand * CGFloat(environment.mealBandCount), 0)
    let baseRowHeight = TimetableViewportPolicy.baseRowHeightDp(
        adaptive: AppPrefs.shared.isGridAdaptiveHeight(),
        fitRowHeightDp: TimetableViewportPolicy.fitRowHeightDp(
            availableGridHeightDp: availableGridHeight, slotWeights: environment.slotWeights,
            slotCount: environment.slotWeights.count, contentScale: scale),
        contentScale: scale)
    let safeScale = min(max(scale, 0.7), 1.3)
    let rowHeight = TimetableViewportPolicy.manualRowHeightDp(
        baseRowHeightDp: baseRowHeight, verticalScale: CGFloat(AppPrefs.shared.getGridRowScale()),
        minRowHeightDp: TimetableViewportPolicy.MIN_ROW_DP * safeScale,
        maxRowHeightDp: TimetableViewportPolicy.MAX_ROW_DP * safeScale)

    return GridPreviewMetrics(
        scale: scale, cornerRatio: CGFloat(AppPrefs.shared.getGridCornerRatio()),
        slots: environment.slots, slotWeights: environment.slotWeights, contentWidth: contentWidth,
        rowHeight: rowHeight, dayCount: max(AppPrefs.shared.getVisibleDays().count, 1),
        systemFontScale: systemFontScale)
}
