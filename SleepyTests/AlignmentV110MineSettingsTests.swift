// AlignmentV110MineSettingsTests.swift — ← MineSettingsNavigationContractTest.kt (v1.1.0 #519)
// Mine 四分组契约: 8 入口顺序金标 + 分组标题 + 状态摘要映射 + disclosure/图标锚点 +
// StatsCard 度量 + 六键五语文案。行为断言走 MineSettingsSummary(纯映射),
// 结构断言走源码扫描(iOS 无 Compose semantics 树, 沿用 SleepyShareLinkCodecTests 先例)。

import XCTest
import SwiftUI
@testable import Sleepy

final class AlignmentV110MineSettingsTests: XCTestCase {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SleepyTests/
            .deletingLastPathComponent()   // 工程根
    }

    private func source(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 结构契约需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    // MARK: - 摘要映射(← MineScreen.kt L92-115 when 分支逐条)

    func testStartViewSummaryMapping() {
        XCTAssertEqual(MineSettingsSummary.startView("full"), L10n.format("settings_start_view_full"))
        XCTAssertEqual(MineSettingsSummary.startView("today"), L10n.format("tab_today"))
        XCTAssertEqual(MineSettingsSummary.startView("cards"), L10n.format("settings_start_view_cards"))
        // else 分支: 未知值回退网格文案(与安卓 when else 一致)
        XCTAssertEqual(MineSettingsSummary.startView("bogus"), L10n.format("settings_start_view_cards"))
    }

    func testStyleSummaryMapping() {
        XCTAssertEqual(MineSettingsSummary.style(isLiquidGlass: true), L10n.format("dock_theme_liquid_glass"))
        XCTAssertEqual(MineSettingsSummary.style(isLiquidGlass: false), L10n.format("dock_theme_classic"))
    }

    func testReminderSummaryMapping() {
        XCTAssertEqual(MineSettingsSummary.reminder(enabled: true), L10n.format("settings_state_on"))
        XCTAssertEqual(MineSettingsSummary.reminder(enabled: false), L10n.format("settings_state_off"))
    }

    func testLanguageSummaryHardcodedNames() {
        // ← languageSummary 硬编码映射, 不随 UI 语言翻译
        XCTAssertEqual(MineSettingsSummary.language("zh-TW"), "繁體中文")
        XCTAssertEqual(MineSettingsSummary.language("en"), "English")
        XCTAssertEqual(MineSettingsSummary.language("ja"), "日本語")
        XCTAssertEqual(MineSettingsSummary.language("es"), "Español")
        XCTAssertEqual(MineSettingsSummary.language("zh-CN"), "简体中文")
        XCTAssertEqual(MineSettingsSummary.language("fr"), "简体中文")   // else 分支
    }

    func testAboutSummaryVersionAndUpdateBranch() {
        XCTAssertEqual(MineSettingsSummary.about(versionName: "1.0.70", updateAvailable: false), "v1.0.70")
        XCTAssertEqual(MineSettingsSummary.about(versionName: "1.0.70", updateAvailable: true),
                       L10n.format("settings_update_available_short"))
        // 生产真值: iOS 无更新横幅机制, aboutSummary 恒 v<版本名>
        XCTAssertEqual(MineSettingsSummary.about(versionName: VersionUtils.currentVersionName,
                                                 updateAvailable: false),
                       "v\(VersionUtils.currentVersionName)")
    }

    // MARK: - 四分组结构 + 入口顺序金标(← MineSettingsNavigationContractTest titles 金标)

    func testMineEntryOrderGoldenList() throws {
        let text = try source("Sleepy/ui/screen/mine/MineScreen.swift")
        // 金标顺序: appearance → schedule_settings → reminder → holidays → widget → general → backup → about
        let golden = ["mine_appearance", "mine_schedule_settings", "reminder_title", "settings_holidays",
                      "mine_widget", "mine_general", "settings_backup", "about_title"]
        var cursor = text.startIndex
        for key in golden {
            let needle = "L10n.format(\"\(key)\")"
            guard let range = text.range(of: needle, range: cursor..<text.endIndex) else {
                return XCTFail("入口 \(key) 缺失或顺序错位(金标顺序被破坏)")
            }
            cursor = range.upperBound
        }
        // 旧三组与课表管理组必须已撤销(入口由 StatsCard 三直达承担)
        for dead in ["settings_schedule_management", "settings_application", "\"settings_data\"", "mine_period_tables"] {
            XCTAssertFalse(text.contains(dead), "已撤销的分组/行仍在 MineScreen: \(dead)")
        }
        // 四分组标题键齐全, 组4 无标题
        for key in ["settings_group_appearance_display", "settings_group_schedule_reminders", "settings_group_general_data"] {
            XCTAssertTrue(text.contains("titledGroup(\"\(key)\")"), "分组标题缺失: \(key)")
        }
    }

    func testMineStatsCardKeepsThreeDirectEntries() throws {
        let text = try source("Sleepy/ui/screen/mine/MineScreen.swift")
        // 课表管理组撤销后三入口不能丢: StatsCard 三直达
        for id in ["mine_stat_tables", "mine_stat_courses", "mine_stat_period_tables"] {
            XCTAssertTrue(text.contains("accessibilityIdentifier(\"\(id)\")"), "StatsCard 直达缺失: \(id)")
        }
        XCTAssertTrue(text.contains("onOpenTables: onOpenAllTables"))
        XCTAssertTrue(text.contains("onOpenCourses: onOpenCourseList"))
        XCTAssertTrue(text.contains("onOpenPeriodTables: onOpenPeriodTables"))
    }

    func testMineRowModelContract() throws {
        let text = try source("Sleepy/ui/screen/mine/MineScreen.swift")
        // ← SettingsItem: 图标/披露锚点(安卓 testTag mine-entry-icon / settings-disclosure)
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"mine-entry-icon\")"))
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"settings-disclosure\")"))
        // 行模型度量: 图标盒 28(classic 图标 18、圆角 small, 对齐安卓 MineScreen.kt
        // SettingsItem 的 Modifier.size(28.dp).clip(SleepyTheme.shapes.small)、
        // Icon size(18.dp), 由 3669da6 从 36/20/medium 改过来)、行垂直 padding 12、
        // min 高走 SettingsLayout.minRowHeight、
        // 分隔线水平内距走 dividerInset, 首行不画(group 内 HDivider 只出现在行与行之间)
        XCTAssertTrue(text.contains(".frame(width: 28, height: 28)"))
        XCTAssertTrue(text.contains(".padding(.vertical, 12)"))
        XCTAssertTrue(text.contains("minHeight: SettingsLayout.minRowHeight"))
        XCTAssertTrue(text.contains(".padding(.horizontal, SettingsLayout.dividerInset)"))
        // 课表设置行图标 = viewWeek(不再是 dateRange 错配)
        XCTAssertTrue(text.contains("SettingsItem(icon: .viewWeek, label: L10n.format(\"mine_schedule_settings\")"))
        // detail 摘要五条全部接线
        for call in ["MineSettingsSummary.style(", "MineSettingsSummary.startView(", "MineSettingsSummary.reminder(",
                     "MineSettingsSummary.language(", "MineSettingsSummary.about("] {
            XCTAssertTrue(text.contains(call), "摘要未接线: \(call)")
        }
    }

    func testStatsCardMetricContract() throws {
        let text = try source("Sleepy/ui/screen/mine/MineScreen.swift")
        // ← headlineSmall 24 Bold / labelMedium 12 / 值标间距 4 / 卡 vertical 12
        // (对齐安卓 MineScreen.kt StatsCard 的
        // .padding(vertical = SleepyTheme.Spacing.sm, ...), sm = 12.dp;
        // 由 3669da6 从 16 改过来)
        XCTAssertTrue(text.contains(".font(.system(size: 24, weight: .bold))"))
        XCTAssertTrue(text.contains(".font(.system(size: 12, weight: .medium))"))
        XCTAssertTrue(text.contains("VStack(spacing: 4)"))
        XCTAssertTrue(text.contains(".padding(.vertical, 12)"))
        // VDivider 36x1 outlineVariant@hairline
        XCTAssertTrue(text.contains(".frame(width: 1, height: 36)"))
        XCTAssertTrue(text.contains("colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline)"))
        // 页面 item 间距 = sectionGap 24
        XCTAssertTrue(text.contains("VStack(spacing: SettingsLayout.sectionGap)"))
    }

    func testSettingsLayoutV110Tokens() {
        // ← SettingsLayout.kt v1.1.0 token 金标
        XCTAssertEqual(SettingsLayout.pageInset, 16)
        XCTAssertEqual(SettingsLayout.cardInset, 16)
        XCTAssertEqual(SettingsLayout.dividerInset, 16)
        XCTAssertEqual(SettingsLayout.cardGap, 12)
        XCTAssertEqual(SettingsLayout.controlGap, 12)
        XCTAssertEqual(SettingsLayout.sectionGap, 24)
        XCTAssertEqual(SettingsLayout.headerGap, 8)
        XCTAssertEqual(SettingsLayout.descriptionGap, 4)
        XCTAssertEqual(SettingsLayout.minRowHeight, 52)
        XCTAssertEqual(SleepyTheme.Alpha.hairline, 0.3)
        XCTAssertEqual(SleepyTheme.Alpha.inactive, 0.6)
    }

    func testViewWeekIconGeometryRegistered() throws {
        let text = try source("Sleepy/ui/component/AndroidSettingsIcon.swift")
        // Name 枚举为逗号并列 case 行, 锁 viewWeek 成员本身(带边界防前缀误配)
        XCTAssertTrue(text.contains(" viewWeek,") || text.contains("case viewWeek\n"),
                      "viewWeek 未注册进 Name 枚举")
        XCTAssertTrue(text.contains("case .viewWeek: return AndroidSettingsIconGeometry.viewWeek"))
        XCTAssertTrue(text.contains("static let viewWeek = Path"))
    }

    // MARK: - 六键五语文案(settings_core.xml 原值逐字)

    func testMineGroupKeysInAllLocales() throws {
        let expected: [String: [String: String]] = [
            "en": ["settings_group_appearance_display": "Appearance & Display",
                   "settings_group_schedule_reminders": "Reminders & Schedule",
                   "settings_group_general_data": "General & Data",
                   "settings_state_on": "On", "settings_state_off": "Off",
                   "settings_update_available_short": "Update"],
            "zh-Hans": ["settings_group_appearance_display": "外观与显示",
                        "settings_group_schedule_reminders": "提醒与日程",
                        "settings_group_general_data": "通用与数据",
                        "settings_state_on": "已开启", "settings_state_off": "已关闭",
                        "settings_update_available_short": "有新版本"],
            "zh-Hant": ["settings_group_appearance_display": "外觀與顯示",
                        "settings_group_schedule_reminders": "提醒與行程",
                        "settings_group_general_data": "一般與資料",
                        "settings_state_on": "已開啟", "settings_state_off": "已關閉",
                        "settings_update_available_short": "有新版本"],
            "ja": ["settings_group_appearance_display": "外観と表示",
                   "settings_group_schedule_reminders": "リマインダーと予定",
                   "settings_group_general_data": "一般とデータ",
                   "settings_state_on": "オン", "settings_state_off": "オフ",
                   "settings_update_available_short": "更新あり"],
            "es": ["settings_group_appearance_display": "Apariencia y pantalla",
                   "settings_group_schedule_reminders": "Recordatorios y horario",
                   "settings_group_general_data": "General y datos",
                   "settings_state_on": "Activado", "settings_state_off": "Desactivado",
                   "settings_update_available_short": "Actualización"],
        ]
        for (locale, keys) in expected {
            let text = try source("Sleepy/resources/\(locale).lproj/Localizable.strings")
            for (key, value) in keys {
                XCTAssertTrue(text.contains("\"\(key)\" = \"\(value)\";"),
                              "\(locale) 缺失或值不符: \(key) = \(value)")
            }
        }
    }

    // MARK: - 文字层级规则(docs/design/typography-hierarchy.md)

    func testTypographyHierarchyTokens() {
        XCTAssertEqual(SettingsLayout.sectionTitleStyle(liquidGlass: false), Font.system(size: 14, weight: .semibold))
        XCTAssertEqual(SettingsLayout.sectionTitleStyle(liquidGlass: true), Font.system(size: 14, weight: .medium))
        XCTAssertEqual(SettingsLayout.cardTitleStyle, Font.system(size: 14, weight: .semibold))
        XCTAssertEqual(SettingsLayout.contentNameStyle, Font.system(size: 16, weight: .semibold))
        XCTAssertEqual(SettingsLayout.itemStyle, Font.system(size: 14))
        XCTAssertEqual(SettingsLayout.descriptionStyle, Font.system(size: 12))
        XCTAssertEqual(SettingsLayout.pageInset, 16)
        XCTAssertEqual(SettingsLayout.cardInset, 16)
        XCTAssertEqual(SettingsLayout.sectionGap, 24)
        XCTAssertEqual(SettingsLayout.headerGap, 8)
        XCTAssertEqual(SettingsLayout.descriptionGap, 4)
        XCTAssertEqual(SettingsLayout.controlGap, 12)
        XCTAssertEqual(SettingsLayout.rowInset, 12)
        XCTAssertEqual(SettingsLayout.minRowHeight, 52)
    }

    func testChoiceControlFallsBackToRowsWhenLabelsDoNotFit() {
        XCTAssertTrue(SettingsChoiceLayout.fits(labels: ["A", "B", "C"], availableWidth: 320))
        let long = ["Follow the system appearance", "Always use the light appearance",
                    "Always use the dark appearance"]
        XCTAssertFalse(SettingsChoiceLayout.fits(labels: long, availableWidth: 320))
        // 各选项等宽: 只要最长的一项放不下, 整组就改为上下排
        XCTAssertFalse(SettingsChoiceLayout.fits(labels: ["A", "Always use the light appearance"],
                                                 availableWidth: 240))
    }

    func testFlatCardOrderIsTitleDescriptionControl() throws {
        let cards = try source("Sleepy/ui/component/SettingsCards.swift")
        let start = try XCTUnwrap(cards.range(of: "struct SettingsFlatCard<"))
        let end = try XCTUnwrap(cards.range(of: "enum SettingsChoiceLayout"))
        let card = String(cards[start.lowerBound..<end.lowerBound])
        let title = try XCTUnwrap(card.range(of: "Text(title)"))
        let description = try XCTUnwrap(card.range(of: "Text(subtitle)"))
        let control = try XCTUnwrap(card.range(of: "SettingsChoiceControl("))
        XCTAssertLessThan(title.lowerBound, description.lowerBound)
        XCTAssertLessThan(description.lowerBound, control.lowerBound)
        XCTAssertFalse(card.contains("HStack"), "标题与切换栏不得挤在同一行")
    }

    func testMainTabsShareOneTitleComponent() throws {
        for path in ["Sleepy/ui/screen/mine/MineScreen.swift",
                     "Sleepy/ui/screen/manage/ManagementPage.swift",
                     "Sleepy/ui/screen/today/TodayScreen.swift"] {
            XCTAssertTrue(try source(path).contains("MainTabTitle("), "主标签页大标题未用公共组件: \(path)")
        }
    }
}
