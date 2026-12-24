// AlignmentV110SettingsCleanupTests.swift — ← BackupScreen.kt / GeneralSettingsScreen.kt /
// SleepySubpageScaffold.kt (v1.1.0 #519/#531) 备份两行 + undo 文案 + 子页顶栏契约 +
// 死键清退回归锁。结构断言走源码扫描(沿用 SleepyShareLinkCodecTests 先例)。

import XCTest
@testable import Sleepy

final class AlignmentV110SettingsCleanupTests: XCTestCase {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 结构契约需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    // MARK: - 备份两行(#519 BackupScreen 结构)

    func testBackupRowsUseNewKeysAndKeepAnchors() throws {
        let text = try source("Sleepy/ui/screen/mine/GeneralSettingsScreen.swift")
        // 两行标题换新键, 副题沿用既有 sub 键
        for key in ["settings_backup_create", "settings_backup_restore",
                    "settings_migration_export_sub", "settings_migration_import_sub",
                    "settings_migration_sub"] {
            XCTAssertTrue(text.contains("L10n.format(\"\(key)\")"), "备份行键缺失: \(key)")
        }
        // 已删键不再被引用
        for dead in ["\"settings_migration\"", "\"settings_migration_export\"", "\"settings_migration_import\""] {
            XCTAssertFalse(text.contains(dead), "已删键仍被引用: \(dead)")
        }
        // XCUITest 行锚点保留
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"settings_migration_export_row\")")
                      || text.contains("identifier: \"settings_migration_export_row\""))
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"settings_migration_import_row\")")
                      || text.contains("identifier: \"settings_migration_import_row\""))
        // busy 行内容半透明语义保留
        XCTAssertTrue(text.contains(".opacity(busy ? SleepyTheme.Alpha.disabled : 1)"))
    }

    // MARK: - undo 编辑卡文案入 strings(撤内联英文兜底)

    func testUndoRowUsesSharedStringsNotInlineFallbacks() throws {
        let text = try source("Sleepy/ui/screen/mine/GeneralSettingsScreen.swift")
        XCTAssertFalse(text.contains("defaultValue:"), "undo 行仍有内联英文兜底")
        XCTAssertFalse(text.contains("func localized("), "本地兜底函数未撤")
        for key in ["settings_undo_depth", "settings_undo_experiment", "settings_undo_mode",
                    "settings_undo_off", "settings_undo_limited", "settings_undo_unlimited",
                    "settings_undo_depth_label", "settings_undo_count_hint"] {
            XCTAssertTrue(text.contains("L10n.format(\"\(key)\")"), "undo 键未接线: \(key)")
        }
        // 行为契约锚点保留: 0/-1/正数, 6 位数字输入, XCUITest 标识
        XCTAssertTrue(text.contains("case .off: return 0"))
        XCTAssertTrue(text.contains("case .unlimited: return -1"))
        XCTAssertTrue(text.contains("text.count <= 6"))
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"general_undo_depth_field\")"))
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"general_undo_depth_hint\")"))
    }

    func testUndoAndBackupKeysInAllLocales() throws {
        let expected: [String: [String: String]] = [
            "en": ["settings_backup_create": "Create complete backup",
                   "settings_backup_restore": "Restore from backup",
                   "settings_undo_experiment": "Experimental. History is stored in memory and is cleared when the app process stops.",
                   "settings_undo_mode": "History limit", "settings_undo_off": "Off",
                   "settings_undo_limited": "Limited", "settings_undo_unlimited": "Unlimited",
                   "settings_undo_count_hint": "Enter a positive number of steps."],
            "zh-Hans": ["settings_backup_create": "创建完整备份",
                        "settings_backup_restore": "从备份恢复",
                        "settings_undo_experiment": "实验功能。历史仅保存在内存中，应用进程结束后清空。",
                        "settings_undo_mode": "保留方式", "settings_undo_off": "关闭",
                        "settings_undo_limited": "指定步数", "settings_undo_unlimited": "无限",
                        "settings_undo_count_hint": "请输入大于零的保留步数。"],
            "zh-Hant": ["settings_backup_create": "建立完整備份",
                        "settings_backup_restore": "從備份還原",
                        "settings_undo_experiment": "實驗功能。歷史僅保存在記憶體中，應用程式程序結束後清空。",
                        "settings_undo_mode": "保留方式", "settings_undo_off": "關閉",
                        "settings_undo_limited": "指定步數", "settings_undo_unlimited": "無限",
                        "settings_undo_count_hint": "請輸入大於零的保留步數。"],
            "ja": ["settings_backup_create": "完全バックアップを作成",
                   "settings_backup_restore": "バックアップから復元",
                   "settings_undo_experiment": "試験的機能。履歴はメモリ内にのみ保存され、アプリのプロセス終了時に消去されます。",
                   "settings_undo_mode": "履歴の上限", "settings_undo_off": "無効",
                   "settings_undo_limited": "回数指定", "settings_undo_unlimited": "無制限",
                   "settings_undo_count_hint": "保存する回数を正の整数で入力してください。"],
            "es": ["settings_backup_create": "Crear copia completa",
                   "settings_backup_restore": "Restaurar copia de seguridad",
                   "settings_undo_experiment": "Función experimental. El historial se guarda en memoria y se borra al finalizar el proceso de la aplicación.",
                   "settings_undo_mode": "Límite del historial", "settings_undo_off": "Desactivado",
                   "settings_undo_limited": "Limitado", "settings_undo_unlimited": "Ilimitado",
                   "settings_undo_count_hint": "Introduce un número positivo de pasos."],
        ]
        for (locale, keys) in expected {
            let text = try source("Sleepy/resources/\(locale).lproj/Localizable.strings")
            for (key, value) in keys {
                XCTAssertTrue(text.contains("\"\(key)\" = \"\(value)\";"),
                              "\(locale) 缺失或值不符: \(key)")
            }
        }
    }

    // MARK: - #531 死键清退(五语同删, 全仓零引用)

    func testDeadKeysRemovedFromAllLocales() throws {
        let dead = ["settings_schedule_management", "settings_application", "settings_data",
                    "mine_period_tables", "settings_migration", "settings_migration_export",
                    "settings_migration_import"]
        for locale in ["en", "es", "ja", "zh-Hans", "zh-Hant"] {
            let text = try source("Sleepy/resources/\(locale).lproj/Localizable.strings")
            for key in dead {
                XCTAssertFalse(text.contains("\"\(key)\" ="), "\(locale) 死键未清退: \(key)")
            }
        }
    }

    func testDeadCodeRemovedFromGeneralSettings() throws {
        let text = try source("Sleepy/ui/screen/mine/GeneralSettingsScreen.swift")
        XCTAssertFalse(text.contains("struct MajorDivider"), "MajorDivider 死代码未删")
        XCTAssertFalse(text.contains("var vertPunct"), "vertPunct 死状态未删")
        XCTAssertFalse(text.contains("isVertPunctReplace"), "vertPunct 死读取未删")
    }

    // MARK: - 子页顶栏契约(SleepySubpageScaffold 语义)

    func testSettingsTopBarScaffoldContract() throws {
        let text = try source("Sleepy/ui/screen/mine/AllTablesScreen.swift")
        // 容器高 64 / 标题 22 / maxLines 1 + Ellipsis
        XCTAssertTrue(text.contains(".frame(height: 64)"))
        XCTAssertTrue(text.contains(".font(.system(size: 22))"))
        XCTAssertTrue(text.contains(".lineLimit(1)"))
        XCTAssertTrue(text.contains(".truncationMode(.tail)"))
        // 玻璃返回键可视径 44(触控槽 48), classic 48
        XCTAssertTrue(text.contains("uiStyle == .classic ? 48 : 44"))
        XCTAssertTrue(text.contains(".frame(width: 48, height: 48)"))
        // actions 间距 8
        XCTAssertTrue(text.contains("HStack(spacing: SettingsLayout.headerGap)"))
        // 滚动联动容器色 background→surfaceContainer
        XCTAssertTrue(text.contains("scrolled == true ? colors.surfaceContainer : colors.background"))
        // 默认 nil = 既有调用点行为不变
        XCTAssertTrue(text.contains("var scrolled: Bool? = nil"))
        // backIdentifier 可定制(既有页面锚点保留通道)
        XCTAssertTrue(text.contains("var backIdentifier: String = \"topbar_back\""))
        // 滚动探针: 命名坐标系 minY < -0.5 = 已滚动, background 挂载零布局影响
        XCTAssertTrue(text.contains("struct SettingsTopBarScrollProbe: View"))
        XCTAssertTrue(text.contains("geometry.frame(in: .named(space)).minY < -0.5"))
        // 接线锁(Important 复审): 全部非排除 SettingsTopBar 调用页三件套齐 —
        // @State topScrolled + scrolled: 传参 + 内容根探针。排除页(AddCourse)
        // scrolled 缺省 nil 行为不变。
        let wiredPages = [
            "mine/AllTablesScreen", "mine/GeneralSettingsScreen", "mine/AppearanceScreen",
            "mine/ReminderScreen", "mine/HolidaySettingsScreen", "mine/PeriodHeaderSettingsScreen",
            "mine/ScheduleDisplayScreen", "mine/CourseListScreen", "mine/WidgetSettingsScreen",
            "mine/PeriodTablesScreen", "mine/EditTableScreen", "mine/PeriodTableEditScreen",
            "mine/TableReminderScreen", "mine/CustomThemeEditorScreen", "mine/LicenseScreen",
            "imports/WakeUpShareImportSheet", "imports/ImportSheet", "imports/SchoolSelectScreen",
            "today/DailyAgendaScreen",
            "mine/AboutScreen", "mine/ExportScreen", "widget/WidgetManagementScreen",
            "widget/WidgetGalleryScreen", "widget/WidgetEditScreen", "widget/WidgetAddGuideSheet",
        ]
        for page in wiredPages {
            let pageText = try source("Sleepy/ui/screen/\(page).swift")
            XCTAssertTrue(pageText.contains("@State private var topScrolled = false"),
                          "\(page) 缺滚动状态")
            XCTAssertTrue(pageText.contains("scrolled: topScrolled"),
                          "\(page) 顶栏未接滚动联动")
            XCTAssertTrue(pageText.contains(".background(SettingsTopBarScrollProbe(scrolled: $topScrolled"),
                          "\(page) 滚动内容根缺探针")
        }
        // SchoolSelect 复用既有 schoolList 坐标系, 不叠第二个命名空间
        let school = try source("Sleepy/ui/screen/imports/SchoolSelectScreen.swift")
        XCTAssertTrue(school.contains("SettingsTopBarScrollProbe(scrolled: $topScrolled, space: \"schoolList\")"))
    }

    func testPeriodPagesUnifiedOnSettingsTopBar() throws {
        let list = try source("Sleepy/ui/screen/mine/PeriodTablesScreen.swift")
        XCTAssertTrue(list.contains("SettingsTopBar(title: L10n.t(\"period_tables_title\")"))
        XCTAssertTrue(list.contains("titleIdentifier: \"period_tables_screen\""))
        XCTAssertTrue(list.contains("backIdentifier: \"period_tables_back\""))
        let edit = try source("Sleepy/ui/screen/mine/PeriodTableEditScreen.swift")
        XCTAssertTrue(edit.contains("titleIdentifier: \"period_table_editor_\\(periodTableId)\""))
        XCTAssertTrue(edit.contains("accessibilityIdentifier(\"period_table_copy\")"))
        // 新建未保存页标题判据保留(#525: isNewUnsaved 而非 unsavedNew)
        XCTAssertTrue(edit.contains("isNewUnsaved ? \"period_tables_title\" : \"period_table_edit_title\""))
    }

    // MARK: - widget / watch 裁剪资源与主资源取值一致

    func testTrimmedExtensionStringsMatchMainResources() throws {
        for locale in ["zh-Hans", "zh-Hant", "en", "es", "ja"] {
            func table(_ dir: String) throws -> [String: String] {
                let path = "Sleepy/\(dir)/\(locale).lproj/Localizable.strings"
                _ = try source(path)
                let url = repoRoot.appendingPathComponent(path)
                return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String], "无法解析: \(path)")
            }
            let main = try table("resources")
            for (key, value) in try table("resources-ext") {
                XCTAssertEqual(value, main[key], "\(locale) 的 \(key) 与主资源不一致, 需重新生成 resources-ext")
            }
        }
    }
}
