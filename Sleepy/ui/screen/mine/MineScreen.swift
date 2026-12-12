// MineScreen.swift — ← ui/screen/mine/MineScreen.kt (v1.1.0 #519)
// 我的页: 标题 + 数据统计卡(课表/课程/作息表三直达) + 四分组设置导航。
// v1.1.0 对齐: 三组扁平列表改四分组(外观与显示/提醒与日程/通用与数据/无标题关于组),
//   行带状态摘要 detail + disclosure chevron;「课表管理」组撤销,
//   所有课表/课程清单/作息表入口由 StatsCard 三直达承担(入口不丢)。

import SwiftUI

struct MineScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.localNavExtraBottomPadding) private var navExtra
    @ObservedObject var viewModel: ScheduleViewModel
    var onOpenAllTables: () -> Void = {}
    var onOpenCourseList: () -> Void = {}
    var onOpenPeriodTables: () -> Void = {}
    var onOpenScheduleDisplay: () -> Void = {}
    var onOpenAppearance: () -> Void = {}
    var onOpenGeneral: () -> Void = {}
    var onOpenReminder: () -> Void = {}
    var onOpenAbout: () -> Void = {}

    // Complete settings pages share the app's native navigation stack.
    @SleepyNavigationState private var showWidgetSettings = false
    @SleepyNavigationState private var settingsSheet: SettingsSheet? = nil
    private enum SettingsSheet: String, Identifiable {
        case holiday, backup
        var id: String { rawValue }
    }

    var body: some View {
        let state = viewModel.state
        ScrollView {
            // ← v1.1.0 LazyColumn item 间距 sectionGap=24(头部/StatsCard/各分组同距)
            VStack(spacing: SettingsLayout.sectionGap) {
                // Header: "我的" + 副标题
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.format("tab_mine"))
                        // ← Material 3 headlineMedium = 28sp (MineScreen.kt)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(colors.onBackground)
                    Text(L10n.format("mine_subtitle"))
                        .font(.system(size: 14))
                        .foregroundColor(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // 数据统计卡 — ← 原版本 StatsCard(onOpenTables/onOpenCourses 可点)
                StatsCard(tableCount: state.tables.count,
                          // 与 CourseListScreen 同口径: 同名课程一组, 空名按 groupId 区分
                          courseCount: Set(state.courses.map { $0.courseName.isBlank ? "#\($0.groupId)" : $0.courseName }).count,
                          periodTableCount: viewModel.allPeriodTables.count,
                          onOpenTables: onOpenAllTables,
                          onOpenCourses: onOpenCourseList,
                          onOpenPeriodTables: onOpenPeriodTables)

                // 四分组设置导航 — 抽出子视图(类型推断上限 workaround)
                SettingsNavList(onOpenReminder: onOpenReminder, onOpenScheduleDisplay: onOpenScheduleDisplay,
                                onOpenAppearance: onOpenAppearance,
                                onOpenGeneral: onOpenGeneral, onOpenAbout: onOpenAbout,
                                onOpenWidgetSettings: { showWidgetSettings = true },
                                onOpenHoliday: { settingsSheet = .holiday },
                                onOpenBackup: { settingsSheet = .backup })

                // Widget 归档诊断钩子: UI 测试 runner 无 App Group 权限读
                // widget_archive.log, 由 app 进程(有权限)把日志内容透出到
                // 无障碍 label 供 XCUITest 断言(仅 -SLEEPY_WIDGET_LOG_HOOK 时渲染)。
                if ProcessInfo.processInfo.arguments.contains("-SLEEPY_WIDGET_LOG_HOOK") {
                    Text(Self.widgetArchiveLogText())
                        .font(.system(size: 9))
                        .foregroundColor(colors.onSurfaceVariant)
                        .accessibilityIdentifier("widget_archive_log")
                }
            }
            .padding(16)
            // 悬浮底栏额外余量(→ 原版本 LocalNavExtraBottomPadding): 镜像原实现
            //   padding(bottom = 16.dp + navExtra) 让列表最后一行不被悬浮药丸遮住。
            .padding(.bottom, navExtra)
        }
        .background(colors.background)
        .sleepyNavigationPage(item: $settingsSheet, changes: _settingsSheet.changes, canvas: {
            colors.background.ignoresSafeArea()
        }) { sheet in
            switch sheet {
            case .holiday:
                HolidaySettingsScreen(onDismiss: { settingsSheet = nil },
                                      tableId: viewModel.state.selectedTableId,
                                      refreshTransfer: { viewModel.refreshTransfer() })
            case .backup:
                GeneralSettingsScreen(onDismiss: { settingsSheet = nil }, viewModel: viewModel, section: .backup)
            }
        }
        .sleepyNavigationPage(isPresented: $showWidgetSettings, changes: _showWidgetSettings.changes, canvas: {
            colors.background.ignoresSafeArea()
        }) {
            WidgetSettingsScreen(onDismiss: { showWidgetSettings = false }, viewModel: viewModel)
        }
    }

    /// 读 App Group 内 widget 归档日志(WidgetArchiveLog 的 app 侧读取端;
    /// runner 沙箱读不了 group 容器, 此钩子代读后经 label 暴露给 XCUITest)。
    private static func widgetArchiveLogText() -> String {
        let url = AppGroupResolver.sharedDirectory().appendingPathComponent("widget_archive.log")
        return (try? String(contentsOf: url, encoding: .utf8)) ?? "ARCHIVE_LOG_EMPTY"
    }
}

