import XCTest
@testable import Sleepy

/// 对齐安卓 #566 ImportConfirmDialog 新增的 ImportNoticeCard: 丢弃行/提示信息
/// 超过各自上限(3/4)时额外报剩余条数(more_unexpanded), 不低于上限时只平铺展示。
/// `ImportNoticeDisplay` 是从弹窗视图里抽出的纯函数, 这里只测截断计算本身。
final class ImportConfirmNoticeTests: XCTestCase {
    func testLinesWithinLimitShowAllWithoutOverflow() {
        let display = ImportNoticeDisplay(lines: ["第1行", "第2行", "第3行"], limit: 3)

        XCTAssertEqual(display.visibleLines, ["第1行", "第2行", "第3行"])
        XCTAssertEqual(display.overflowCount, 0)
    }

    func testLinesExceedingLimitTruncatesAndReportsRemainder() {
        let lines = (1...5).map { "第\($0)行" }
        let display = ImportNoticeDisplay(lines: lines, limit: 3)

        XCTAssertEqual(display.visibleLines, ["第1行", "第2行", "第3行"],
                       "只展示前 limit 行, 与安卓 lines.take(limit) 一致")
        XCTAssertEqual(display.overflowCount, 2, "其余条数 = 总数 - limit, 与安卓 lines.size - limit 一致")
    }

    func testWarningsLimitIsFourMatchingAndroidImportConfirmDialog() {
        let warnings = (1...6).map { "提示\($0)" }
        let display = ImportNoticeDisplay(lines: warnings, limit: 4)

        XCTAssertEqual(display.visibleLines.count, 4)
        XCTAssertEqual(display.overflowCount, 2)
    }

    func testEmptyLinesProduceNoOverflow() {
        let display = ImportNoticeDisplay(lines: [], limit: 3)

        XCTAssertTrue(display.visibleLines.isEmpty)
        XCTAssertEqual(display.overflowCount, 0)
    }
}
