// PeriodHeaderColumnSizing.swift — ← ui/component/PeriodHeaderColumnSizing.kt 逐行翻译 (GPL-3.0)
// 左侧节次栏列宽与字号的取舍, 纯计算, 单位 pt (项目 dp→pt 1:1 惯例)。0 UIKit/SwiftUI 依赖, 单测覆盖。
//
// periodHeaderColumnSize/gridHeaderColumn (本文件末尾) 是真实周视图网格与设置页预览共用的
// 列尺寸入口, 与 Android GridMetrics.kt/PeriodHeaderColumnSizing.kt 的两个同名函数对齐:
// 列宽与字号从预留宽度与实际绘制字号共同求解, 由 CardsGridView 在拿到真实行高之后调用。

import Foundation
import CoreGraphics
import UIKit

/// 左侧节次栏的最终尺寸: 列宽, 以及相对默认字号的文字系数。
struct PeriodHeaderColumnSize: Equatable {
    let width: CGFloat
    let textScale: CGFloat
}

/// 经典布局标签与时间两行之间的间距(未乘网格缩放)。
let legacyHeaderRowGapDp: CGFloat = 2

/// 节次栏列宽与字号的取舍, 纯计算, 单位 pt。
enum PeriodHeaderColumnSizing {
    /// 默认列宽下限(未乘网格缩放)。
    static let minWidthDp: CGFloat = 46
    /// 收窄列宽时文字最多缩到默认的这个比例, 再窄就看不清了。
    static let minTextScale: CGFloat = 0.55
    /// 加宽后最多占网格总宽的比例, 给课程列留出空间。
    static let maxWidthFraction: CGFloat = 0.35

    struct Result: Equatable { let widthDp: CGFloat; let textScale: CGFloat }

    /// 列宽从预留宽度算起, 字号由行高和列宽共同收口: 任何取值下实际文字都放得进列宽, 不截断。
    /// 行高装不下默认字号时([maxTextScale] 小于 1), 用户系数从装得下的字号起算, 滑杆全程有效。
    ///
    /// - Parameters:
    ///   - drawnWidthAt: 给定文字系数下按实际字号量出的整列宽, 含两侧内边距; 不传则等于预留宽度
    ///   - reservedWidthAt: 给定文字系数下的默认列宽, 含两侧内边距。三行布局按最大字号预留,
    ///     收窄时先用掉这部分余量, 放不下实际文字才缩字
    static func solve(
        fontScale: CGFloat,
        widthScale: CGFloat,
        maxTextScale: CGFloat,
        minWidthDp: CGFloat,
        horizontalPadDp: CGFloat,
        totalWidthDp: CGFloat,
        drawnWidthAt: ((CGFloat) -> CGFloat)? = nil,
        reservedWidthAt: (CGFloat) -> CGFloat
    ) -> Result {
        let fitting: CGFloat = maxTextScale >= 0.999 ? 1 : maxTextScale
        let drawn: CGFloat = min(fitting * fontScale, max(fitting, maxTextScale))
        // 不能写成 (drawnWidthAt ?? reservedWidthAt)(drawn): reservedWidthAt 是不可逃逸参数,
        // 只能直接调用, 不能当作值传给 ??。
        let drawnWidth: CGFloat
        if let drawnWidthAt {
            drawnWidth = drawnWidthAt(drawn)
        } else {
            drawnWidth = reservedWidthAt(drawn)
        }
        let reserveScale: CGFloat = fontScale <= 1 ? fontScale : max(1, drawn)
        let reserved: CGFloat = max(reservedWidthAt(reserveScale), drawnWidth, minWidthDp)
        let defaultWidth: CGFloat = max(reserveScale == 1 ? reserved : reservedWidthAt(1), minWidthDp)
        let widest: CGFloat = max(totalWidthDp * maxWidthFraction, defaultWidth)
        let text: CGFloat = max(drawnWidth - horizontalPadDp, 0)
        let narrowest: CGFloat = horizontalPadDp + text * min(1, minTextScale / drawn)
        // 安卓先 coerceAtMost(widest) 再 coerceAtLeast(narrowest): 两者冲突(宽度上限反而
        // 小于收窄下限)时以 narrowest 为准。顺序不能反过来写成先 max 再 min, 否则冲突时
        // 会错误地以 widest 为准。
        let width: CGFloat = max(min(reserved * widthScale, widest), narrowest)
        let room: CGFloat = width - horizontalPadDp
        let shrink: CGFloat = room < text ? room / text : 1
        // shrink 是按"文字宽度与字号成正比"这个假设, 从 drawn 这个字号算出来的等比收缩系数。
        // iOS 系统字体缩小后的实际字宽并不严格等比(含不随字号缩放的内边距、四舍五入等),
        // 等比缩完的字号实际画出来可能仍然装不进列宽。有 drawnWidthAt 时按缩完的字号重新
        // 实测, 还超出就继续缩, 直到放得下或达到迭代上限; 迭代次数固定封顶、每次都严格
        // 不比上一次宽, 结果确定。没有传 drawnWidthAt 或本来就放得下(shrink == 1, 未进入
        // 这段)时跳过, 结果与原来完全一样。
        var finalShrink = shrink
        if let drawnWidthAt, shrink < 1 {
            for _ in 0..<8 {
                let candidateWidth = drawnWidthAt(drawn * finalShrink)
                let candidateText = max(candidateWidth - horizontalPadDp, 0)
                if candidateText <= room {
                    break
                }
                let nextShrink = finalShrink * room / candidateText
                if !(nextShrink < finalShrink) {
                    // 没有再收窄(数值精度或退化输入), 保留当前值, 不再继续, 避免死循环。
                    break
                }
                finalShrink = nextShrink
            }
        }
        return Result(widthDp: width, textScale: drawn * finalShrink)
    }