// ← StatsCard
private struct StatsCard: View {
    @Environment(\.localWakeUpColors) private var colors
    let tableCount: Int
    let courseCount: Int
    let periodTableCount: Int
    var onOpenTables: () -> Void = {}
    var onOpenCourses: () -> Void = {}
    var onOpenPeriodTables: () -> Void = {}

    var body: some View {
        // ← Arrangement.SpaceEvenly: 三项中心均匀分布(1/6, 1/2, 5/6) = 两边靠边中间居中。
        //   等宽 frame → StatItem 各占 1/3 且内容居中, 中心位置与 SpaceEvenly 一致。
        HStack(spacing: 0) {
            Button(action: onOpenTables) {
                StatItem(value: "\(tableCount)", label: L10n.format("mine_stat_tables"),
                         identifier: "mine_stat_tables")
            }
            .buttonStyle(SleepyButtonStyle())
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("mine_stat_tables")
            VDivider()
            Button(action: onOpenCourses) {
                StatItem(value: "\(courseCount)", label: L10n.format("mine_stat_courses"),
                         identifier: "mine_stat_courses")
            }
            .buttonStyle(SleepyButtonStyle())
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("mine_stat_courses")
            VDivider()
            Button(action: onOpenPeriodTables) {
                StatItem(value: "\(periodTableCount)", label: L10n.format("mine_stat_period_tables"),
                         identifier: "mine_stat_period_tables")
            }
            .buttonStyle(SleepyButtonStyle())
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("mine_stat_period_tables")
        }
        .padding(.vertical, 16)   // ← v1.1.0 卡 padding vertical=md 16
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
    }
}

// ← StatItem
private struct StatItem: View {
    @Environment(\.localWakeUpColors) private var colors
    let value: String
    let label: String
    let identifier: String

    var body: some View {
        // ← v1.1.0 值标间距 Spacing.xxs=4
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 24, weight: .bold))   // ← headlineSmall 24 Bold
                .foregroundColor(colors.primary)
                .accessibilityIdentifier("\(identifier)_value")
            Text(label)
                .font(.system(size: 12, weight: .medium)) // ← labelMedium 12
                .foregroundColor(colors.onSurfaceVariant)
                .accessibilityIdentifier("\(identifier)_label")
        }
        // ← 原版本 StatItem 两分支同 padding(horizontal = 12.dp, vertical = 4.dp)
        //   (MineScreen.kt:201-202): 可点/静态均扩大点击区并抬高 StatsCard 约 8pt。
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

// ← SettingsItem (v1.1.0 SettingsListRow 行模型): detail 状态摘要 + disclosure chevron。
//   classic 图标盒 36pt shapes.medium primaryContainer 底 + 20pt 图标;
//   glasmio 语义 = 22pt primary 色图标无盒(按 iOS 既有玻璃策略以 uiStyle 分支适配)。
private struct SettingsItem: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let icon: AndroidSettingsIcon.Name
    let label: String
    let identifier: String       // ← G5: UI 测试稳定锚点
    var detail: String? = nil    // ← SettingsItem detail(状态摘要), nil = 无
    var highlighted: Bool = false // ← 有新版本时标题 primary 高亮(iOS 无更新机制, 现恒 false)
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 16) {
                if uiStyle == .classic {
                    AndroidSettingsIcon(name: icon, size: 20)
                        .foregroundColor(colors.onPrimaryContainer)
                        .frame(width: 36, height: 36)
                        .background(colors.primaryContainer)
                        .cornerRadius(SleepyShapes.medium)
                        .accessibilityIdentifier("mine-entry-icon")
                } else {
                    AndroidSettingsIcon(name: icon, size: 22)
                        .foregroundColor(colors.primary)
                        .accessibilityIdentifier("mine-entry-icon")
                }
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(label)
                        .font(SettingsLayout.itemStyle)   // ← itemStyle 14
                        .foregroundColor(highlighted ? colors.primary : colors.onSurface)
                    if let detail = detail, !detail.isEmpty {
                        Text(detail)
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                }
                Spacer()
                // ← disclosure = KeyboardArrowRight 20pt, secondaryContent@inactive 0.6
                AndroidMaterialIcon(name: .chevronRight, size: 20)
                    .foregroundColor(colors.onSurfaceVariant.opacity(SleepyTheme.Alpha.inactive))
                    .accessibilityIdentifier("settings-disclosure")
            }
            .padding(.horizontal, SettingsLayout.cardInset)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: SettingsLayout.minRowHeight)
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier(identifier)
    }
}

// ← Divider(横/竖) — v1.1.0 SettingsListRow 顶分隔线 padding horizontal=dividerInset 16,
//   色 outlineVariant@hairline 0.3(首行不画, 由 SettingsGroupedList 统一插入)。
private struct HDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
            .frame(height: 1)
            .padding(.horizontal, SettingsLayout.dividerInset)
    }
}

