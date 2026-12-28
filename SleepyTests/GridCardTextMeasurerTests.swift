// GridCardTextMeasurerTests.swift
// 覆盖 GridCardTextMeasurer 的换行测量与渲染高度一致性。
//
// 回归背景: 换行决策若按字体自然行高(10pt 字体约 11.9pt)塞进更多行, 而渲染高度按
// 行数 × 自定义行高(13pt)计算, 结果会比可用高度还高, 文字溢出卡片 —
// 例如可用高度 60pt 按自然行高能塞进 5 行, 5×13=65pt 超出 60pt。
// 本文件锁定修复后的行为: 换行决策与渲染高度必须用同一个行高。

import UIKit
import XCTest
@testable import Sleepy

final class GridCardTextMeasurerTests: XCTestCase {
    private let font = UIFont.systemFont(ofSize: 10)
    private let lineHeight: CGFloat = 13 // 明显大于该字体的自然行高, 复现 bug 的关键取值
    private let longText = Array(repeating: "字", count: 60).joined(separator: " ")

    func testRenderedHeightNeverExceedsAvailableHeightAcrossSweep() {
        for maxHeight in stride(from: CGFloat(14), through: 120, by: 7) {
            for maxLines in [1, 2, 3, 6, 10] {
                let m = GridCardTextMeasurer.measure(longText, font: font, lineHeight: lineHeight,
                                                      maxWidth: 80, maxLines: maxLines, align: .center,
                                                      maxHeight: maxHeight)
                XCTAssertLessThanOrEqual(m.renderedHeight, maxHeight,
                    "maxHeight=\(maxHeight) maxLines=\(maxLines) lineCount=\(m.lineCount)")
                XCTAssertLessThanOrEqual(m.lineCount, maxLines)
                XCTAssertEqual(m.renderedHeight, CGFloat(m.lineCount) * lineHeight, accuracy: 0.001)
            }
        }
    }

    func testFiveLinesNoLongerFitIntoSixtyPointsAtThirteenPointLineHeight() {
        // 修复前: 60pt 按自然行高(~11.9pt)能塞进 5 行, 但 5×13=65pt 超出 60pt, 文字溢出。
        // 修复后: 必须按 13pt 的行高换行, 60pt 只能放 4 行 (4×13=52pt)。
        let m = GridCardTextMeasurer.measure(longText, font: font, lineHeight: lineHeight,
                                              maxWidth: 80, maxLines: 10, align: .center, maxHeight: 60)
        XCTAssertEqual(m.lineCount, 4)
        XCTAssertEqual(m.renderedHeight, 52)
    }

    func testOneLineStillRendersWhenAvailableHeightIsLessThanOneLine() {
        // 一行都装不下时(可用高度 < lineHeight)仍画出这一行(可能溢出), 不收缩成零行,
        // 与安卓 Compose maxLines>=1 时至少画出一行的行为一致。
        let m = GridCardTextMeasurer.measure("时间管理学", font: font, lineHeight: lineHeight,
                                              maxWidth: 80, maxLines: 6, align: .center, maxHeight: 4)
        XCTAssertEqual(m.lineCount, 1)
        XCTAssertEqual(m.renderedHeight, lineHeight)
    }

    func testZeroAvailableHeightRendersNothing() {
        let m = GridCardTextMeasurer.measure("时间管理学", font: font, lineHeight: lineHeight,
                                              maxWidth: 80, maxLines: 6, align: .center, maxHeight: 0)
        XCTAssertEqual(m.lineCount, 0)
        XCTAssertEqual(m.renderedHeight, 0)
        XCTAssertEqual(m.boxWidth, 0)
    }

    func testNegativeAvailableHeightRendersNothing() {
        let m = GridCardTextMeasurer.measure("时间管理学", font: font, lineHeight: lineHeight,
                                              maxWidth: 80, maxLines: 6, align: .center, maxHeight: -5)
        XCTAssertEqual(m.lineCount, 0)
    }

    func testNameAndSubDoNotOverlapOrOverflowUsingRealMeasurement() {
        // 用真实测量(而非凑数的高度)驱动 tops(), 确认两段文字在卡片高度内互不重叠、不超界。
        let height: CGFloat = 70
        let subMaxH = GridCardTextLayout.subMaxHeight(height: height, maxLines: 6,
                                                        nameLineHeight: lineHeight, subLineHeight: lineHeight)
        let subMeasure = GridCardTextMeasurer.measure("教室 A304", font: font, lineHeight: lineHeight,
                                                        maxWidth: 80, maxLines: 6, align: .center, maxHeight: subMaxH)
        let nameMaxH = max(height - subMeasure.renderedHeight, 0)
        let nameMeasure = GridCardTextMeasurer.measure(longText, font: font, lineHeight: lineHeight,
                                                         maxWidth: 80, maxLines: 6, align: .center, maxHeight: nameMaxH)
        let tops = GridCardTextLayout.tops(height: height, nameHeight: nameMeasure.renderedHeight,
                                            subHeight: subMeasure.renderedHeight, nameY: 0.5, subY: 1)
        XCTAssertLessThanOrEqual(tops.name + nameMeasure.renderedHeight, height + 0.5)
        XCTAssertLessThanOrEqual(tops.sub + subMeasure.renderedHeight, height + 0.5)
        let overlap = max(0, min(tops.name + nameMeasure.renderedHeight, tops.sub + subMeasure.renderedHeight)
                              - max(tops.name, tops.sub))
        XCTAssertLessThanOrEqual(overlap, 0)
    }

    func testRepeatedCallsWithSameInputReturnEqualResult() {
        let a = GridCardTextMeasurer.measure(longText, font: font, lineHeight: lineHeight,
                                              maxWidth: 80, maxLines: 6, align: .center, maxHeight: 60)
        let b = GridCardTextMeasurer.measure(longText, font: font, lineHeight: lineHeight,
                                              maxWidth: 80, maxLines: 6, align: .center, maxHeight: 60)
        XCTAssertEqual(a, b)
    }
}
