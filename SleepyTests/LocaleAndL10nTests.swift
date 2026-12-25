// LocaleAndL10nTests.swift — 语言切换即时生效(Activity.recreate 等价链)
// 覆盖: applyLanguage 广播 L10n.didChangeNotification + L10n 读 LocaleHelper.currentBundle
// (切换后立即取到新语言值, 而非 Bundle.main 固定语言) + applyLanguage 持久化 AppPrefs。

import XCTest
@testable import Sleepy

final class LocaleAndL10nTests: XCTestCase {

    override func setUp() {
        super.setUp()
        // 每用例从已知状态出发(AppPrefs 为进程级单例, 测试间串扰需显式复位)
        AppPrefs.shared.setLanguage("zh-CN")
    }

    override func tearDown() {
        AppPrefs.shared.setLanguage("zh-CN")
        super.tearDown()
    }

    /// 审计回归: school_location_city 曾只在 en/es 的 stringsdict 里, zh-Hans/zh-Hant/ja 直接显示键名。
    func testSchoolLocationCityResolvesInEveryLanguage() {
        for lang in ["zh-CN", "zh-TW", "en", "ja", "es"] {
            LocaleHelper.applyLanguage(lang)
            let text = L10n.plural("school_location_city", 3, "Harbin", 3)
            XCTAssertFalse(text.contains("school_location_city"), "语言 \(lang): \(text)")
            XCTAssertTrue(text.contains("Harbin"), "语言 \(lang): \(text)")
            XCTAssertTrue(text.contains("3"), "语言 \(lang): \(text)")
        }
    }

    /// 审计回归: 导入流程里原先写死的中文提示须在五种语言中都有词条。
    func testImportHintKeysExistInEveryLanguage() {
        let keys = ["jw_custom_school_name", "jw_school_match_count", "jw_diag_no_capture",
                    "jw_diag_no_school", "jw_capture_context_changed",
                    "jw_capture_grid_not_loading", "jw_capture_grid_empty"]
        for lang in ["zh-CN", "zh-TW", "en", "ja", "es"] {
            LocaleHelper.applyLanguage(lang)
            for key in keys {
                XCTAssertNotEqual(L10n.t(key), key, "语言 \(lang)")
            }
        }
    }

    /// 审计回归: 导入诊断提示曾在其他语言里照抄简体中文。
    func testImportDiagnosticsAreTranslatedInEveryLanguage() {
        let keys = ["campus_vpn_hint", "empty_semester", "header_no_node", "image_cells", "no_container",
                    "qz_vpn_hint", "session_expired", "unknown_empty", "wrong_protocol"].map { "jw_diag_" + $0 }
            + ["import_three_layers_dropped", "import_three_layers_kept"]
        LocaleHelper.applyLanguage("zh-CN")
        let simplified = keys.map { L10n.t($0) }
        for lang in ["zh-TW", "en", "ja", "es"] {
            LocaleHelper.applyLanguage(lang)
            for (key, source) in zip(keys, simplified) {
                XCTAssertNotEqual(L10n.t(key), source, "语言 \(lang): \(key)")
            }
        }
    }

    /// 审计回归: 导出物写在临时目录后走分享面板, 文案不得声称已存到 Download 目录。
    func testExportMessagesDoNotClaimDownloadDirectory() {
        for lang in ["zh-CN", "zh-TW", "en", "ja", "es"] {
            LocaleHelper.applyLanguage(lang)
            for key in ["jw_diag_export_saved", "export_saved_to"] {
                let text = L10n.format(key, "a.zip")
                XCTAssertFalse(text.contains("Download"), "语言 \(lang): \(text)")
                XCTAssertTrue(text.contains("a.zip"), "语言 \(lang): \(text)")
            }
            XCTAssertFalse(L10n.t("jw_diag_stage_save_share").contains("Download"), "语言 \(lang)")
        }
    }

    func testApplyLanguagePostsDidChangeNotification() {
        let exp = expectation(forNotification: L10n.didChangeNotification, object: nil)
        LocaleHelper.applyLanguage("en")
        wait(for: [exp], timeout: 2)
    }