    /// 行高装得下的最大文字系数。三行布局的默认字号由行高决定([threeLineLabelSp]),
    /// 所以常规行高下几乎没有放大余量; 经典布局是标签加时间两行, 隐藏时间后只剩标签。
    static func maxTextScale(
        contentHeightDp: CGFloat,
        scale: CGFloat,
        systemFontScale: CGFloat,
        threeLineLabelSp: CGFloat?,
        hideTime: Bool
    ) -> CGFloat {
        let spPerDp = scale * systemFontScale
        if let threeLineLabelSp {
            return PeriodHeaderAdaptiveFont.labelSpForHeight(contentHeightDp / spPerDp) / threeLineLabelSp
        }
        if hideTime {
            return contentHeightDp / (legacyLabelLineSp * spPerDp)
        }
        // 行高不够时先让出两行间距, 再缩字 (与 legacyColumnVerticalFit 同一口径)
        let lines = (legacyLabelLineSp + legacyTimeLineSp) * spPerDp
        let withGap = (contentHeightDp - legacyHeaderRowGapDp * scale) / lines
        return withGap >= 1 ? withGap : min(1, contentHeightDp / lines)
    }

    // 与 adaptiveHeaderLabelStyle / adaptiveHeaderTimeStyle 的行高一致: 字号 × 1.25
    private static let legacyLabelLineSp = PeriodHeaderAdaptiveFont.BASE_LABEL_SP * 1.25
    private static let legacyTimeLineSp = PeriodHeaderAdaptiveFont.BASE_TIME_SP * 1.25
}

// MARK: - 真实网格 / 设置页预览共用的列尺寸入口 ← GridMetrics.kt + PeriodHeaderColumnSizing.kt(top-level)

/// 节次栏整列的排布结果 ← Android GridHeaderColumn。
/// [placements] 只含非占位行, 三行布局才有; [legacyAxis] 只有经典布局按连字符/居中对齐时才有。
struct GridHeaderColumn {
    let size: PeriodHeaderColumnSize
    let font: PeriodHeaderAdaptiveFont?
    let placements: [PeriodHeaderPlacement]?
    let legacyAxis: CGFloat?
}

/// 最矮一个节次行的文字可用高度(pt), 已扣行隙与卡片内边距。整列字号由它决定。
/// ← gridHeaderContentHeight(GridMetrics.kt)。真实网格直接用每行实测高度收口(见
/// CourseTableView.swift 的 HeaderColumnGeometry); 本函数供不持有逐行高度的调用方
/// (设置页预览)按统一行高 × 权重的方式推算同一个量。
func gridHeaderContentHeight(slots: [TimeSlot], slotWeights: [CGFloat], rowHeight: CGFloat, scale: CGFloat) -> CGFloat {
    var weight: CGFloat? = nil
    for i in slots.indices where !slots[i].isPlaceholder {
        let w = i < slotWeights.count ? slotWeights[i] : 1
        weight = weight.map { min($0, w) } ?? w
    }
    let card = max(rowHeight * (weight ?? 1) - TimetableViewportPolicy.ROW_GAP_DP * scale, 0)
    return max(card - 2 * periodHeaderCardPadDp * scale, 1)
}

