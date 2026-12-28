// GridHeaderColumnTests.swift
// 覆盖真实网格与设置页预览共用的列尺寸入口 periodHeaderColumnSize/gridHeaderColumn
// (PeriodHeaderColumnSizing.swift)。
//
// 安卓侧对应的 GridPreviewSizeTest/PeriodHeaderTextFitTest 整体建立在 Robolectric +
// Compose 语义树之上(读实际渲染出的文字位置/字号), 本仓库没有等价的 SwiftUI 渲染宿主,
// 这两个文件里没有能脱离渲染单独表达的纯计算用例。本文件改用同一批真实几何函数
// (gridHeaderColumn/threeLineColumn/legacyTimeWidthDp, 与真实网格、设置页预览同一入口)
// 直接核验它们的数学契约, 等价覆盖 PeriodHeaderTextFitTest "header_text_is_never_clipped"
// 的意图: 绘制字号与量宽所用字号必须一致, 解出的列宽必须放得下按该字号实际画出的文字。

import XCTest
@testable import Sleepy

final class GridHeaderColumnTests: XCTestCase {
    // 起止时间长短不一, 连字符两侧不等宽; 12 节覆盖最长的节次文字(与安卓测试同一取样)。
    private func makeSlots() -> [TimeSlot] {
        let patterns: [(Int, Int, Int, Int)] = [(8, 0, 8, 45), (9, 55, 10, 40), (10, 50, 11, 35)]
        return (0..<12).map { i in
            let p = patterns[i % 3]
            return TimeSlot(label: "\(i + 1)", startHour: p.0, startMinute: p.1, endHour: p.2, endMinute: p.3,
                             nodeStart: i + 1)
        }
    }

    private struct LayoutCase {
        let layout: String
        let centerTime: Bool
        let hideTime: Bool
        let hanging: CGFloat
    }

    // MARK: - 真实网格在各布局、样式、滑杆极值和系统字号下, 文字都落在解出的列宽内

