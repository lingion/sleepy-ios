// PeriodHeaderColumnSizing.swift — ← ui/component/PeriodHeaderColumnSizing.kt 逐行翻译 (GPL-3.0)
// 左侧节次栏列宽与字号的取舍, 纯计算, 单位 pt (项目 dp→pt 1:1 惯例)。0 UIKit/SwiftUI 依赖, 单测覆盖。
//
// 平台说明(交付报告详述): 本文件提供 fontScale/widthScale 两个用户系数的求解算法, 并已接入
// PeriodHeaderSettingsScreen 自身的设置与预览链路。接入真实周视图网格(CardsGridView 的列宽/
// 整列字号计算)需要把该计算从 GeometryReader 之外移到行高已知之后(与 原版本
// gridHeaderColumn 依赖真实行高同理) — 这是对既有、高度耦合且本机无法编译验证的网格渲染
// 代码的结构性改动, 本次未做。

import Foundation
import CoreGraphics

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
        let drawn = min(fitting * fontScale, max(fitting, maxTextScale))
        let drawnWidth = (drawnWidthAt ?? reservedWidthAt)(drawn)
        let reserveScale: CGFloat = fontScale <= 1 ? fontScale : max(1, drawn)
        let reserved = max(reservedWidthAt(reserveScale), drawnWidth, minWidthDp)
        let defaultWidth = max(reserveScale == 1 ? reserved : reservedWidthAt(1), minWidthDp)
        let widest = max(totalWidthDp * maxWidthFraction, defaultWidth)
        let text = max(drawnWidth - horizontalPadDp, 0)
        let narrowest = horizontalPadDp + text * min(1, minTextScale / drawn)
        let width = min(max(reserved * widthScale, narrowest), widest)
        let room = width - horizontalPadDp
        let shrink: CGFloat = room < text ? room / text : 1
        return Result(widthDp: width, textScale: drawn * shrink)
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
