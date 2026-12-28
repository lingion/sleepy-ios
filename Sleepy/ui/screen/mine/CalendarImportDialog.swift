// CalendarImportDialog.swift — ← ui/screen/mine/CalendarImportDialog.kt
// 系统日历导入弹窗 — 目标日历/范围/调休/提醒/早课闹钟 + 预览 + 二次确认 + 增量同步结果。

import SwiftUI

struct CalendarImportDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let table: TimeTableEntity
    let courses: [CourseEntity]
    var periodTable: PeriodTableEntity? = nil
    let onDismiss: () -> Void

    @State private var calendars: [SystemCalendarInfo] = []
    @State private var selectedCalendarId: String = ""
    @State private var range: CalendarImportRange = .NEXT_WEEK
    @State private var transfersEnabled: Bool = AppPrefs.shared.isCalendarApplyTransfers()
    @State private var reminderEnabled: Bool = false
    @State private var reminderMinutes: String = "15"
    @State private var alarmEnabled: Bool = false
    @State private var alarmMinutes: String = "60"
    @State private var calendarMenu: Bool = false
    @State private var preview: CalendarImportPreview?
    @State private var result: CalendarImportResult?
    @State private var managedCount: Int = 0
    @State private var showFinalConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var deleteResultText: String?
    @State private var busy: Bool = false
    @State private var hasTransfers: Bool = false

    private var prefs: AppPrefs { AppPrefs.shared }

    var body: some View {
        CenteredPickerDialog(title: L10n.t("calendar_import_title"), maxContentHeight: 560,
                             onDismiss: onDismiss, footer: AnyView(doneButtons)) {
                // ← 对齐安卓 #574: 组内间距统一改 12(原 10 加一处单独补的 2dp, 现改成均匀 12)。
                VStack(spacing: 12) {
                    if calendars.isEmpty {
                        Text(L10n.t("calendar_no_writable_calendar"))
                            .font(SleepyTypography.bodyMedium)
                            .foregroundColor(colors.onSurfaceVariant)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(colors.surfaceContainer)
                            .cornerRadius(SleepyShapes.medium)
                    } else {
                        Group {
                            targetPicker
                            rangePicker
                            if hasTransfers { transferToggle }
                            reminderToggle
                            if reminderEnabled { reminderField }
                            alarmToggle
                            if alarmEnabled {
                                alarmScope
                                alarmField
                                alarmDisclaimer
                            }
                            previewButton
                        }
                        previewSection
                        resultSection
                        deleteManagedButton
                    }
                    if busy { SleepyLoadingIndicator() }
                }
        }
        .accessibilityIdentifier("calendar_import_dialog")
        .onAppear(perform: loadState)
        .centeredDialog(isPresented: $calendarMenu) { targetCalendarDialog }
        .sleepyConfirmDialog(isPresented: $showFinalConfirm,
                             title: L10n.t("calendar_final_confirm_title"),
                             titleIdentifier: "confirm_calendar_import",
                             message: L10n.format("calendar_final_confirm_body", preview?.rows.count ?? 0),
                             confirmText: L10n.t("calendar_final_import_action"),
                             confirmEnabled: !busy,
                             onConfirm: runImport)
        .sleepyConfirmDialog(isPresented: $showDeleteConfirm,
                             title: L10n.t("calendar_delete_confirm_title"),
                             titleIdentifier: "confirm_calendar_delete",
                             message: L10n.format("calendar_delete_confirm_body", managedCount),
                             confirmText: L10n.t("calendar_delete_action"),
                             destructive: true,
                             confirmEnabled: !busy,
                             onConfirm: runDelete)
    }

    private var targetCalendarDialog: some View {
        CenteredPickerDialog(title: L10n.t("calendar_choose_target"),
                             onDismiss: { calendarMenu = false }) {
            VStack(spacing: 0) {
                ForEach(calendars) { calendar in
                    Button {
                        selectCalendar(calendar.id)
                        calendarMenu = false
                    } label: {
                        HStack(spacing: 0) {
                            MaterialSelectionIndicator(kind: .radio, selected: selectedCalendarId == calendar.id)
                                .frame(width: 48, height: 48)
                            Text("\(calendar.displayName) · \(calendar.accountName)")
                                .font(SleepyTypography.bodyLarge)
                                .foregroundColor(colors.onSurface)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SleepyButtonStyle())
                    .accessibilityAddTraits(selectedCalendarId == calendar.id ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - 段落

    // ← 原版本 SettingsFlatCard(title = calendar_target_label, subtitle = calendar_choose_target):
    //   副标题恒可见; 按钮标签 = 已选日历或占位文案(↔ TextButton 双写)。
    //   options 为空 = 单开关卡, 控件由 content 露出(↔ 原 content 尾槽)。
    private var targetPicker: some View {
        SettingsFlatCard(
            title: L10n.t("calendar_target_label"),
            subtitle: L10n.t("calendar_choose_target"),
            options: [],
            selectedIndex: .constant(0)
        ) {
            if style == .liquidGlass {
                Picker(L10n.t("calendar_choose_target"), selection: Binding(
                    get: { selectedCalendarId }, set: selectCalendar
                )) {
                    ForEach(calendars) { calendar in
                        Text("\(calendar.displayName) · \(calendar.accountName)")
                            .tag(calendar.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(colors.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("calendar_target_picker")
            } else {
                Button {
                    calendarMenu = true
                } label: {
                    HStack {
                        Text(calendars.first(where: { $0.id == selectedCalendarId })
                            .map { "\($0.displayName) · \($0.accountName)" }
                            ?? L10n.t("calendar_choose_target"))
                            .font(SleepyTypography.bodyLarge)
                            .foregroundColor(colors.onSurface)
                        Spacer()
                        AndroidSettingsIcon(name: .expandMore, size: 20)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("calendar_target_picker")
            }
        }
    }

    private var rangePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.t("calendar_range_label"))
                .font(SleepyTypography.labelLarge)
                .foregroundColor(colors.onSurface)
            if style == .liquidGlass {
                Picker(L10n.t("calendar_range_label"), selection: Binding(
                    get: { range }, set: selectRange
                )) {
                    ForEach([CalendarImportRange.NEXT_WEEK, .NEXT_MONTH, .SEMESTER], id: \.self) { candidate in
                        Text(rangeLabel(candidate)).tag(candidate)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(colors.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("calendar_range_picker")
            } else {
                ForEach([CalendarImportRange.NEXT_WEEK, .NEXT_MONTH, .SEMESTER], id: \.self) { candidate in
                    Button { selectRange(candidate) } label: {
                        HStack(spacing: 0) {
                            MaterialSelectionIndicator(kind: .radio, selected: range == candidate)
                                .frame(width: 48, height: 48)
                            Text(rangeLabel(candidate))
                                .font(SleepyTypography.bodyLarge)
                                .foregroundColor(colors.onSurface)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SleepyButtonStyle())
                    .accessibilityIdentifier("calendar_range_\(candidate.rawValue)")
                    .accessibilityAddTraits(range == candidate ? .isSelected : [])
                }
            }
        }
        // ← 对齐安卓 #574: 卡内内距从四边 12 改水平 16/垂直 12。
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.medium)
    }

    private func selectRange(_ candidate: CalendarImportRange) {
        range = candidate
        prefs.setCalendarImportRange(candidate.rawValue)
        preview = nil
    }

    private func rangeLabel(_ r: CalendarImportRange) -> String {
        switch r {
        case .NEXT_WEEK: return L10n.t("calendar_range_week")
        case .NEXT_MONTH: return L10n.t("calendar_range_month")
        case .SEMESTER: return L10n.t("calendar_range_semester")
        }
    }

    private var transferToggle: some View {
        Toggle(L10n.t("calendar_apply_transfers"), isOn: $transfersEnabled)
            .toggleStyle(SleepyToggleStyle(showsLabel: true))
            .tint(colors.primary)
            .onChange(of: transfersEnabled) { v in
                prefs.setCalendarApplyTransfers(v)
                preview = nil
            }
            .padding(12)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.medium)
    }

    private var reminderToggle: some View {
        Toggle(L10n.t("calendar_normal_reminder"), isOn: $reminderEnabled)
            .toggleStyle(SleepyToggleStyle(showsLabel: true))
            .tint(colors.primary)
            .onChange(of: reminderEnabled) { v in
                prefs.setCalendarReminderMinutes(v ? (Int(reminderMinutes) ?? 15) : nil)
                preview = nil
            }
            .padding(12)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.medium)
    }

    private var reminderField: some View {
        HStack {
            FieldTextField(text: $reminderMinutes, label: L10n.t("calendar_minutes_before"), keyboardType: .numberPad)
                .onChange(of: reminderMinutes) { v in
                    let filtered = String(v.filter { $0.isNumber }.prefix(3))
                    if filtered != v { reminderMinutes = filtered }
                    prefs.setCalendarReminderMinutes(Int(filtered) ?? 15)
                    preview = nil
                }
            Text(L10n.t("reminder_before_minutes_unit"))
                .font(SleepyTypography.bodyMedium)
                .foregroundColor(colors.onSurfaceVariant)
        }
    }

    private var alarmToggle: some View {
        Toggle(L10n.t("calendar_first_period_alarm"), isOn: $alarmEnabled)
            .toggleStyle(SleepyToggleStyle(showsLabel: true))
            .tint(colors.primary)
            .onChange(of: alarmEnabled) { v in
                prefs.setCalendarFirstAlarmEnabled(v)
                preview = nil
            }
            .padding(12)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.medium)
    }

    private var alarmScope: some View {
        Text(L10n.t("calendar_first_period_scope"))
            .font(SleepyTypography.bodySmall)
            .foregroundColor(colors.onSurfaceVariant)
    }

    private var alarmField: some View {
        HStack {
            FieldTextField(text: $alarmMinutes, label: L10n.t("calendar_alarm_minutes_before"), keyboardType: .numberPad)
                .onChange(of: alarmMinutes) { v in
                    let filtered = String(v.filter { $0.isNumber }.prefix(3))
                    if filtered != v { alarmMinutes = filtered }
                    prefs.setCalendarFirstAlarmMinutes(Int(filtered) ?? 60)
                    preview = nil
                }
            Text(L10n.t("reminder_before_minutes_unit"))
                .font(SleepyTypography.bodyMedium)
                .foregroundColor(colors.onSurfaceVariant)
        }
    }

    private var alarmDisclaimer: some View {
        Text(L10n.t("calendar_alarm_disclaimer"))
            .font(SleepyTypography.bodySmall)
            .foregroundColor(colors.error)
    }

    private var previewButton: some View {
        SleepyBlockActionButton(title: L10n.t("calendar_preview_action"),
                                enabled: !busy && !selectedCalendarId.isEmpty) {
            runPreview()
        }
    }

    private static let previewDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func marks(for row: CalendarImportPreviewRow) -> String {
        var parts: [String] = []
        if row.transferred { parts.append(L10n.t("calendar_transfer_mark")) }
        if row.firstPeriodAlarm { parts.append(L10n.t("calendar_alarm_mark")) }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var previewSection: some View {
        if let p = preview {
            let confirmButton = Button {
                showFinalConfirm = true
            } label: {
                Text(L10n.t("calendar_confirm_import"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, style == .liquidGlass ? 0 : 8)
            }
            .disabled(p.rows.isEmpty || busy)
            // ← 对齐安卓 #574: 预览卡行距 5 改 4。
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.format("calendar_preview_count", p.rows.count))
                    .font(SleepyTypography.labelLarge)
                    .foregroundColor(colors.onSurface)
                if p.skippedInvalidTime > 0 {
                    Text(L10n.format("calendar_invalid_skipped", p.skippedInvalidTime))
                        .font(SleepyTypography.bodySmall)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                // ← 原版本 p.rows.take(8).forEach 位置迭代。date 可重复(同日多课=常态),
                //   id: \.date 会因重复 id 产生 SwiftUI 未定义行为(丢行/错行更新),
                //   用 enumerated offset 作位置 id。
                ForEach(Array(p.rows.prefix(8).enumerated()), id: \.offset) { _, row in
                    Text("\(Self.previewDateFormatter.string(from: row.date))  \(row.start)–\(row.end)  \(row.courseName)\(Self.marks(for: row))")
                        .font(SleepyTypography.bodySmall)
                        .foregroundColor(colors.onSurface)
                }
                if p.rows.count > 8 {
                    Text(L10n.format("calendar_more_rows", p.rows.count - 8))
                        .font(SleepyTypography.bodySmall)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                Text(L10n.t("calendar_second_confirm_warning"))
                    .font(SleepyTypography.bodySmall)
                    .foregroundColor(colors.error)
                if style == .liquidGlass {
                    confirmButton.sleepyPlatformButtonStyle(prominent: true)
                        .frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    confirmButton.buttonStyle(.bordered)
                }
            }
            // ← 对齐安卓 #574: 预览卡内距从四边 12 改水平 16/垂直 12。
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.medium)
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        if let outcome = result {
            Text(L10n.format("calendar_result_summary",
                             outcome.inserted, outcome.updated, outcome.unchanged,
                             outcome.skippedEdited, outcome.skippedInvalidTime,
                             outcome.alarmFallback, outcome.errors))
                .font(SleepyTypography.bodySmall)
                .foregroundColor(colors.onSurfaceVariant)
            if let failure = outcome.failure {
                Text(L10n.t(failure.messageKey))
                    .font(SleepyTypography.bodySmall)
                    .foregroundColor(colors.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if let dr = deleteResultText {
            Text(dr)
                .font(SleepyTypography.bodySmall)
                .foregroundColor(colors.onSurfaceVariant)
        }
    }

    @ViewBuilder
    private var deleteManagedButton: some View {
        if managedCount > 0 {
            let button = Button {
                showDeleteConfirm = true
            } label: {
                Text(L10n.format("calendar_delete_managed", managedCount))
                    .foregroundColor(colors.error)
            }
            .disabled(busy)
            if style == .liquidGlass {
                button.sleepyPlatformButtonStyle()
            } else {
                button
            }
        }
    }

    // ← 原版本 DialogActionButtons(ok/cancel): 全 app 弹窗动作行唯一入口,
    //   替代手写 .bordered/.borderedProminent(视觉语言不一致 + 无换行布局策略)。
    private var doneButtons: some View {
        DialogActionButtons(
            confirmText: L10n.t("ok"),
            onConfirm: onDismiss,
            dismissText: L10n.t("cancel"),
            onDismiss: onDismiss,
            confirmIdentifier: "calendar_import_done",
            dismissIdentifier: "calendar_import_cancel"
        )
    }

    // MARK: - 动作

    private func selectCalendar(_ id: String) {
        selectedCalendarId = id
        prefs.setCalendarTargetId(id)
        preview = nil
    }

    private func currentOptions() -> CalendarImportOptions {
        return CalendarImportOptions(
            calendarId: selectedCalendarId,
            range: range,
            applyHolidayTransfers: transfersEnabled,
            reminderMinutes: reminderEnabled ? min(max(Int(reminderMinutes) ?? 15, 0), 999) : nil,
            firstPeriodAlarmEnabled: alarmEnabled,
            firstPeriodAlarmMinutes: min(max(Int(alarmMinutes) ?? 60, 0), 999)
        )
    }

    private func loadState() {
        selectedCalendarId = prefs.getCalendarTargetId() ?? ""
        range = CalendarImportRange(rawValue: prefs.getCalendarImportRange()) ?? .NEXT_WEEK
        // ← 原版本 AppPrefs.isCalendarApplyTransfers 默认 true (AppPrefs.kt getBoolean(KEY, true))。
        //   iOS UserDefaults.bool(forKey:) 未设置恒 false → 首运行开关状态漂移, 此处直读原始键补 true 默认。
        //   根修在 AppPrefs.isCalendarApplyTransfers()(共享文件, 本任务禁改, 已报 needs_shared_wiring)。
        transfersEnabled = (prefs.sharedBackedStore.object(forKey: AppPrefs.KEY_CALENDAR_APPLY_TRANSFERS) as? Bool) ?? true
        reminderEnabled = prefs.getCalendarReminderMinutes() != nil
        reminderMinutes = String(prefs.getCalendarReminderMinutes() ?? 15)
        alarmEnabled = prefs.isCalendarFirstAlarmEnabled()
        alarmMinutes = String(prefs.getCalendarFirstAlarmMinutes())
        hasTransfers = !prefs.getHolidayTransfers(table.id).isEmpty

        Task {
            // v1.0.62 B6 ← 原版本: writableCalendars 改走 LocalCalendarFallback(空则自建) → async
            calendars = await SystemCalendarManager.writableCalendars()
            if !calendars.contains(where: { $0.id == selectedCalendarId }) {
                selectedCalendarId = calendars.first?.id ?? ""
                if !selectedCalendarId.isEmpty {
                    prefs.setCalendarTargetId(selectedCalendarId)
                }
            }
            let dao = CalendarImportRecordDao(db: AppDatabase.getShared().dbQueue)
            managedCount = (try? dao.forTable(table.id))?.count ?? 0
        }
    }

    private func runPreview() {
        busy = true
        let options = currentOptions()
        prefs.setCalendarTargetId(options.calendarId)
        Task {
            let p = await Task.detached(priority: .userInitiated) {
                SystemCalendarManager.buildPreview(table: table, courses: courses, options: options, periodTable: periodTable)
            }.value
            await MainActor.run {
                preview = p
                result = nil
                busy = false
            }
        }
    }

    private func runImport() {
        // ← 原版本 TextButton(enabled = !busy): 确认键已置灰, 动作入口再挡一次。
        guard !busy else { return }
        busy = true
        let options = currentOptions()
        Task {
            let r = await SystemCalendarManager.import(table: table, courses: courses, options: options,
                batchId: UUID().uuidString, periodTable: periodTable)
            let dao = CalendarImportRecordDao(db: AppDatabase.getShared().dbQueue)
            let count = (try? dao.forTable(table.id))?.count ?? 0
            await MainActor.run {
                result = r
                managedCount = count
                busy = false
            }
        }
    }

    private func runDelete() {
        // ← 原版本 TextButton(enabled = !busy): 同上, busy 期间再次确认直接忽略。
        guard !busy else { return }
        busy = true
        Task {
            let deleted = await SystemCalendarManager.deleteManagedForTable(tableId: table.id)
            let dao = CalendarImportRecordDao(db: AppDatabase.getShared().dbQueue)
            let count = (try? dao.forTable(table.id))?.count ?? 0
            await MainActor.run {
                deleteResultText = L10n.format("calendar_delete_result",
                                                deleted.deleted, deleted.skippedEdited, deleted.missing)
                managedCount = count
                busy = false
            }
        }
    }
}