/// 三行布局整列的排布, 按实际绘制字号实测; 占位行不参与 ← Android threeLineColumn。
/// 每行的 contentWidth 相同, 等于对齐后的整列文字宽(pt)。
func threeLineColumn(
    slots: [TimeSlot], headerStyle: String, scale: CGFloat, font: PeriodHeaderAdaptiveFont,
    hangingUnits: CGFloat, showX: Bool
) -> [PeriodHeaderPlacement] {
    let timeFont = UIFont.systemFont(ofSize: font.timeSize * scale)
    let labelFont = UIFont.systemFont(ofSize: font.labelSize * scale, weight: .semibold)
    let rows: [PeriodHeaderMetrics] = slots.filter { !$0.isPlaceholder }.map { slot in
        let label = (showX && slot.nodeStart == slot.nodeEnd)
            ? PeriodHeaderFormatter.fullLabel(slot.nodeStart, headerStyle)
            : PeriodHeaderFormatter.range(slot.nodeStart, slot.nodeEnd, headerStyle)
        return PeriodHeaderMetrics(
            startWidth: textWidth(slot.displayStart, font: timeFont),
            endWidth: textWidth(slot.displayEnd, font: timeFont),
            labelWidth: textWidth(label, font: labelFont),
            showX: showX && slot.nodeStart == slot.nodeEnd)
    }
    return solveColumnPlacement(rows: rows, u: min(max(hangingUnits, -1), 1))
}

/// 经典布局整列共用的时间连字符轴线, 相对卡片内容框左缘 ← Android legacyHeaderAxis。
/// 列比内容宽时整组内容水平居中(余量的一半加回轴心, 与 Android `coerceAtLeast(0f)` 同口径)。
/// 只在非居中对齐时调用 — 时间居中模式以单元格中线为准, 不走这条轴线。
func legacyHeaderAxis(
    slots: [TimeSlot], headerStyle: String, scale: CGFloat, textScale: CGFloat, showX: Bool,
    size: PeriodHeaderColumnSize
) -> CGFloat {
    let effectiveScale = scale * textScale
    let timeFont = UIFont.systemFont(ofSize: 11 * effectiveScale)
    let labelFont = UIFont.systemFont(ofSize: 12 * effectiveScale, weight: .semibold)
    let dashPx = textWidth("-", font: timeFont)
    let rows: [LegacyDashRowInk] = slots.filter { !$0.isPlaceholder }.map { slot in
        let label = (showX && slot.nodeStart == slot.nodeEnd)
            ? PeriodHeaderFormatter.fullLabel(slot.nodeStart, headerStyle)
            : PeriodHeaderFormatter.range(slot.nodeStart, slot.nodeEnd, headerStyle)
        return LegacyDashRowInk(
            labelPx: textWidth(label, font: labelFont),
            timeLeftPx: textWidth(slot.displayStart, font: timeFont),
            dashPx: dashPx,
            timeRightPx: textWidth(slot.displayEnd, font: timeFont))
    }
    let column = legacyDashColumnPx(rows: rows, padPx: 0)
    let inner = size.width - 2 * periodHeaderCardPadDp * scale
    return column.dashCenterX + max((inner - column.columnWidthPx) / 2, 0)
}

/// 真实网格与设置页预览共用的列尺寸入口 ← Android periodHeaderColumnSize(top-level)。
/// - Parameters:
///   - threeLineFont: 三行布局的整列默认字号(未乘用户字号系数); 经典布局传 nil
///   - contentHeightDp: 最矮一行的内容高(已扣内边距), 见 `gridHeaderContentHeight`
///   - totalWidthDp: 网格可用总宽, 用于封顶列宽占比(MAX_WIDTH_FRACTION)
func periodHeaderColumnSize(
    slots: [TimeSlot], headerStyle: String, scale: CGFloat, threeLineFont: PeriodHeaderAdaptiveFont?,
    hangingUnits: CGFloat, showX: Bool, hideTime: Bool, centerTime: Bool,
    contentHeightDp: CGFloat, totalWidthDp: CGFloat, fontScale: CGFloat, widthScale: CGFloat,
    systemFontScale: CGFloat
) -> PeriodHeaderColumnSize {
    let result = PeriodHeaderColumnSizing.solve(
        fontScale: fontScale,
        widthScale: widthScale,
        maxTextScale: PeriodHeaderColumnSizing.maxTextScale(
            contentHeightDp: contentHeightDp, scale: scale, systemFontScale: systemFontScale,
            threeLineLabelSp: threeLineFont?.labelSize, hideTime: hideTime),
        minWidthDp: PeriodHeaderColumnSizing.minWidthDp * scale,
        horizontalPadDp: 2 * periodHeaderCardPadDp * scale,
        totalWidthDp: totalWidthDp,
        drawnWidthAt: { textScale in
            if let threeLineFont {
                let column = threeLineColumn(slots: slots, headerStyle: headerStyle, scale: scale,
                                              font: threeLineFont.scaledBy(textScale),
                                              hangingUnits: hangingUnits, showX: showX)
                return (column.first?.contentWidth ?? 0) + 2 * periodHeaderCardPadDp * scale
            }
            return legacyTimeWidthDp(slots: slots, headerStyle: headerStyle, scale: scale, showX: showX,
                                      hideTime: hideTime, centerTime: centerTime, textScale: textScale,
                                      hiddenTimeMinWidth: 0)
        }
    ) { textScale in
        if let threeLineFont {
            return threeLineWidthDp(slots: slots, headerStyle: headerStyle, scale: scale,
                                     hangingUnits: hangingUnits, showX: showX,
                                     targetLabelSp: PeriodHeaderAdaptiveFont.MAX_LABEL_SP * textScale)
        }
        // 预留宽度(reservedWidthAt)不读 centerTime, 始终按连字符轴线几何算, 与安卓同一处
        // 不传 centerTime(取默认值 false)一致 —— 时间居中只影响实际绘制(drawnWidthAt)的宽度,
        // 不改变三行布局按最大字号投影那种"预留"语义的几何假设。
        return legacyTimeWidthDp(slots: slots, headerStyle: headerStyle, scale: scale, showX: showX,
                                  hideTime: hideTime, centerTime: false, textScale: textScale,
                                  hiddenTimeMinWidth: 0)
    }
    return PeriodHeaderColumnSize(width: result.widthDp, textScale: result.textScale)
}

