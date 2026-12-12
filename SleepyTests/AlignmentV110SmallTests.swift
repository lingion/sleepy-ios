// AlignmentV110SmallTests.swift — 安卓 v1.1.0 小件对齐 (#521/#523/#525) 源码与文案契约。
// 手法沿用 AddCourseEditTests / UndoCaptureCoverageTests: #filePath 相对定位工程内源文件;
// 真机宿主源文件不在盘时 XCTSkip。行为级金标向量在 GroupColorDraftCommitTests。
// 文案值断言沿用 LocaleAndL10nTests: LocaleHelper.applyLanguage + L10n 走真实资源 bundle。

import XCTest
@testable import Sleepy

final class AlignmentV110SmallTests: XCTestCase {

    private var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SleepyTests/
            .deletingLastPathComponent()   // 工程根
    }

    private func sourceText(_ relativePath: String) throws -> String {
        let url = projectRoot.appendingPathComponent(relativePath)
        guard (try? String(contentsOf: url, encoding: .utf8)) != nil else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 契约测试需在模拟器/主机构建运行: \(url.path)")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static let locales = ["en", "es", "ja", "zh-Hans", "zh-Hant"]

    // ==== #521 组色恢复默认: 保存管线接线与草稿键控 ====

    func testEditSavePathWiresGroupColorPipelineWithGuard() throws {
        let source = try sourceText("Sleepy/ui/screen/edit/AddCourseScreen.swift")
        XCTAssertTrue(source.contains("applyGroupColorPipeline(fixedDrafts"),
                      "保存路径必须经 applyGroupColorPipeline 解算组色 (#521 kt L526-541)")
        // 守卫: 仅编辑且未动组色草稿时才回填旧落库组色
        XCTAssertTrue(source.contains("isEditing && draftGroupColorHex == nil"),
                      "savedFollowColorHex 守卫必须是 isEditing && draftGroupColorHex == nil")
        XCTAssertTrue(source.contains("return applySavedGroupColorToUncoloredRows(")
                      && source.contains("applyGroupColorDraft(drafts, groupColorHex: colorDraft)"),
                      "管线顺序 = 先写草稿组色再补无色跟随行 (kt drafts = applySaved(applyDraft(...)))")
    }

    func testDraftGroupColorIsKeyedPerCourseOnLoad() throws {
        let source = try sourceText("Sleepy/ui/screen/edit/AddCourseScreen.swift")
        let ns = source as NSString
        let loadStart = ns.range(of: "private func loadIfNeeded")
        XCTAssertNotEqual(loadStart.location, NSNotFound)
        let loadBody = ns.substring(with: NSRange(location: loadStart.location,
                                                  length: min(2400, ns.length - loadStart.location)))
        XCTAssertTrue(loadBody.contains("draftGroupColorHex = nil"),
                      "loadIfNeeded 切课程必须清组色草稿 (kt L356 remember(editingCourse?.id))")
        XCTAssertTrue(loadBody.contains("pendingGroupColorHex = nil"),
                      "loadIfNeeded 切课程必须清待确认组色")
    }

    func testResetEntryStagesEmptyDraftThroughSameConfirmation() throws {
        let source = try sourceText("Sleepy/ui/screen/edit/AddCourseScreen.swift")
        XCTAssertTrue(source.contains("onResetGroupColor: { pendingGroupColorHex = \"\" }"),
                      "重置入口必须与改色走同一确认弹窗, 空串即显式恢复自动 (kt L789)")
        XCTAssertTrue(source.contains("hasCustomColorHex(hex) ? hex : L10n.format(\"color_group_auto\")"),
                      "确认弹窗 hex 行必须为非自定义色显示 auto 文案 (#521 kt L613-616)")
    }

    // ==== #523 关于页去版本标题 ====

    func testAboutScreenNoLongerRendersVersionHeading() throws {
        let source = try sourceText("Sleepy/ui/screen/mine/AboutScreen.swift")
        XCTAssertFalse(source.contains("L10n.format(\"about_version\")"),
                       "关于页不得再渲染「版本信息/Version」标题 (AboutUnlockTest 新增断言)")
        XCTAssertTrue(source.contains("about_version_detail"),
                      "版本卡必须保留 about_version_detail 文本")
        // 顺序锚点 (WidgetMiscOrganizationContractTest 变更): detail 在版本卡内、反馈卡之前
        let detail = (source as NSString).range(of: "about_version_detail")
        let feedback = (source as NSString).range(of: "about_feedback\"")
        XCTAssertNotEqual(detail.location, NSNotFound)
        XCTAssertNotEqual(feedback.location, NSNotFound)
        XCTAssertLessThan(detail.location, feedback.location, "版本卡在反馈卡之前")
    }

    func testAboutVersionKeyRemovedFromAllLocalesButDetailKept() throws {
        for locale in Self.locales {
            let strings = try sourceText("Sleepy/resources/\(locale).lproj/Localizable.strings")
            XCTAssertFalse(strings.contains("\"about_version\" ="),
                           "\(locale): about_version 键必须删除 (#523 六语删键)")
            XCTAssertTrue(strings.contains("\"about_version_detail\" ="),
                          "\(locale): about_version_detail 键必须保留")
        }
    }

    // ==== #525 作息表编辑页标题 ====

    func testPeriodTableTitleBranchesOnNavigationParameter() throws {
        let source = try sourceText("Sleepy/ui/screen/mine/PeriodTableEditScreen.swift")
        XCTAssertTrue(source.contains("L10n.t(isNewUnsaved ? \"period_tables_title\" : \"period_table_edit_title\")"),
                      "标题判据必须是导航参数 isNewUnsaved (kt L167), 不是保存后翻 false 的 unsavedNew")
        XCTAssertFalse(source.contains("unsavedNew ? \"period_tables_title\""),
                       "禁用 unsavedNew 状态作标题判据 — 保存后标题会错切")
        // Task 5 顶栏统一后锚点经 SettingsTopBar(titleIdentifier:) 下发, 组件内落到
        // Text(title).accessibilityIdentifier(titleIdentifier) — 锁锚点值与下发链, 不锁挂点写法。
        XCTAssertTrue(source.contains("titleIdentifier: \"period_table_editor_\\(periodTableId)\"")
                      || source.contains("accessibilityIdentifier(\"period_table_editor_\\(periodTableId)\")"),
                      "标题锚点 period_table_editor_<id> 保留(直挂或经 SettingsTopBar titleIdentifier)")
        let topBar = try sourceText("Sleepy/ui/screen/mine/AllTablesScreen.swift")
        XCTAssertTrue(topBar.contains(".accessibilityIdentifier(titleIdentifier)"),
                      "SettingsTopBar 必须把 titleIdentifier 挂到标题 Text 上")
    }

    func testPeriodTableEditTitleValuesMatchAndroidGolden() {
        let previous = AppPrefs.shared.getLanguage()
        defer { LocaleHelper.applyLanguage(previous) }
        let cases: [(String, String)] = [
            ("en", "Edit bell schedule"),
            ("es", "Editar horario de períodos"),
            ("ja", "時程表を編集"),
            ("zh-CN", "编辑作息表"),
            ("zh-TW", "編輯作息表"),
        ]
        for (lang, expected) in cases {
            LocaleHelper.applyLanguage(lang)
            XCTAssertEqual(L10n.t("period_table_edit_title"), expected, "语言 \(lang)")
            // 新建未保存页仍用管理页标题 (PeriodTableCopyNavigationTest: 已有表才显示 Edit bell schedule)
            XCTAssertFalse(L10n.t("period_tables_title").isEmpty, "语言 \(lang)")
        }
    }
}