// GridCardText.swift — ← ui/component/GridCardText.kt 逐行翻译 (GPL-3.0)
// 网格卡片里的课程名与副信息, 普通课程卡(CourseOverlayCard)、冲突课程卡(ConflictCourseCard)
// 和设置页预览共用。
//
// 平台偏差(有意保留, 见交付报告): Compose 版靠 Layout + onTextLayout 读取「实际笔画左右范围」
// (InkBounds)做换行后定位; SwiftUI 没有等价的运行期逐行 ink 读数接口, 改用 TextKit
// (NSLayoutManager/NSTextContainer) 在渲染前离线量出换行结果与每行实际宽度, 按同一套公式
// (GridCardTextLayout)解算位置, 再用显式 frame+offset 落位, 不依赖 SwiftUI Text 自身的
// 隐式尺寸语义。两种实现在默认值(x=y=0.5, 居中)与整段文字不需要换行时完全等价; 字体渲染细节
// (连字、字距)可能带来亚像素级差异。

import SwiftUI
import UIKit

/// 网格卡片文字的几何, 单位 pt (项目 dp→pt 1:1 惯例, 与 UIFont 实测口径一致)。
/// 纯函数, 与 Android GridCardTextLayout 1:1。
enum GridCardTextLayout {
    /// 引入行数设置之前副信息的固定行数; 这个高度以内副信息永远优先于课程名。
    static let guaranteedSubLines = 2

    struct Tops: Equatable { let name: CGFloat; let sub: CGFloat }

    /// 副信息可用高度: 行数调大后也给课程名留出一行; 两行以内不受限, 与原行为一致。
    static func subMaxHeight(height: CGFloat, maxLines: Int, nameLineHeight: CGFloat, subLineHeight: CGFloat) -> CGFloat {
        guard maxLines > guaranteedSubLines else { return height }
        let leavingName = height - ceil(nameLineHeight)
        let guaranteed = ceil(subLineHeight) * CGFloat(guaranteedSubLines)
        return min(max(max(leavingName, guaranteed), 0), height)
    }

    /// 两段文字的顶边。位置更靠上的一段排在上面, 相同则课程名在上;
    /// 剩余高度按各自的比例分配, 因此任何取值下两段都不重叠, 也不超出卡片。
    static func tops(height: CGFloat, nameHeight: CGFloat, subHeight: CGFloat, nameY: CGFloat, subY: CGFloat) -> Tops {
        let slack = max(height - nameHeight - subHeight, 0)
        let nameOffset = (slack * nameY).rounded()
        let subOffset = (slack * subY).rounded()
        if subY >= nameY {
            return Tops(name: nameOffset, sub: subOffset + nameHeight)
        } else {
            return Tops(name: nameOffset + subHeight, sub: subOffset)
        }
    }

    /// 文本框的左边。文本换行后文本框总是占满整行, 直接移动文本框看不出位置变化,
    /// 所以按实际笔画范围([inkLeft], [inkRight], 相对文本框)定位。
    static func left(width: CGFloat, boxWidth: CGFloat, inkLeft: CGFloat, inkRight: CGFloat, x: CGFloat) -> CGFloat {
        if x == 0.5 { return ((width - boxWidth) * 0.5).rounded() }
        let inkWidth = min(max(inkRight - inkLeft, 0), width)
        return ((width - inkWidth) * x - inkLeft).rounded()
    }

    /// 多行文字的行间对齐跟随位置: 靠左时左对齐, 靠右时右对齐, 其余居中。
    static func align(_ x: CGFloat) -> TextAlignment {
        if x < 0.25 { return .leading }
        if x > 0.75 { return .trailing }
        return .center
    }
}

/// 一段文字换行后的实测结果(TextKit 口径, 单位 pt): 渲染行数、文本框宽度与实际笔画左右范围。
///
/// [boxWidth] 对齐 Compose Paragraph 的实现细节: 折成 2 行及以上时文本框占满给定宽度约束
/// (不收缩贴合最宽行), 只有 1 行(未换行)时才按内容收缩 — 这正是 Compose 版需要
/// ink bounds 校正的原因(box 已经撑满行宽, 直接移动看不出效果), 这里显式复刻这一行为
/// 而不是依赖 SwiftUI Text 自身不透明的尺寸语义。
struct GridCardTextMeasurement: Equatable {
    let lineCount: Int
    let boxWidth: CGFloat
    let inkLeft: CGFloat
    let inkRight: CGFloat
    let renderedHeight: CGFloat
}