/// 解出节次栏整列的宽度、字号与对齐 ← Android gridHeaderColumn。整列共用一个字号, 由最紧的一行决定。
func gridHeaderColumn(
    slots: [TimeSlot], layout: String, style: String, hangingUnits: CGFloat, showX: Bool,
    hideTime: Bool, centerTime: Bool, scale: CGFloat, systemFontScale: CGFloat,
    contentHeightDp: CGFloat, totalWidthDp: CGFloat, fontScale: CGFloat, widthScale: CGFloat
) -> GridHeaderColumn {
    let baseFont: PeriodHeaderAdaptiveFont? = layout == "three_line"
        ? threeLineBaseFont(slots: slots, headerStyle: style, scale: scale, showX: showX,
                             contentHeightDp: contentHeightDp, systemFontScale: systemFontScale)
        : nil
    let size = periodHeaderColumnSize(
        slots: slots, headerStyle: style, scale: scale, threeLineFont: baseFont,
        hangingUnits: hangingUnits, showX: showX, hideTime: hideTime, centerTime: centerTime,
        contentHeightDp: contentHeightDp, totalWidthDp: totalWidthDp, fontScale: fontScale,
        widthScale: widthScale, systemFontScale: systemFontScale)
    let font = baseFont?.scaledBy(size.textScale)
    let placements = font.map {
        threeLineColumn(slots: slots, headerStyle: style, scale: scale, font: $0,
                         hangingUnits: hangingUnits, showX: showX)
    }
    // 时间居中模式以单元格中线为准, 不用连字符轴线
    let legacyAxis: CGFloat? = (font != nil || centerTime) ? nil
        : legacyHeaderAxis(slots: slots, headerStyle: style, scale: scale, textScale: size.textScale,
                            showX: showX, size: size)
    return GridHeaderColumn(size: size, font: font, placements: placements, legacyAxis: legacyAxis)
}

private func threeLineBaseFont(
    slots: [TimeSlot], headerStyle: String, scale: CGFloat, showX: Bool,
    contentHeightDp: CGFloat, systemFontScale: CGFloat
) -> PeriodHeaderAdaptiveFont {
    let timeFont = UIFont.systemFont(ofSize: 11 * scale)
    let labelFont = UIFont.systemFont(ofSize: 12 * scale, weight: .semibold)
    let rows: [PeriodHeaderAdaptiveFont.RowConstraint] = slots.filter { !$0.isPlaceholder }.map { slot in
        let time = max(textWidth(slot.displayStart, font: timeFont), textWidth(slot.displayEnd, font: timeFont))
        let label = (showX && slot.nodeStart == slot.nodeEnd)
            ? PeriodHeaderFormatter.fullLabel(slot.nodeStart, headerStyle)
            : PeriodHeaderFormatter.range(slot.nodeStart, slot.nodeEnd, headerStyle)
        let labelW = textWidth(label, font: labelFont)
        return .init(inkWidthSp: time + labelW, timeMaxWidthSp: time, labelWidthSp: labelW)
    }
    return PeriodHeaderAdaptiveFont.forColumn(
        cardWidthSp: 240,
        cardHeightSp: PeriodHeaderAdaptiveFont.heightForFont(contentHeightDp: contentHeightDp, scale: scale,
                                                               systemFontScale: systemFontScale),
        rows: rows)
}
