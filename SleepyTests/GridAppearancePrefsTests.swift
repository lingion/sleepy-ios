// GridAppearancePrefsTests.swift — ← util/GridAppearancePrefsTest.kt 逐行翻译 (GPL-3.0)
// 网格卡片文字(课程名/副信息)与左侧节次栏字号/栏宽偏好的往返、越界收口、默认值锁。

import XCTest
@testable import Sleepy

final class GridAppearancePrefsTests: XCTestCase {
    private func freshPrefs() -> (AppPrefs, UserDefaults, String) {
        let suite = "grid-appearance-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (AppPrefs(defaults: defaults), defaults, suite)
    }

    // MARK: - 默认值 = 引入设置前的固定外观

    func testDefaultGridCardTextMatchesPreUpdateAppearance() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        let spec = prefs.getGridCardText()
        XCTAssertEqual(spec.name.scale, 1)
        XCTAssertEqual(spec.name.maxLines, 6)
        XCTAssertEqual(spec.name.x, 0.5)
        XCTAssertEqual(spec.name.y, 0.5)
        XCTAssertEqual(spec.sub.scale, 1)
        XCTAssertEqual(spec.sub.maxLines, 2)
        XCTAssertEqual(spec.sub.x, 0.5)
        XCTAssertEqual(spec.sub.y, 1)
    }

    func testDefaultPeriodHeaderSizeScalesAreOne() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(prefs.getPeriodHeaderFontScale(), 1)
        XCTAssertEqual(prefs.getPeriodHeaderWidthScale(), 1)
    }

    // MARK: - 往返

    func testGridCardTextRoundTripsAcrossReconstruction() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        let written = GridCardTextSpec(
            name: GridTextSpec(scale: 1.3, maxLines: 3, x: 0, y: 0),
            sub: GridTextSpec(scale: 0.8, maxLines: 1, x: 1, y: 0.5))
        prefs.setGridCardText(written)
        let readBack = AppPrefs(defaults: defaults).getGridCardText()
        // 字号以 Float 存储, 读回 CGFloat 有末位误差; 位置取值可被 Float 精确表示。
        XCTAssertEqual(readBack.name.scale, written.name.scale, accuracy: 0.0001)
        XCTAssertEqual(readBack.name.maxLines, written.name.maxLines)
        XCTAssertEqual(readBack.name.x, written.name.x)
        XCTAssertEqual(readBack.name.y, written.name.y)
        XCTAssertEqual(readBack.sub.scale, written.sub.scale, accuracy: 0.0001)
        XCTAssertEqual(readBack.sub.maxLines, written.sub.maxLines)
        XCTAssertEqual(readBack.sub.x, written.sub.x)
        XCTAssertEqual(readBack.sub.y, written.sub.y)
    }

    func testPeriodHeaderSizeScalesRoundTrip() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        prefs.setPeriodHeaderFontScale(1.25)
        prefs.setPeriodHeaderWidthScale(0.85)
        let reread = AppPrefs(defaults: defaults)
        XCTAssertEqual(reread.getPeriodHeaderFontScale(), 1.25, accuracy: 0.001)
        XCTAssertEqual(reread.getPeriodHeaderWidthScale(), 0.85, accuracy: 0.001)
    }

    // MARK: - 越界收口 (范围: 字号 0.7...1.6, 行数名 1...10/副 1...6, 位置 0...1, 节次栏系数 0.7...1.5)

    func testGridCardTextClampsOutOfRangeOnWrite() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        prefs.setGridCardText(GridCardTextSpec(
            name: GridTextSpec(scale: 99, maxLines: 99, x: -5, y: 5),
            sub: GridTextSpec(scale: -1, maxLines: 0, x: 5, y: -5)))
        let spec = prefs.getGridCardText()
        XCTAssertEqual(spec.name.scale, AppPrefs.GRID_CARD_TEXT_SCALE_RANGE.upperBound)
        XCTAssertEqual(spec.name.maxLines, AppPrefs.GRID_NAME_LINES_RANGE.upperBound)
        XCTAssertEqual(spec.name.x, 0)
        XCTAssertEqual(spec.name.y, 1)
        XCTAssertEqual(spec.sub.scale, AppPrefs.GRID_CARD_TEXT_SCALE_RANGE.lowerBound)
        XCTAssertEqual(spec.sub.maxLines, AppPrefs.GRID_SUB_LINES_RANGE.lowerBound)
        XCTAssertEqual(spec.sub.x, 1)
        XCTAssertEqual(spec.sub.y, 0)
    }

    func testPeriodHeaderSizeScalesClampOnWrite() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        prefs.setPeriodHeaderFontScale(99)
        prefs.setPeriodHeaderWidthScale(-1)
        XCTAssertEqual(prefs.getPeriodHeaderFontScale(), AppPrefs.PERIOD_HEADER_SIZE_RANGE.upperBound)
        XCTAssertEqual(prefs.getPeriodHeaderWidthScale(), AppPrefs.PERIOD_HEADER_SIZE_RANGE.lowerBound)
    }

    /// 迁移/旧版本写入了越界值的场景: 读取端同样要收口, 不只是写入端。
    func testGridCardTextClampsOutOfRangeAlreadyStoredValues() {
        let (prefs, defaults, suite) = freshPrefs()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Float(99), forKey: AppPrefs.KEY_GRID_NAME_TEXT_SCALE)
        defaults.set(Int(-3), forKey: AppPrefs.KEY_GRID_NAME_MAX_LINES)
        let spec = prefs.getGridCardText()
        XCTAssertEqual(spec.name.scale, AppPrefs.GRID_CARD_TEXT_SCALE_RANGE.upperBound)
        XCTAssertEqual(spec.name.maxLines, AppPrefs.GRID_NAME_LINES_RANGE.lowerBound)
    }

    // MARK: - 恢复默认: GridCardTextSpec() 即固定默认值

    func testResettingToGridCardTextSpecDefaultsMatchesPreUpdateAppearance() {
        let defaults = GridCardTextSpec()
        XCTAssertEqual(defaults, GridCardTextSpec(name: GridTextSpec(scale: 1, maxLines: 6, x: 0.5, y: 0.5),
                                                   sub: GridTextSpec(scale: 1, maxLines: 2, x: 0.5, y: 1)))
    }
}
