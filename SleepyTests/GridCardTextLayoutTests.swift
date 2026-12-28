// GridCardTextLayoutTests.swift — ← ui/component/GridCardTextLayoutTest.kt 逐行翻译 (GPL-3.0)
// 网格卡片两段文字的排布纯函数: 副信息收口高、两段顶边、按墨迹定位的左边、行间对齐。

import XCTest
@testable import Sleepy

final class GridCardTextLayoutTests: XCTestCase {

    // MARK: - subMaxHeight

    func testSubMaxHeightUnrestrictedAtOrBelowGuaranteedLines() {
        XCTAssertEqual(GridCardTextLayout.subMaxHeight(height: 100, maxLines: 2, nameLineHeight: 13, subLineHeight: 11), 100)
        XCTAssertEqual(GridCardTextLayout.subMaxHeight(height: 100, maxLines: 1, nameLineHeight: 13, subLineHeight: 11), 100)
    }

    func testSubMaxHeightLeavesOneNameLineWhenLinesGrow() {
        // leavingName = 100 - ceil(13) = 87; guaranteed = ceil(11)*2 = 22; max(87,22) = 87
        XCTAssertEqual(GridCardTextLayout.subMaxHeight(height: 100, maxLines: 6, nameLineHeight: 13, subLineHeight: 11), 87)
    }

    func testSubMaxHeightClampsToAvailableHeightWhenGuaranteedExceedsIt() {
        // leavingName = 5 - 13 = -8; guaranteed = 22; max(-8,22) = 22, clamp to [0,5] = 5
        XCTAssertEqual(GridCardTextLayout.subMaxHeight(height: 5, maxLines: 6, nameLineHeight: 13, subLineHeight: 11), 5)
    }

    // MARK: - tops

    func testTopsCentersNameAboveBottomPinnedSubAtDefaults() {
        // 默认值 nameY=0.5, subY=1: name 在副信息之上的区域居中, sub 贴底。
        let tops = GridCardTextLayout.tops(height: 100, nameHeight: 20, subHeight: 20, nameY: 0.5, subY: 1)
        XCTAssertEqual(tops.name, 30)
        XCTAssertEqual(tops.sub, 80)
        XCTAssertEqual(tops.sub + 20, 100, "副信息贴底")
    }

    func testTopsPlacesSubAboveNameWhenSubYIsSmaller() {
        let tops = GridCardTextLayout.tops(height: 100, nameHeight: 20, subHeight: 20, nameY: 1, subY: 0)
        XCTAssertEqual(tops.sub, 0)
        XCTAssertEqual(tops.name, 80)
        XCTAssertEqual(tops.name + 20, 100, "课程名贴底")
    }

    func testTopsNeverOverlapsOrOverflowsAcrossFullRangeOfPositions() {
        let steps = stride(from: 0.0 as CGFloat, through: 1.0, by: 0.1)
        for nameY in steps {
            for subY in steps {
                let tops = GridCardTextLayout.tops(height: 60, nameHeight: 15, subHeight: 15, nameY: nameY, subY: subY)
                XCTAssertGreaterThanOrEqual(tops.name, 0)
                XCTAssertGreaterThanOrEqual(tops.sub, 0)
                XCTAssertLessThanOrEqual(tops.name + 15, 60.5)
                XCTAssertLessThanOrEqual(tops.sub + 15, 60.5)
                let overlap = max(0, min(tops.name + 15, tops.sub + 15) - max(tops.name, tops.sub))
                XCTAssertLessThanOrEqual(overlap, 0, "nameY=\(nameY) subY=\(subY)")
            }
        }
    }

    // MARK: - left (按墨迹定位)

    func testLeftCentersBoxWhenXIsExactlyMiddle() {
        XCTAssertEqual(GridCardTextLayout.left(width: 100, boxWidth: 40, inkLeft: 0, inkRight: 40, x: 0.5), 30)
    }

    func testLeftFlushLeftWhenInkAlreadyAtLeftEdge() {
        // 多行文字框占满整行宽(100), 实际笔画只有 40 宽且贴左(inkLeft=0)
        XCTAssertEqual(GridCardTextLayout.left(width: 100, boxWidth: 100, inkLeft: 0, inkRight: 40, x: 0), 0)
    }

    func testLeftFlushRightPlacesInkAgainstRightEdge() {
        let left = GridCardTextLayout.left(width: 100, boxWidth: 100, inkLeft: 0, inkRight: 40, x: 1)
        XCTAssertEqual(left, 60)
        XCTAssertEqual(left + 40, 100, "墨迹右缘贴齐卡片右边")
    }

    func testLeftInterpolatesLinearlyBetweenExtremes() {
        let left = GridCardTextLayout.left(width: 100, boxWidth: 100, inkLeft: 0, inkRight: 40, x: 0.1)
        XCTAssertEqual(left, 6, accuracy: 0.001)
    }

    // MARK: - align

    func testAlignLeansLeftBelowQuarter() {
        XCTAssertEqual(GridCardTextLayout.align(0), .leading)
        XCTAssertEqual(GridCardTextLayout.align(0.24), .leading)
    }

    func testAlignLeansRightAboveThreeQuarters() {
        XCTAssertEqual(GridCardTextLayout.align(0.76), .trailing)
        XCTAssertEqual(GridCardTextLayout.align(1), .trailing)
    }

    func testAlignCentersInTheMiddleBandIncludingBoundaries() {
        XCTAssertEqual(GridCardTextLayout.align(0.25), .center)
        XCTAssertEqual(GridCardTextLayout.align(0.5), .center)
        XCTAssertEqual(GridCardTextLayout.align(0.75), .center)
    }
}