    func testApplyLanguagePersistsToPrefs() {
        LocaleHelper.applyLanguage("ja")
        XCTAssertEqual(AppPrefs.shared.getLanguage(), "ja")
    }

    func testL10nReadsCurrentLanguageImmediately() {
        // 切 en 后 L10n 立即取英文值(修复前: 固定 Bundle.main, 切换不生效)
        LocaleHelper.applyLanguage("en")
        XCTAssertEqual(L10n.t("settings_language"), "Language")
        LocaleHelper.applyLanguage("zh-CN")
        XCTAssertEqual(L10n.t("settings_language"), "语言 / Language")
    }

    func testL10nFormatUsesCurrentLanguage() {
        LocaleHelper.applyLanguage("en")
        XCTAssertEqual(L10n.format("course_count_format", 2), "2 courses")
        LocaleHelper.applyLanguage("zh-CN")
        XCTAssertEqual(L10n.format("course_count_format", 2), "2 门")
    }

    func testCourseCountFormatMatchesOriginalBaseline() {
        // ← strings.xml: %1$d 门 / %1$d courses(5 语言对照)
        let cases: [(String, Int, String)] = [
            ("zh-CN", 1, "1 门"), ("zh-TW", 1, "1 門"),
            ("en", 1, "1 courses"), ("ja", 1, "1 コマ"), ("es", 1, "1 cursos"),
        ]
        for (lang, n, expected) in cases {
            LocaleHelper.applyLanguage(lang)
            XCTAssertEqual(L10n.format("course_count_format", n), expected, "语言 \(lang)")
        }
        LocaleHelper.applyLanguage("zh-CN")
    }

    func testFormatExampleDecodesOnlyTheAndroidResourceEscapeLayer() {
        XCTAssertEqual(ImportFormatKey.decodeAndroidResourceEscapes(#"line\ncolumn\t\\n\q\\"#),
                       "line\ncolumn\t\\n\\q\\")
        XCTAssertEqual(ImportFormatKey.decodeAndroidResourceEscapes("trailing\\"), "trailing\\")
        XCTAssertEqual(ImportFormatKey.decodeAndroidResourceEscapes("already\nexpanded\ttext"),
                       "already\nexpanded\ttext")
    }

    func testLocalizedIcsExamplesPreserveDescriptionEscapesAndParseTeacher() throws {
        let cases = [("zh-CN", "张三"), ("zh-TW", "張三"),
                     ("en", "John"), ("ja", "John"), ("es", "Juan")]
        for (language, teacher) in cases {
            LocaleHelper.applyLanguage(language)
            // Exercise the same localized value consumed by FormatDetailDialog.
            let example = ImportFormatKey.ics.exampleText
            XCTAssertEqual(example.filter { $0 == "\n" }.count, 9, language)
            XCTAssertEqual(example.components(separatedBy: #"\n"#).count - 1, 2, language)
            XCTAssertFalse(example.contains("\\\n"), "A resource escape must not become a backslash plus LF: \(language)")
            let description = try XCTUnwrap(example.components(separatedBy: "\n")
                .first { $0.hasPrefix("DESCRIPTION:") }, language)
            XCTAssertEqual(description.components(separatedBy: #"\n"#).count, 3, language)

            let parsed = try ScheduleParser.parse(example, defaultTableId: 1).get()
            XCTAssertEqual(parsed.courses.count, 1, language)
            let course = try XCTUnwrap(parsed.courses.first, language)
            XCTAssertEqual(course.room, "A101", language)
            XCTAssertEqual(course.teacher, teacher, "The production parser must retain the DESCRIPTION teacher: \(language)")
        }
    }

    func testLocalizedWakeUpShareExamplesPreservePercentEncodingAndLineBreaks() {
        for language in ["zh-CN", "zh-TW", "en", "ja", "es"] {
            LocaleHelper.applyLanguage(language)
            let example = ImportFormatKey.wakeupShare.exampleText
            XCTAssertEqual(example.filter { $0 == "\n" }.count, 2, language)
            XCTAssertTrue(example.contains("%5B%7B%22name%22"), language)
            XCTAssertFalse(example.contains("%%5B"), language)
            XCTAssertFalse(example.contains("\\\n"), language)
        }
    }
}