    func testSolvedColumnWidthAlwaysFitsTheActualDrawnTextAcrossLayoutsStylesAndScales() {
        let slots = makeSlots()
        let envs: [(grid: CGFloat, row: CGFloat, systemFont: CGFloat)] = [
            (1, 1, 1), (1.3, 1, 1.5), (0.7, 0.5, 2),
        ]
        let layouts: [LayoutCase] = [
            LayoutCase(layout: "legacy", centerTime: false, hideTime: false, hanging: 0),
            LayoutCase(layout: "legacy", centerTime: true, hideTime: false, hanging: 0),
            LayoutCase(layout: "legacy", centerTime: false, hideTime: true, hanging: 0),
            LayoutCase(layout: "three_line", centerTime: false, hideTime: false, hanging: -1),
            LayoutCase(layout: "three_line", centerTime: false, hideTime: false, hanging: 0),
            LayoutCase(layout: "three_line", centerTime: false, hideTime: false, hanging: 1),
        ]
        let sizes: [(font: CGFloat, width: CGFloat)] = [
            (1, 1), (1.5, 0.7), (0.7, 1.5), (1.5, 1.5), (0.7, 0.7),
        ]

        for env in envs {
            let scale = env.grid
            let rowHeight = 56 * env.grid * env.row
            let contentHeightDp = gridHeaderContentHeight(
                slots: slots, slotWeights: Array(repeating: 1, count: slots.count),
                rowHeight: rowHeight, scale: scale)
            for layoutCase in layouts {
                for style in ["financial", "roman"] {
                    let showX = style == "financial"
                    for size in sizes {
                        let column = gridHeaderColumn(
                            slots: slots, layout: layoutCase.layout, style: style,
                            hangingUnits: layoutCase.hanging, showX: showX, hideTime: layoutCase.hideTime,
                            centerTime: layoutCase.centerTime, scale: scale, systemFontScale: env.systemFont,
                            contentHeightDp: contentHeightDp, totalWidthDp: 360 * scale,
                            fontScale: size.font, widthScale: size.width)
                        let desc = "env=\(env) layout=\(layoutCase.layout) center=\(layoutCase.centerTime) " +
                            "hide=\(layoutCase.hideTime) hang=\(layoutCase.hanging) style=\(style) size=\(size)"

                        if layoutCase.layout == "three_line" {
                            guard let font = column.font else {
                                XCTFail("\(desc): 三行布局必须返回整列字号")
                                continue
                            }
                            // 用解出的最终字号重新实测整列, 与绘制时的字号同源(threeLineColumn
                            // 正是 CourseTableView/PeriodHeaderCellContent 实际绘制前排布所用的函数)。
                            let placements = threeLineColumn(slots: slots, headerStyle: style, scale: scale,
                                                               font: font, hangingUnits: layoutCase.hanging,
                                                               showX: showX)
                            let drawnWidth = (placements.first?.contentWidth ?? 0) + 2 * periodHeaderCardPadDp * scale
                            XCTAssertLessThanOrEqual(drawnWidth, column.size.width + 1.0, desc)
                        } else {
                            // legacy: 用解出的 textScale 重新实测 dash 轴列宽, 与 PeriodHeaderCellContent
                            // 的 textScale 渲染参数同源。
                            let drawnWidth = legacyTimeWidthDp(
                                slots: slots, headerStyle: style, scale: scale, showX: showX,
                                hideTime: layoutCase.hideTime, centerTime: layoutCase.centerTime,
                                textScale: column.size.textScale, hiddenTimeMinWidth: 0)
                            XCTAssertLessThanOrEqual(drawnWidth, column.size.width + 1.0, desc)
                        }
                        // 安卓 solve() 里 46(MIN_WIDTH_DP) 只是默认列宽下限, 之后还要乘 widthScale;
                        // widthScale < 1 时列宽下限会跟着等比收窄(本例 size.width 即 widthScale)。
                        let widthFloor = size.width >= 1
                            ? PeriodHeaderColumnSizing.minWidthDp * scale
                            : PeriodHeaderColumnSizing.minWidthDp * scale * size.width
                        XCTAssertGreaterThanOrEqual(column.size.width, widthFloor - 0.5, desc)
                        XCTAssertGreaterThan(column.size.textScale, 0, desc)
                    }
                }
            }
        }
    }

    // MARK: - 改变字号或栏宽设置后, 真实网格入口返回的列宽和文字系数随之改变

    func testColumnSizeRespondsToFontScaleAndWidthScaleChanges() {
        let slots = makeSlots()
        for layout in ["legacy", "three_line"] {
            func column(fontScale: CGFloat, widthScale: CGFloat) -> GridHeaderColumn {
                gridHeaderColumn(
                    slots: slots, layout: layout, style: "arabic", hangingUnits: 0, showX: false,
                    hideTime: false, centerTime: false, scale: 1, systemFontScale: 1,
                    contentHeightDp: 100, totalWidthDp: 1000, fontScale: fontScale, widthScale: widthScale)
            }
            let base = column(fontScale: 1, widthScale: 1)
            let biggerFont = column(fontScale: 1.2, widthScale: 1)
            XCTAssertGreaterThan(biggerFont.size.textScale, base.size.textScale,
                                  "\(layout): 放大字号系数后, 解出的文字系数应该跟着变大")

            let biggerWidth = column(fontScale: 1, widthScale: 1.3)
            XCTAssertGreaterThan(biggerWidth.size.width, base.size.width,
                                  "\(layout): 放大栏宽系数后, 解出的列宽应该跟着变大")

            let narrowerWidth = column(fontScale: 1, widthScale: 0.8)
            XCTAssertLessThan(narrowerWidth.size.width, base.size.width,
                               "\(layout): 收窄栏宽系数后, 解出的列宽应该跟着变小")
        }
    }

