import XCTest
@testable import Sleepy

final class UndoDepthPreferencesTests: XCTestCase {
    func testDefaultAndSavedDepthSurvivePreferencesRecreation() throws {
        let suite = "UndoDepthPreferencesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPrefs(defaults: defaults)
        XCTAssertEqual(prefs.getUndoDepth(), 5)
        XCTAssertEqual(AppPrefs.KEY_UNDO_DEPTH, "undo_depth")
        for depth in [0, -1, -7, 1, 5, 999999] {
            prefs.setUndoDepth(depth)
            let reopened = AppPrefs(defaults: defaults)
            XCTAssertEqual(reopened.getUndoDepth(), depth)
            let history = Sleepy.UndoManager(maxDepth: reopened.getUndoDepth())
            XCTAssertEqual(history.maxDepth, depth)
            history.capture(tables: [], courses: [], defaultTableId: 1)
            XCTAssertEqual(history.hasSnapshot, depth != 0)
        }
    }

    func testSignedStoredDepthMapsToThreeNativeModesWithoutChangingTheValue() throws {
        let suite = "UndoDepthModeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPrefs(defaults: defaults)
        for (depth, mode) in [(0, UndoDepthMode.off), (1, .limited), (5, .limited),
                              (999999, .limited), (-1, .unlimited), (-17, .unlimited),
                              (Int.min, .unlimited)] {
            prefs.setUndoDepth(depth)
            XCTAssertEqual(AppPrefs(defaults: defaults).getUndoDepth(), depth)
            XCTAssertEqual(UndoDepthMode(depth: prefs.getUndoDepth()), mode, "depth \(depth)")
        }
        XCTAssertEqual(UndoDepthMode.off.storedDepth, 0)
        XCTAssertEqual(UndoDepthMode.limited.storedDepth, 5)
        XCTAssertEqual(UndoDepthMode.unlimited.storedDepth, -1)
    }

    func testLimitedInputAcceptsOnlyUpToSixDigitsAndPersistsOnlyPositiveIntegers() throws {
        for (text, expected) in [("", nil), ("0", nil), ("00", nil), ("5", 5),
                                 ("000005", 5), ("999999", 999999), ("1000000", nil)] {
            XCTAssertEqual(UndoDepthInput.accepts(text), text.count <= 6 && text.utf8.allSatisfy {
                (48...57).contains($0)
            }, text)
            XCTAssertEqual(UndoDepthInput.value(text), expected, text)
        }
        let suite = "UndoDepthLimitedInputTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPrefs(defaults: defaults)
        prefs.setUndoDepth(7)
        for text in ["", "0", "00", "0.5", "-1", "+5", "1e3", " 5", "5\n", "abc",
                     "1000000", "999999999999999999999999", "５"] {
            if let value = UndoDepthInput.value(text) { prefs.setUndoDepth(value) }
            XCTAssertEqual(prefs.getUndoDepth(), 7, "非法或非正数量不能落库: \(text)")
        }
        if let value = UndoDepthInput.value("12") { prefs.setUndoDepth(value) }
        XCTAssertEqual(prefs.getUndoDepth(), 12)
    }

    /// 防线锁: filterDigits 是撤销深度 UITextField 重同步的过滤真源(等值草稿
    /// 修复引入)。锁三条不变量: 标量级 ASCII 0-9 过滤(Unicode Nd/No、keycap、
    /// 组合簇、全角一律剔除)、过滤后 prefix(6)、输出恒过 accepts。任一破坏
    /// (改回 isNumber/decimalDigits、Character 级过滤、截断前置)即红。
    func testFilterDigitsKeepsAsciiScalarsOnlyAndTruncatesAfterFiltering() {
        for (raw, expected) in [
            ("12abc", "12"),                  // CI 事故原型: 等值草稿追加字母
            ("12-abc", "12"),
            ("121.5", "1215"),
            ("1.5", "15"),
            ("-abc", ""),
            ("1000000", "100000"),            // 7 位截 6, 截断作用于过滤后
            ("12345678", "123456"),
            ("1a2b3c4d5e6f7", "123456"),      // 过滤与截断顺序: 先滤后截
            ("", ""),
            ("000005", "000005"),
            ("1️⃣", "1"),                     // keycap: 标量级只留 ASCII '1'
            ("12️⃣", "12"),
            ("1\u{0301}2", "12"),             // 组合字素簇: 组合符剔除
            ("５", ""),                        // 全角数字(U+FF15)红侧
            ("٥", ""),                         // 阿拉伯-印度数字 Nd 红侧
        ] {
            let filtered = UndoDepthInput.filterDigits(raw)
            XCTAssertEqual(filtered, expected, "filterDigits(\(raw.debugDescription))")
            XCTAssertTrue(UndoDepthInput.accepts(filtered),
                          "过滤输出必须恒过 accepts: \(filtered.debugDescription)")
            XCTAssertEqual(filtered.count <= 6, true)
            XCTAssertTrue(filtered.utf8.allSatisfy { (48...57).contains($0) })
        }
        // accepts/value 判据一致性: 合法过滤输出中, value 非 nil 当且仅当正整数。
        for text in ["", "0", "00", "000005", "12", "100000", "999999"] {
            let filtered = UndoDepthInput.filterDigits(text)
            XCTAssertEqual(UndoDepthInput.value(filtered),
                           UndoDepthInput.accepts(filtered) ? Int(filtered).flatMap { $0 > 0 ? $0 : nil } : nil,
                           "value 与 accepts 判据分叉: \(text.debugDescription)")
        }
    }
}
