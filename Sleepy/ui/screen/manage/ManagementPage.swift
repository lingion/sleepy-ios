// ManagementPage.swift — ← ui/screen/manage/ManagementPage.kt
// 课表管理页：摘要编辑、独立全部课表入口和四个管理操作。

import SwiftUI

struct ManagementPage: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.localNavExtraBottomPadding) private var navExtra
    @ObservedObject var viewModel: ScheduleViewModel
    let onImportRequested: () -> Void
    let onAddCourses: () -> Void
    let onEditCurrentTable: () -> Void
    let onExportRequested: () -> Void
    let onOpenAllTables: () -> Void
    let onOpenPeriodTables: () -> Void

    var body: some View {
        let state = viewModel.state
        let table = state.currentTable
        ScrollView {
            VStack(spacing: SettingsLayout.sectionGap) {
                MainTabTitle(text: L10n.format("manage_title"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("manage_page_title")

                HStack(alignment: .top, spacing: 0) {
                    Button(action: onEditCurrentTable) {
                        VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                            Text(L10n.format("manage_current_table"))
                                .font(SleepyTypography.labelMedium)
                                .foregroundColor(colors.primary)
                            Text(table?.name ?? L10n.format("manage_no_table"))
                                .font(SettingsLayout.contentNameStyle)
                                .foregroundColor(colors.onSurface)
                            Text(table.map { L10n.format("table_info", $0.startDate, state.currentWeek, state.courses.count) }
                                 ?? L10n.format("manage_no_table_hint"))
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.onSurfaceVariant)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SleepyButtonStyle())
                    .disabled(table == nil)
                    .accessibilityIdentifier("manage_edit_current")
                    Button(action: onOpenAllTables) {
                        Text(L10n.format("manage_view_all_tables"))
                            .font(SleepyTypography.labelMedium)
                            .foregroundColor(colors.onSurfaceVariant)
                            .padding(.horizontal, style == .classic ? 12 : 0)
                            .frame(minWidth: style == .classic ? 58 : nil,
                                   minHeight: style == .classic ? 48 : nil)
                    }
                    .sleepyPlatformButtonStyle()
                    .tint(colors.onSurfaceVariant)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("manage_all_tables")
                    // Android's TextButton is positioned independently of
                    // the summary column's sixteen-point content padding.
                    .padding(.top, 4)
                    .padding(.trailing, 8)
                }
                .background(colors.surfaceContainer)
                .cornerRadius(SleepyShapes.large)

                VStack(spacing: 12) {
                    ManageCard(id: "manage_import", icon: "square.and.arrow.up",
                               title: L10n.format("manage_add_table"),
                               subtitle: L10n.format("manage_add_table_sub")) {
                        onImportRequested()
                    }
                    ManageCard(id: "manage_add_course", icon: "plus",
                               title: L10n.format("manage_manual_add"),
                               subtitle: L10n.format("manage_manual_add_sub"),
                               onClick: onAddCourses)
                    ManageCard(id: "manage_period_tables", icon: "clock",
                               title: L10n.format("manage_period_tables"),
                               subtitle: L10n.format("manage_period_tables_sub"),
                               onClick: onOpenPeriodTables)
                    ManageCard(id: "manage_export", icon: "square.and.arrow.up.on.square",
                               title: L10n.format("manage_export"),
                               subtitle: L10n.format("manage_export_sub"),
                               onClick: onExportRequested)
                }
            }
            .padding(16)
            // 悬浮底栏额外余量(→ 原版本 LocalNavExtraBottomPadding): 镜像原实现
            //   padding(bottom = 16.dp + navExtra) 让列表最后一行不被悬浮药丸遮住。
            .padding(.bottom, navExtra)
        }
        .background(colors.background)
    }

}

// ← ManageCard
private struct ManageCard: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let id: String
    let icon: String
    let title: String
    let subtitle: String
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: SettingsLayout.controlGap) {
                // 图标盒与「我的」页设置行同款: 经典风格 36 点色块, 玻璃风格只画图标。
                if uiStyle == .classic {
                    cardIcon(size: 20)
                        .foregroundColor(colors.onPrimaryContainer)
                        .frame(width: 36, height: 36)
                        .background(colors.primaryContainer)
                        .cornerRadius(SleepyShapes.medium)
                } else {
                    cardIcon(size: 22)
                        .foregroundColor(colors.primary)
                }
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(title)
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurface)
                    Text(subtitle)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AndroidMaterialIcon(name: .chevronRight, size: 20)
                    .foregroundColor(colors.onSurfaceVariant.opacity(SleepyTheme.Alpha.inactive))
            }
            .padding(.horizontal, SettingsLayout.cardInset)
            .padding(.vertical, SettingsLayout.rowInset)
            .frame(minHeight: SettingsLayout.minRowHeight)
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier(id)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
    }

    @ViewBuilder
    private func cardIcon(size: CGFloat) -> some View {
        if id == "manage_add_course" {
            AndroidMaterialIcon(name: .add, size: size)
        } else if id == "manage_import" {
            AndroidSettingsIcon(name: .fileUpload, size: size)
        } else if id == "manage_period_tables" {
            AndroidSettingsIcon(name: .schedule, size: size)
        } else if id == "manage_export" {
            AndroidSettingsIcon(name: .share, size: size)
        } else {
            Image(systemName: icon).font(.system(size: size))
        }
    }
}