    // MARK: - 预留宽度不读 centerTime, 始终按连字符轴线几何算(与安卓同一处不传 centerTime 一致)

    func testCenterTimeColumnWidthNeverNarrowerThanDashAxisGeometryAtDefaultScales() {
        let slots = makeSlots()
        let scale: CGFloat = 1
        let contentHeightDp = gridHeaderContentHeight(
            slots: slots, slotWeights: Array(repeating: 1, count: slots.count), rowHeight: 56, scale: scale)
        let column = gridHeaderColumn(
            slots: slots, layout: "legacy", style: "arabic", hangingUnits: 0, showX: false,
            hideTime: false, centerTime: true, scale: scale, systemFontScale: 1,
            contentHeightDp: contentHeightDp, totalWidthDp: 1000, fontScale: 1, widthScale: 1)
        // 按连字符轴线几何量出的宽度(centerTime=false, 即 reservedWidthAt 应该用的那个值)。
        let dashAxisWidth = legacyTimeWidthDp(slots: slots, headerStyle: "arabic", scale: scale, showX: false,
                                               hideTime: false, centerTime: false, textScale: 1, hiddenTimeMinWidth: 0)
        XCTAssertGreaterThanOrEqual(column.size.width, dashAxisWidth - 0.5,
            "时间居中、字号与栏宽都是 1 时, 列宽不该比连字符轴线量出的宽度还窄")
    }

    // MARK: - legacyTimeWidthDp 隐藏时间的缓存不该在不同 hiddenTimeMinWidth 之间串用

    func testHiddenTimeWidthDoesNotLeakAcrossDifferentMinWidthClamps() {
        // 缩放调得很小, 让未套下限的实测宽度明显小于默认 36pt 下限, 下限才有区分度。
        let scale: CGFloat = 0.1

        // 先用 0(不设下限), 再用 36(默认下限) —— 36 的那次不该从缓存里拿回 0 那次未套下限的值。
        let slotsA = [TimeSlot(label: "1", startHour: 8, startMinute: 0, endHour: 8, endMinute: 45, nodeStart: 1)]
        let unclamped = legacyTimeWidthDp(slots: slotsA, headerStyle: "arabic", scale: scale, showX: false,
                                           hideTime: true, centerTime: false, textScale: 1, hiddenTimeMinWidth: 0)
        XCTAssertLessThan(unclamped, 36 * scale,
            "测试前提: 未套下限的实测宽度应明显小于下限, 否则下面的区分度验证不了")
        let clampedAfter = legacyTimeWidthDp(slots: slotsA, headerStyle: "arabic", scale: scale, showX: false,
                                              hideTime: true, centerTime: false, textScale: 1, hiddenTimeMinWidth: 36)
        XCTAssertEqual(clampedAfter, 36 * scale, accuracy: 0.001,
            "先用 hiddenTimeMinWidth=0 再用 36 调用, 不该拿回 0 那次未套下限的旧值")

        // 反过来: 先用 36, 再用 0 —— 0 的那次不该从缓存里拿回 36 那次套过下限的值。
        let slotsB = [TimeSlot(label: "2", startHour: 9, startMinute: 0, endHour: 9, endMinute: 45, nodeStart: 2)]
        let clampedFirst = legacyTimeWidthDp(slots: slotsB, headerStyle: "arabic", scale: scale, showX: false,
                                              hideTime: true, centerTime: false, textScale: 1, hiddenTimeMinWidth: 36)
        XCTAssertEqual(clampedFirst, 36 * scale, accuracy: 0.001)
        let unclampedAfter = legacyTimeWidthDp(slots: slotsB, headerStyle: "arabic", scale: scale, showX: false,
                                                hideTime: true, centerTime: false, textScale: 1, hiddenTimeMinWidth: 0)
        XCTAssertLessThan(unclampedAfter, clampedFirst,
            "先用 36 再用 0 调用, 不该拿回 36 那次套过下限的旧值")
    }
}