enum GridCardTextMeasurer {
    static func measure(
        _ text: String,
        font: UIFont,
        lineHeight: CGFloat,
        maxWidth: CGFloat,
        maxLines: Int,
        align: TextAlignment,
        maxHeight: CGFloat? = nil
    ) -> GridCardTextMeasurement {
        guard !text.isEmpty, maxWidth > 0, maxLines > 0 else {
            return GridCardTextMeasurement(lineCount: 0, boxWidth: 0, inkLeft: 0, inkRight: 0, renderedHeight: 0)
        }
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let container = NSTextContainer(size: CGSize(width: maxWidth, height: maxHeight ?? .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = maxLines
        container.lineBreakMode = .byTruncatingTail
        let manager = NSLayoutManager()
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)

        var lineWidths: [CGFloat] = []
        var glyphIndex = 0
        let glyphCount = manager.numberOfGlyphs
        while glyphIndex < glyphCount, lineWidths.count < maxLines {
            var lineRange = NSRange(location: 0, length: 0)
            _ = manager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: &lineRange)
            // 行内实际笔画宽(比整行行盒更贴合实测字宽, 排除行末截断号带来的虚宽)。
            let ink = manager.boundingRect(forGlyphRange: lineRange, in: container)
            lineWidths.append(min(ink.width, maxWidth))
            glyphIndex = NSMaxRange(lineRange)
        }
        guard !lineWidths.isEmpty else {
            return GridCardTextMeasurement(lineCount: 0, boxWidth: 0, inkLeft: 0, inkRight: 0, renderedHeight: 0)
        }
        let widest = lineWidths.max() ?? 0
        let boxWidth = lineWidths.count > 1 ? maxWidth : min(widest, maxWidth)
        func positioned(_ w: CGFloat) -> (CGFloat, CGFloat) {
            switch align {
            case .leading: return (0, w)
            case .trailing: return (boxWidth - w, boxWidth)
            case .center: let left = (boxWidth - w) / 2; return (left, left + w)
            }
        }
        var inkLeft = CGFloat.greatestFiniteMagnitude
        var inkRight: CGFloat = 0
        for w in lineWidths {
            let (l, r) = positioned(w)
            inkLeft = min(inkLeft, l)
            inkRight = max(inkRight, r)
        }
        let renderedHeight = CGFloat(lineWidths.count) * lineHeight
        return GridCardTextMeasurement(lineCount: lineWidths.count, boxWidth: boxWidth,
                                        inkLeft: inkLeft, inkRight: inkRight, renderedHeight: renderedHeight)
    }
}

/// 网格卡片里的课程名与副信息, 普通课程卡、冲突课程卡和设置页预览共用。
/// [nameFont]/[subFont] 与 [nameLineHeight]/[subLineHeight] 为未套用用户字号系数的样式
/// (调用方已按场景决定基准字号; 本视图只负责叠加 [spec] 的字号/行数/位置)。
/// [middleNameAlign] 是课程名左右位置正好居中时的行间对齐。
struct GridCardText: View {
    let name: String
    let sub: String
    let nameFont: UIFont
    let nameLineHeight: CGFloat
    let subFont: UIFont
    let subLineHeight: CGFloat
    let color: Color
    var subColor: Color? = nil
    let spec: GridCardTextSpec
    var middleNameAlign: TextAlignment = .center
    var strikethrough: Bool = false

    private var hasSub: Bool { !sub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 0)
            let height = max(geo.size.height, 0)
            let scaledNameFont = nameFont.withSize(nameFont.pointSize * spec.name.scale)
            let scaledSubFont = subFont.withSize(subFont.pointSize * spec.sub.scale)
            let scaledNameLineHeight = nameLineHeight * spec.name.scale
            let scaledSubLineHeight = subLineHeight * spec.sub.scale

            let nameAlign = spec.name.x == 0.5 ? middleNameAlign : GridCardTextLayout.align(spec.name.x)
            let subAlign = GridCardTextLayout.align(spec.sub.x)

            let subMaxH = hasSub
                ? GridCardTextLayout.subMaxHeight(height: height, maxLines: spec.sub.maxLines,
                                                   nameLineHeight: scaledNameLineHeight, subLineHeight: scaledSubLineHeight)
                : 0
            let subMeasure = hasSub
                ? GridCardTextMeasurer.measure(sub, font: scaledSubFont, lineHeight: scaledSubLineHeight,
                                                maxWidth: width, maxLines: spec.sub.maxLines, align: subAlign, maxHeight: subMaxH)
                : GridCardTextMeasurement(lineCount: 0, boxWidth: 0, inkLeft: 0, inkRight: 0, renderedHeight: 0)
            let nameMaxH = max(height - subMeasure.renderedHeight, 0)
            let nameMeasure = GridCardTextMeasurer.measure(name, font: scaledNameFont, lineHeight: scaledNameLineHeight,
                                                             maxWidth: width, maxLines: spec.name.maxLines, align: nameAlign,
                                                             maxHeight: nameMaxH)

            let tops = GridCardTextLayout.tops(height: height, nameHeight: nameMeasure.renderedHeight,
                                                subHeight: subMeasure.renderedHeight,
                                                nameY: spec.name.y, subY: hasSub ? spec.sub.y : 1)
            let nameLeft = GridCardTextLayout.left(width: width, boxWidth: nameMeasure.boxWidth,
                                                    inkLeft: nameMeasure.inkLeft, inkRight: nameMeasure.inkRight, x: spec.name.x)
            let subLeft = GridCardTextLayout.left(width: width, boxWidth: subMeasure.boxWidth,
                                                   inkLeft: subMeasure.inkLeft, inkRight: subMeasure.inkRight, x: spec.sub.x)

            ZStack(alignment: .topLeading) {
                if nameMeasure.lineCount > 0 {
                    Text(name)
                        .font(Font(scaledNameFont))
                        .foregroundColor(color)
                        .strikethrough(strikethrough)
                        .multilineTextAlignment(nameAlign)
                        .lineLimit(spec.name.maxLines)
                        .frame(width: nameMeasure.boxWidth, height: nameMeasure.renderedHeight,
                               alignment: frameAlignment(nameAlign))
                        .offset(x: nameLeft, y: tops.name)
                }
                if hasSub, subMeasure.lineCount > 0 {
                    Text(sub)
                        .font(Font(scaledSubFont))
                        .foregroundColor(subColor ?? color.opacity(SleepyTheme.Alpha.highContent))
                        .strikethrough(strikethrough)
                        .multilineTextAlignment(subAlign)
                        .lineLimit(spec.sub.maxLines)
                        .frame(width: subMeasure.boxWidth, height: subMeasure.renderedHeight,
                               alignment: frameAlignment(subAlign))
                        .offset(x: subLeft, y: tops.sub)
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
        }
    }

    private func frameAlignment(_ a: TextAlignment) -> Alignment {
        switch a {
        case .leading: return .topLeading
        case .trailing: return .topTrailing
        case .center: return .top
        }
    }
}