private struct VDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            // ← v1.1.0 separatorColor() = outlineVariant@Alpha.hairline
            .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
            .frame(width: 1, height: 36)
    }
}

// ← v1.1.0 四分组导航 + 状态摘要(MineScreen.kt L92-246)。
//   摘要逻辑与安卓 when 分支逐条对齐; iOS 无更新横幅机制(updateNoticeVisible 恒 false),
//   aboutSummary 恒 "v<版本名>", highlighted 恒 false。
enum MineSettingsSummary {
    static func style(isLiquidGlass: Bool) -> String {
        L10n.format(isLiquidGlass ? "dock_theme_liquid_glass" : "dock_theme_classic")
    }

    static func startView(_ raw: String) -> String {
        switch raw {
        case "full": return L10n.format("settings_start_view_full")
        case "today": return L10n.format("tab_today")
        default: return L10n.format("settings_start_view_cards")
        }
    }

    static func reminder(enabled: Bool) -> String {
        L10n.format(enabled ? "settings_state_on" : "settings_state_off")
    }

    /// ← languageSummary 硬编码语言名映射(不随 UI 语言翻译)
    static func language(_ code: String) -> String {
        switch code {
        case "zh-TW": return "繁體中文"
        case "en": return "English"
        case "ja": return "日本語"
        case "es": return "Español"
        default: return "简体中文"
        }
    }

    static func about(versionName: String, updateAvailable: Bool) -> String {
        updateAvailable ? L10n.format("settings_update_available_short") : "v\(versionName)"
    }
}

private struct SettingsNavList: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let onOpenReminder: () -> Void
    let onOpenScheduleDisplay: () -> Void
    let onOpenAppearance: () -> Void
    let onOpenGeneral: () -> Void
    let onOpenAbout: () -> Void
    let onOpenWidgetSettings: () -> Void
    let onOpenHoliday: () -> Void
    let onOpenBackup: () -> Void

    var body: some View {
        let prefs = AppPrefs.shared
        let updateNoticeVisible = false   // iOS 无更新横幅机制, 对齐 aboutSummary else 分支
        VStack(spacing: SettingsLayout.sectionGap) {
            // 组1 外观与显示
            titledGroup("settings_group_appearance_display") {
                SettingsItem(icon: .palette, label: L10n.format("mine_appearance"),
                             identifier: "mine_appearance",
                             detail: MineSettingsSummary.style(isLiquidGlass: uiStyle == .liquidGlass),
                             onClick: onOpenAppearance)
                HDivider()
                SettingsItem(icon: .viewWeek, label: L10n.format("mine_schedule_settings"),
                             identifier: "mine_schedule_settings",
                             detail: MineSettingsSummary.startView(prefs.getStartView()),
                             onClick: onOpenScheduleDisplay)
            }
            // 组2 提醒与日程
            titledGroup("settings_group_schedule_reminders") {
                SettingsItem(icon: .notifications, label: L10n.format("reminder_title"),
                             identifier: "mine_reminder",
                             detail: MineSettingsSummary.reminder(enabled: prefs.isReminderEnabled()),
                             onClick: onOpenReminder)
                HDivider()
                SettingsItem(icon: .dateRange, label: L10n.format("settings_holidays"),
                             identifier: "mine_holiday", onClick: onOpenHoliday)
                HDivider()
                SettingsItem(icon: .widgets, label: L10n.format("mine_widget"),
                             identifier: "mine_widget", onClick: onOpenWidgetSettings)
            }
            // 组3 通用与数据
            titledGroup("settings_group_general_data") {
                SettingsItem(icon: .tune, label: L10n.format("mine_general"),
                             identifier: "mine_general",
                             detail: MineSettingsSummary.language(prefs.getLanguage()),
                             onClick: onOpenGeneral)
                HDivider()
                SettingsItem(icon: .saveAlt, label: L10n.format("settings_backup"),
                             identifier: "mine_backup", onClick: onOpenBackup)
            }
            // 组4 无标题关于组
            group {
                SettingsItem(icon: .info, label: L10n.format("about_title"),
                             identifier: "mine_about",
                             detail: MineSettingsSummary.about(versionName: VersionUtils.currentVersionName,
                                                             updateAvailable: updateNoticeVisible),
                             highlighted: updateNoticeVisible,
                             onClick: onOpenAbout)
            }
        }
    }

    /// ← SettingsSectionTitle classic(#524): 标题水平 16pt 底部 headerGap 8pt 内距
    private func titledGroup<Content: View>(_ titleKey: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SettingsLayout.headerGap) {
            SectionHeader(title: L10n.format(titleKey))
                .padding(.horizontal, SettingsLayout.cardInset)
            group(content: content)
        }
    }

    /// ← SettingsGroupedList classic: 行间分隔线由 group 显式插入,
    ///   首行不画(= 每组首项 showTopSeparator=false 语义), 组底 large 圆角。
    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .frame(maxWidth: .infinity)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
    }
}
