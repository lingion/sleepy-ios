// TableReminderScreen.swift — ← ui/screen/mine/TableReminderScreen.kt (原版本) 逐行移植
//
// v1.0.62 B3: 每课表提醒开关独立页。原版本 语义 1:1:
//   • 列表 = observeAllTables() (库态即真源, DB authoritative);
//   • 行 = 课表名 + Switch, toggleable 整行可点;
//   • TableReminderViewModel.pending → iOS pendingIds: 每表同一时刻至多一次在飞写入
//     (重复点按「if (id in pending) return」直接吞掉, 行置灰);
//   • 写失败 Toast(table_reminder_save_failed) → iOS 页内 snackbar (AboutScreen 同款
//     .task(id:) 2.5s 自动收);
//   • 副标题随总开关切换 subtitle / master_off 文案 (总开关关着仍可先配各表);
//   • 空库提示 table_reminder_empty。
// 入口: ReminderScreen「课表提醒」行 (本页以 sheet 呈现 — HolidaySettings 同款内嵌链,
// 原版本 侧是 NavHost push 路由 SleepyRoute.TableReminder; iOS overlay 等价 = 根浮层
// 需共享文件新增 OverlayScreen case, 与 widgetManagement/holiday 先例一致走内嵌 sheet,
// 行为等价: 进出带侧滑/下拉手势关闭)。

import SwiftUI
import Combine

struct TableReminderCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.localWakeUpColors) private var colors
    let masterEnabled: Bool
    var onError: ((String) -> Void)? = nil

    @State private var expanded = false
    @State private var tables: [TimeTableEntity] = []
    @State private var pendingIds: Set<Int64> = []
    @State private var tablesCancellable: AnyCancellable? = nil
    private let repo = ScheduleRepository(AppDatabase.getShared())

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(SleepyMotionPolicy(reduceMotion: reduceMotion).fastSpatial) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: SettingsLayout.controlGap) {
                    Text(L10n.format("settings_table_reminder_scope"))
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurface)
                    Spacer()
                    AndroidSettingsIcon(name: .expandMore, size: 20)
                        .foregroundColor(colors.onSurfaceVariant)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.vertical, 12)
                .frame(minHeight: SettingsLayout.minRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(SleepyButtonStyle())
            .accessibilityIdentifier("reminder_table_reminder_entry")

            if expanded {
                TableReminderContent(
                    masterEnabled: masterEnabled,
                    tables: tables,
                    pendingIds: pendingIds,
                    onToggle: { id, enabled in setEnabled(id, enabled) }
                )
                .transition(SleepyMotionPolicy(reduceMotion: reduceMotion).expand)
            }
        }
        .padding(.horizontal, SettingsLayout.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
        .animation(SleepyMotionPolicy(reduceMotion: reduceMotion).fastSpatial, value: expanded)
        .onAppear {
            tablesCancellable = repo.observeAllTables()
                .catch { _ in Just<[TimeTableEntity]>([]) }
                .receive(on: DispatchQueue.main)
                .sink { tables in
                    self.tables = resolveReminderTableScope(tables: tables, selectedTableId: AppPrefs.shared.getCurrentTableId())
                }
        }
        .onDisappear { tablesCancellable = nil }
    }

    private func setEnabled(_ id: Int64, _ enabled: Bool) {
        guard !pendingIds.contains(id) else { return }
        pendingIds.insert(id)
        do {
            try repo.setTableReminderEnabled(id: id, enabled: enabled)
        } catch {
            onError?(L10n.format("table_reminder_save_failed"))
        }
        pendingIds.remove(id)
    }
}

struct TableReminderContent: View {
    @Environment(\.localWakeUpColors) private var colors
    let masterEnabled: Bool
    let tables: [TimeTableEntity]
    let pendingIds: Set<Int64>
    let onToggle: (Int64, Bool) -> Void
    /// nil = 嵌在卡片里: 卡面与左右内距由外层卡片提供, 行不再套一层。
    var rowBackground: Color? = nil
    private var embedded: Bool { rowBackground == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: embedded ? 0 : SettingsLayout.cardGap) {
            Text(L10n.format(masterEnabled ? "table_reminder_subtitle" : "table_reminder_master_off"))
                .font(SettingsLayout.descriptionStyle)
                .foregroundColor(colors.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            if tables.isEmpty {
                Text(L10n.format("table_reminder_empty"))
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                    .padding(.vertical, embedded ? SettingsLayout.rowInset : 0)
            }
            ForEach(tables) { table in
                let enabled = !pendingIds.contains(table.id)
                HStack(spacing: 12) {
                    Text(table.name)
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Toggle("", isOn: Binding(
                        get: { table.reminderEnabled },
                        set: { onToggle(table.id, $0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(SleepyToggleStyle())
                    .tint(colors.primary)
                    .disabled(!enabled)
                }
                .padding(.vertical, SettingsLayout.rowInset)
                .padding(.horizontal, embedded ? 0 : SettingsLayout.cardInset)
                .frame(minHeight: SettingsLayout.minRowHeight)
                .background(rowBackground ?? Color.clear)
                .cornerRadius(embedded ? 0 : SleepyShapes.large)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard enabled else { return }
                    onToggle(table.id, !table.reminderEnabled)
                }
                .opacity(enabled ? 1 : SleepyTheme.Alpha.disabled)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("table_reminder_row_\(table.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TableReminderScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    let onDismiss: () -> Void

    @State private var tables: [TimeTableEntity] = []
    @State private var pendingIds: Set<Int64> = []
    @State private var snackMessage: String? = nil
    @State private var masterEnabled = AppPrefs.shared.isReminderEnabled()
    @State private var topScrolled = false

    private let repo = ScheduleRepository(AppDatabase.getShared())
    @State private var tablesCancellable: AnyCancellable? = nil

    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format("settings_table_reminder_scope"), scrolled: topScrolled, onBack: onDismiss)
            ScrollView {
                TableReminderContent(
                    masterEnabled: masterEnabled,
                    tables: tables,
                    pendingIds: pendingIds,
                    onToggle: { setEnabled($0, $1) },
                    rowBackground: colors.surfaceContainer
                )
                .padding(16)
                .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            }
            .coordinateSpace(name: SettingsTopBarScrollProbe.space)
        }
        .background(colors.background)
        .sleepySnackbar($snackMessage, identifier: "table_reminder_snackbar")
        .onAppear {
            masterEnabled = AppPrefs.shared.isReminderEnabled()
            tablesCancellable = repo.observeAllTables()
                .catch { _ in Just<[TimeTableEntity]>([]) }
                .receive(on: DispatchQueue.main)
                .sink { tables in self.tables = resolveReminderTableScope(tables: tables, selectedTableId: AppPrefs.shared.getCurrentTableId()) }
        }
        .onDisappear { tablesCancellable = nil }
    }

    private func setEnabled(_ id: Int64, _ enabled: Bool) {
        guard !pendingIds.contains(id) else { return }
        pendingIds.insert(id)
        do {
            try repo.setTableReminderEnabled(id: id, enabled: enabled)
        } catch {
            snackMessage = L10n.format("table_reminder_save_failed")
        }
        pendingIds.remove(id)
    }
}

#if compiler(>=5.9)
#Preview {
    TableReminderScreen(onDismiss: {})
}
#endif
