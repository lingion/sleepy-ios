// ReminderScreen.swift — ← ui/screen/mine/ReminderScreen.kt
// 提醒设置: master 开关(通知权限) + 日期规则卡 + 每日提醒(当日/次日分闸+动态示例)
// + 课前提醒(分钟/横幅+可靠性诊断) + 上课自动勿扰。
// 平台映射: POST_NOTIFICATIONS 权限 → UNUserNotificationCenter.requestAuthorization;
// 权限申请政策(2026-10): 全 app 唯一弹窗点 = master 开关 onMasterToggle(.notDetermined);
// NotificationScheduler.createChannels 的隐式申请已摘除。denied 后系统不再弹框
// (一次性弹窗语义), UI 显示手动设置引导行(NotifDeniedRow → 系统设置)。
// 实况活动与普通横幅独立开启；实况权限由系统独立控制，不等同通知授权。
// 可靠性诊断 5 行 → iOS 快照仅 3 个可观测事实(通知权限/时效性/低电量),
// widget/vendor/promoted 为 no-analog(见 BackgroundReliabilitySnapshot.swift 头部映射表),
// 对应行不渲染(不是 silent skip: 映射决策已记录)。
// 所有状态变更统一走 ReminderRescheduler.shared.request()(同名枢纽;
// init_ 接线在 SleepyApp.swift, 见集成清单)。

import SwiftUI
import UserNotifications
import UIKit
import Combine
import ActivityKit

/// ← private enum class DailyReminderTimeTarget { Today, Tomorrow }
/// Identifiable: 供 .sheet(item:) 单弹窗复用(pickerTarget 非 nil 即弹)。
private enum DailyReminderTimeTarget: Identifiable {
    case today, tomorrow
    var id: Int { self == .today ? 0 : 1 }
}

@MainActor
struct ReminderScreen: View {
    @Environment(\.sleepyUIStyle) private var uiStyle
    @Environment(\.localWakeUpColors) private var colors
    let onDismiss: () -> Void
    /// ← 原版本 onOpenHoliday: 打开节假日高级设置。宿主接了导航就交出去;
    /// nil(当前 iOS 调用方 SleepyApp.swift 只传 onDismiss)→ 本页自带 HolidaySettings
    /// 子页(GeneralSettings 同款组件同语义), 无需共享导航接线。
    var onOpenHoliday: (() -> Void)? = nil
    /// issue#44 接线(F095-C): 课表页 VM 提供真实 selectedTableId 与 refreshTransfer
    /// 通道(SleepyNavHost.kt:299-303 的 tableId + viewModel)。
    /// VM 在 SleepyApp.scheduleViewModel 已在作用域内, 但调用点传参归共享文件集成清单;
    /// nil 时 tableId 回退 WidgetTableResolver.resolveCurrentTable —— 与本页动态示例
    /// (loadReminderSchedulePreview)同源口径, 调休映射仍可落盘, 仅缺课表页即时刷新。
    var viewModel: ScheduleViewModel? = nil

    private let prefs = AppPrefs.shared

    @State private var masterEnabled = AppPrefs.shared.isReminderEnabled()
    @State private var topScrolled = false
    @State private var dateRulesEnabled = AppPrefs.shared.isHolidayReminderRulesEnabled()
    @State private var publicHolidayReminder = AppPrefs.shared.isHolidayReminderPublicHolidayEnabled()
    @State private var transferHolidayReminder = AppPrefs.shared.isHolidayReminderTransferHolidayEnabled()
    @State private var makeupWorkdayReminder = AppPrefs.shared.isHolidayReminderMakeupWorkdayEnabled()
    @State private var ordinaryWeekendReminder = AppPrefs.shared.isHolidayReminderOrdinaryWeekendEnabled()
    @State private var dailyEnabled = AppPrefs.shared.isDailyReminderEnabled()
    @State private var todayEnabled = AppPrefs.shared.isTodayReminderEnabled()
    @State private var dailyTime = AppPrefs.shared.getDailyReminderTime()
    @State private var tomorrowEnabled = AppPrefs.shared.isTomorrowReminderEnabled()
    @State private var tomorrowTime = AppPrefs.shared.getTomorrowReminderTime()
    @State private var beforeClassEnabled = AppPrefs.shared.isBeforeClassEnabled()
    @State private var minutesInput = "\(AppPrefs.shared.getBeforeClassMinutes())"
    @State private var bannerEnabled = AppPrefs.shared.isBeforeClassBannerEnabled()
    @State private var liveActivityEnabled = AppPrefs.shared.isBeforeClassFluidEnabled()
    @ObservedObject private var activityScheduleStatus = ClassDayActivityStatus.shared
    @State private var liveActivitiesAllowed = true
    @State private var classDndEnabled = AppPrefs.shared.isClassDndEnabled()
    @State private var pickerTarget: DailyReminderTimeTarget? = nil
    @State private var pickerTime = Date()
    @SleepyNavigationState private var showHolidaySettings = false
    @State private var snackMessage: String? = nil
    /// 通知权限 denied 态 → master 卡内手动设置引导行。
    /// iOS 语义: denied 后 requestAuthorization 不再弹系统框、静默返回 false
    /// (一次性弹窗), 唯一恢复路径 = 用户手动去系统设置。仅在用户点 master
    /// 开关触发申请且被拒/此前已拒时置位; 全页唯一 requestAuthorization
    /// 调用点在 onMasterToggle(.notDetermined 分支) —— 权限申请政策(2026-10)。
    @State private var notifDenied = false

    // ← reliabilitySnapshot: 诊断快照，进入页面及回前台时刷新
    @State private var reliabilitySnapshot: BackgroundReliabilitySnapshot? = nil
    // ← schedulePreview: 示例只读当前课表, 不参与调度; 无课表时保留通用示例文案
    @State private var schedulePreview: ReminderSchedulePreview? = nil


    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format("reminder_title"), scrolled: topScrolled, onBack: onDismiss)
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: SettingsLayout.cardGap) {
                    // Master toggle card
                    ReminderCard {
                        MasterToggleRow(masterEnabled: $masterEnabled) { on in
                            onMasterToggle(on)
                        }
                        // denied 引导: iOS 弹窗一次性, 再调 requestAuthorization
                        // 静默 false 不弹框 → 只能提示手动去系统设置开启通知。
                        if notifDenied {
                            SubDivider()
                            NotifDeniedRow(onOpenSettings: { openNotificationSettings() })
                        }
                    }

                    if let snapshot = reliabilitySnapshot,
                       !snapshot.notificationPermissionGranted || !snapshot.timeSensitiveAllowed {
                        Button {
                            withAnimation { proxy.scrollTo("reminder_permissions", anchor: .bottom) }
                        } label: {
                            Text(L10n.t("settings_reminder_permissions_attention"))
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(colors.onSecondaryContainer)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .sleepyControlSurface(cornerRadius: SleepyShapes.large,
                                                      tint: colors.secondaryContainer, prominent: true)
                        }
                        .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                        .tint(colors.secondaryContainer)
                        .accessibilityIdentifier("reminder_permissions_attention")
                    }

                    TableReminderCard(masterEnabled: masterEnabled) { message in
                        snackMessage = message
                    }

                    // Sub-settings — only visible when master is on
                    if masterEnabled {
                        beforeClassCard
                        dailyCard
                    }

                    // Date-based reminder rules remain independent from the general reminder master.
                    dateRulesCard

                    if masterEnabled {
                        classDndCard
                    }

                    ReminderCard {
                        Text(L10n.t("settings_reminder_permissions"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(colors.onSurface)
                        reliabilityBlock
                    }
                    .id("reminder_permissions")
                }
                .padding(16)
                .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            }
            .coordinateSpace(name: SettingsTopBarScrollProbe.space)
            }
        }
        .background(colors.background)
        .overlay(alignment: .bottom) {
            if let msg = snackMessage {
                Text(msg)
                    .font(.system(size: 14))
                    .accessibilityIdentifier("table_reminder_snackbar")
                    .foregroundColor(colors.onSurface)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(colors.surfaceContainerHighest)
                    .cornerRadius(8)
                    .padding(.bottom, 12)
                    .task(id: msg) {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation { snackMessage = nil }
                    }
            }
        }
        .task {
            // 进入页面即取一次快照
            await refreshReliabilitySnapshot()
        }
        // ← DisposableEffect ON_RESUME: 回前台重取诊断快照
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshReliabilitySnapshot() }
        }
        .task {
            // ← LaunchedEffect(Unit): 示例数据后台装载
            schedulePreview = await loadReminderSchedulePreview()
        }
        .sheet(item: $pickerTarget) { target in
            timePickerSheet(target)
        }
        // 节假日高级设置与其他完整设置页共用系统导航。
        // ← F095-B: 传当前课表 id + 刷新回调(对应 原版本 SleepyNavHost 的 tableId+viewModel),
        // 否则 tableId=nil → 调休卡渲染 holiday_makeup_no_table 且 saveTransfer 短路, issue#44 非持久。
        .sleepyNavigationPage(isPresented: $showHolidaySettings, changes: _showHolidaySettings.changes, canvas: {
            colors.background.ignoresSafeArea()
        }) {
            HolidaySettingsScreen(onDismiss: { showHolidaySettings = false },
                                  tableId: currentSelectedTableId,
                                  refreshTransfer: { viewModel?.refreshTransfer() })
        }
    }

    /// 当前选中课表 id ← 原版本 currentTableId(VM state)。VM 未接线时回退
    /// WidgetTableResolver.resolveCurrentTable(默认表→课程最多表), 与本页动态示例同源。
    private var currentSelectedTableId: Int64? {
        if let id = viewModel?.state.selectedTableId { return id }
        let repo = ScheduleRepository(AppDatabase.getShared())
        return WidgetTableResolver.resolveCurrentTable(repo)?.id
    }

    private func refreshReliabilitySnapshot() async {
        let snapshot = await BackgroundReliabilityProbe.shared.snapshot()
        reliabilitySnapshot = snapshot
        if #available(iOS 16.1, *) {
            liveActivitiesAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
        }
        // 从系统设置手动开启通知后回前台(本函数同时挂 .task/didBecomeActive),
        // 权限已授权 → 收起 denied 引导行(不自动开 master, 开关仍归用户操作)。
        if snapshot.notificationPermissionGranted { notifDenied = false }
    }

    // MARK: - 日期规则卡 ← 原版本 第 2 张卡

    private var dateRulesCard: some View {
        ReminderCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                        Text(L10n.format("reminder_date_rules_title"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colors.onSurface)
                        Text(L10n.format("reminder_date_rules_subtitle"))
                            .font(.system(size: 12))
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { dateRulesEnabled },
                        set: { on in
                            dateRulesEnabled = on
                            prefs.setHolidayReminderRulesEnabled(on)
                            ReminderRescheduler.shared.request()
                        }
                    ))
                    .toggleStyle(SleepyToggleStyle(disabledUncheckedBorderOpacity: 0.12))
                    .tint(colors.primary)
                    .labelsHidden()
                    .accessibilityIdentifier("reminder_date_rules_toggle")
                }
                .frame(minHeight: SettingsLayout.minRowHeight)
                .padding(.vertical, 4)
                if !dateRulesEnabled {
                    Text(L10n.format("reminder_date_rules_inactive"))
                        .font(.system(size: 12))
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    SubDivider()
                    Text(L10n.format("reminder_date_rules_advanced_subtitle"))
                        .font(.system(size: 12))
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(4)
                    ReminderToggleRow(title: L10n.format("reminder_date_rules_public_holiday"),
                                      subtitle: "",
                                      checked: $publicHolidayReminder) {
                        publicHolidayReminder = $0
                        prefs.setHolidayReminderPublicHolidayEnabled($0)
                        ReminderRescheduler.shared.request()
                    }
                    ReminderToggleRow(title: L10n.format("reminder_date_rules_transfer_holiday"),
                                      subtitle: "",
                                      checked: $transferHolidayReminder) {
                        transferHolidayReminder = $0
                        prefs.setHolidayReminderTransferHolidayEnabled($0)
                        ReminderRescheduler.shared.request()
                    }
                    ReminderToggleRow(title: L10n.format("reminder_date_rules_makeup_workday"),
                                      subtitle: "",
                                      checked: $makeupWorkdayReminder) {
                        makeupWorkdayReminder = $0
                        prefs.setHolidayReminderMakeupWorkdayEnabled($0)
                        ReminderRescheduler.shared.request()
                    }
                    ReminderToggleRow(title: L10n.format("reminder_date_rules_ordinary_weekend"),
                                      subtitle: "",
                                      checked: $ordinaryWeekendReminder) {
                        ordinaryWeekendReminder = $0
                        prefs.setHolidayReminderOrdinaryWeekendEnabled($0)
                        ReminderRescheduler.shared.request()
                    }
                    // ← FilledTonalButton(全宽, top 4dp)
                    Button(action: openHolidayAdvanced) {
                        Text(L10n.format("reminder_date_rules_advanced_button"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(colors.onSecondaryContainer)
                            .frame(maxWidth: .infinity)
                            .frame(height: uiStyle == .liquidGlass ? nil : 48)   // ← iOS FilledTonalButton 惯例(AllTablesScreen 同语言)
                            .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.secondaryContainer, prominent: true)
                    }
                    .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .tint(colors.secondaryContainer)
                    .padding(.top, 4)
                    .accessibilityIdentifier("reminder_date_rules_advanced_button")
                }
            }
        }
    }

    private func openHolidayAdvanced() {
        // 宿主给了回调(接导航)就交出去; 否则走本页内嵌 sheet(iOS 无路由表映射)
        if let onOpenHoliday = onOpenHoliday {
            onOpenHoliday()
        } else {
            showHolidaySettings = true
        }
    }

    // MARK: - 每日提醒卡(当日 + 次日)

    private var dailyCard: some View {
        ReminderCard {
            SubToggleRow(icon: .accessTime,
                         title: L10n.format("reminder_daily_title"),
                         subtitle: L10n.format("reminder_daily_sub"),
                         checked: $dailyEnabled,
                         toggleId: "reminder_daily_toggle") { on in
                dailyEnabled = on
                prefs.setDailyReminderEnabled(on)
                ReminderRescheduler.shared.request()
            }
            if dailyEnabled {
                SubDivider()
                ReminderToggleRow(title: L10n.format("reminder_daily_today_toggle_title"),
                                  subtitle: L10n.format("reminder_daily_today_toggle_sub"),
                                  checked: $todayEnabled) {
                    todayEnabled = $0
                    prefs.setTodayReminderEnabled($0)
                    ReminderRescheduler.shared.request()
                }
                ReminderTimeRow(label: L10n.format("reminder_daily_time_label"),
                                time: dailyTime,
                                rowId: "reminder_time_row") {
                    pickerTarget = .today
                }
                Text(todayPreviewText)
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
                    .padding(.leading, 4)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .padding(.trailing, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SubDivider()
                ReminderToggleRow(title: L10n.format("reminder_tomorrow_toggle_title"),
                                  subtitle: L10n.format("reminder_tomorrow_toggle_sub"),
                                  checked: $tomorrowEnabled) {
                    tomorrowEnabled = $0
                    prefs.setTomorrowReminderEnabled($0)
                    ReminderRescheduler.shared.request()
                }
                ReminderTimeRow(label: L10n.format("reminder_tomorrow_time_label"),
                                time: tomorrowTime,
                                rowId: "reminder_tomorrow_time_row") {
                    pickerTarget = .tomorrow
                }
                Text(tomorrowPreviewText)
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
                    .padding(.leading, 4)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .padding(.trailing, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // ← 原版本 todayPreviewText: 有课表示例用动态文案, 否则回退通用示例
    private var todayPreviewText: String {
        if let p = schedulePreview {
            return buildDailyPreviewText(day: p.today, dateLabelKey: "reminder_preview_today_date")
        }
        return L10n.format("reminder_daily_preview")
    }
    private var tomorrowPreviewText: String {
        if let p = schedulePreview {
            return buildDailyPreviewText(day: p.tomorrow, dateLabelKey: "reminder_preview_tomorrow_date")
        }
        return L10n.format("reminder_tomorrow_preview")
    }
    private var beforeClassPreviewText: String {
        if let p = schedulePreview {
            return buildBeforeClassPreviewText(preview: p)
        }
        return L10n.format("reminder_before_class_preview")
    }

    // MARK: - 课前提醒卡

    private var beforeClassCard: some View {
        ReminderCard {
            SubToggleRow(icon: .school,
                         title: L10n.format("reminder_before_class_title"),
                         subtitle: L10n.format("reminder_before_class_sub"),
                         checked: $beforeClassEnabled,
                         toggleId: "reminder_before_class_toggle") { on in
                beforeClassEnabled = on
                prefs.setBeforeClassEnabled(on)
                ReminderRescheduler.shared.request()
            }
            if beforeClassEnabled {
                SubDivider()
                // Free-input minutes field(★ debounce 500ms 持久化 — onChange 中经 debounce Task)
                HStack {
                    Text(L10n.format("reminder_before_minutes_label"))
                        .font(.system(size: 14))
                        .foregroundColor(colors.onSurface)
                    Spacer()
                    // ← 原版本 TextField 120dp 宽 + suffix: 单位在框内, 不再外挂
                    HStack(spacing: 0) {
                        TextField("10", text: Binding(
                            get: { minutesInput },
                            set: { txt in
                                let digits = String(txt.filter { $0.isNumber })
                                if digits.isEmpty {
                                    minutesInput = ""
                                } else if (Int(digits) ?? 0) <= 999 {
                                    minutesInput = digits
                                    scheduleMinutesPersist()
                                }
                            }
                        ))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        Text(L10n.format("reminder_before_minutes_unit"))
                            .font(.system(size: 14))
                            .foregroundColor(colors.onSurfaceVariant)
                            .padding(.trailing, 16) // ← 原 TextField end padding 16dp(suffix 位置)
                    }
                    .frame(width: 120)
                    .padding(.vertical, 8)
                    .background(colors.surfaceContainerHighest)
                    .cornerRadius(SleepyTheme.fieldShape)
                }
                .padding(.vertical, 8)
                SubDivider()
                Text(beforeClassPreviewText)
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SubDivider()
                ReminderToggleRow(title: L10n.format("reminder_mode_banner"),
                                  subtitle: L10n.format("reminder_mode_banner_sub"),
                                  identifier: "reminder_notification_toggle",
                                  checked: $bannerEnabled) {
                    bannerEnabled = $0
                    prefs.setBeforeClassBannerEnabled($0)
                    ReminderRescheduler.shared.request()
                }
                if #available(iOS 16.1, *) {
                    SubDivider()
                    ReminderToggleRow(title: L10n.t("live_activity_title"),
                                      subtitle: L10n.t("live_activity_summary"),
                                      identifier: "reminder_live_activity_toggle",
                                      checked: $liveActivityEnabled) { enabled in
                        liveActivityEnabled = enabled
                        prefs.setBeforeClassFluidEnabled(enabled)
                        ClassDayActivityManager.refresh()
                        ReminderRescheduler.shared.request()
                    }
                    Text(L10n.t("live_activity_limits"))
                        .font(.caption)
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 8)
                    if ClassDayActivityCore.supportsScheduledActivities, liveActivityEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.format("live_activity_scheduled_count", activityScheduleStatus.scheduledCount))
                            if let through = activityScheduleStatus.coveredThrough {
                                Text(L10n.format("live_activity_scheduled_through",
                                    DateFormatter.localizedString(from: through, dateStyle: .short, timeStyle: .short)))
                            }
                            if activityScheduleStatus.hadFailure {
                                Text(L10n.t(bannerEnabled && reliabilitySnapshot?.notificationPermissionGranted == true
                                    ? "live_activity_schedule_fallback" : "live_activity_schedule_enable_notifications"))
                            }
                        }
                        .font(.caption)
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.horizontal, 16)
                        .accessibilityIdentifier("reminder_live_activity_schedule_status")
                    }
                    if !liveActivitiesAllowed {
                        Button(L10n.t("live_activity_permission")) { openNotificationSettings() }
                            .font(.caption)
                            .foregroundColor(colors.primary)
                            .buttonStyle(SleepyButtonStyle())
                            .accessibilityIdentifier("reminder_live_activity_settings")
                    }
                }
            }
        }
    }

    // MARK: - 可靠性诊断块 ← 原 reliabilitySnapshot 块(iOS 可观测子集 3 行)

    @ViewBuilder
    private var reliabilityBlock: some View {
        if let snapshot = reliabilitySnapshot {
            VStack(alignment: .leading, spacing: 4) {
                // 通知权限 ← snapshot.notificationPermissionGranted
                Text(L10n.format("reminder_reliability_notification",
                                 snapshot.notificationPermissionGranted
                                     ? L10n.format("reminder_reliability_ready")
                                     : L10n.format("reminder_reliability_missing")))
                    .font(.system(size: 12))
                    .foregroundColor(snapshot.notificationPermissionGranted ? colors.onSurfaceVariant : colors.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !snapshot.notificationPermissionGranted {
                            requestNotificationPermission()
                        }
                    }
                    .accessibilityIdentifier("reminder_reliability_notification")
                // 精确提醒 ← snapshot.reminderTransportState()/timeSensitiveAllowed
                // 仅当系统与当前构建实际支持时效性通知权限控制时才向用户展示。
                if snapshot.timeSensitiveSupported {
                    Text(L10n.format("reminder_reliability_exact_alarm",
                                     exactAlarmStatusText(snapshot)))
                        .font(.system(size: 12))
                        .foregroundColor(snapshot.timeSensitiveAllowed ? colors.onSurfaceVariant : colors.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // ← 原版本 openExactAlarmSettings: 未授权时跳系统通知设置
                            if !snapshot.timeSensitiveAllowed,
                               let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .accessibilityIdentifier("reminder_reliability_exact_alarm")
                }
                // 电池优化 ← snapshot.lowPowerModeActive(取反语义: 原版本 白名单 ≙ iOS 低电量未开)
                Text(L10n.format("reminder_reliability_battery",
                                 snapshot.lowPowerModeActive
                                     ? L10n.format("reminder_reliability_missing")
                                     : L10n.format("reminder_reliability_ready")))
                    .font(.system(size: 12))
                    .foregroundColor(snapshot.lowPowerModeActive ? colors.primary : colors.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if snapshot.lowPowerModeActive,
                           let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .accessibilityIdentifier("reminder_reliability_battery")
                // widgetBound/liveCardState/promotedOngoingAllowed: no-analog 行不渲染
            }
        } else {
            Text(L10n.t("loading"))
                .font(.system(size: 12))
                .foregroundColor(colors.onSurfaceVariant)
        }
    }

    /// ← 原版本 exact-alarm 行状态映射: DEGRADED_INEXACT_ALARM → degraded,
    /// 否则 allowed ? ready : missing。iOS: transport=degradedInexactAlarm(时效性不可用)
    /// 与 exactAlarmAllowed=false(timeSensitive!=.enabled)同源同值 → 统一 missing/degraded
    /// 分支保留结构一致。
    private func exactAlarmStatusText(_ snapshot: BackgroundReliabilitySnapshot) -> String {
        switch snapshot.reminderTransportState() {
        case .degradedInexactAlarm:
            return L10n.format("reminder_reliability_degraded")
        default:
            return snapshot.timeSensitiveAllowed
                ? L10n.format("reminder_reliability_ready")
                : L10n.format("reminder_reliability_missing")
        }
    }

    // MARK: - 上课自动勿扰卡 ← 原版本 第 4 张卡(仅 master 开时可见)

    private var classDndCard: some View {
        ReminderCard {
            ReminderToggleRow(title: L10n.format("reminder_class_dnd_title"),
                              subtitle: L10n.format("reminder_class_dnd_sub"),
                              checked: $classDndEnabled) { on in
                onClassDndToggle(on)
            }
        }
    }

    /// ← 原版本: 开 → 检查权限(未授权跳系统设置回读; 无系统级 DND 写 API, iOS 以
    /// 通知抑制闸实现 — 开关只需落 prefs + syncFromPrefs); 关 → prefs + syncFromPrefs。
    private func onClassDndToggle(_ on: Bool) {
        classDndEnabled = on
        prefs.setClassDndEnabled(on)
        ClassDndScheduler.shared.syncFromPrefs()
    }

    // ★ debounce 500ms: 分钟输入停止后持久化 + 重排(避免每键 cancelAll+scheduleAll)
    // ← 原版本 LaunchedEffect(minutesInput): 经 ReminderRescheduler 枢纽合并重排
    @State private var minutesDebounce: Task<Void, Never>? = nil
    private func scheduleMinutesPersist() {
        minutesDebounce?.cancel()
        minutesDebounce = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            guard let v = Int(minutesInput) else { return }
            let clamped = min(max(v, 1), 999)   // ← coerceIn(1, 999)
            prefs.setBeforeClassMinutes(clamped)
            ReminderRescheduler.shared.request()
        }
    }

    // MARK: - 时间选择弹窗 ← 原版本 AlertDialog + DialogActionButtons

    private func timePickerSheet(_ target: DailyReminderTimeTarget) -> some View {
        let selectedTime = target == .today ? dailyTime : tomorrowTime
        let parts = selectedTime.split(separator: ":").compactMap { Int($0) }
        let defaultHour = target == .today ? 7 : 22   // ← 原 initialHour fallback (默认 07:00/22:00)
        return ScrollView {
            VStack(spacing: 0) {
                Text(L10n.format("reminder_pick_time"))
                    .font(.system(size: 24)) // ← 原 AlertDialog title headlineSmall 24sp Normal
                    .foregroundColor(colors.onSurface)
                    .padding()
                DatePicker("", selection: $pickerTime, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .fixedSize(horizontal: false, vertical: true)
                // 2026-09-16 用户: 裸 TextButton 无边界无色块 — 统一色块按钮行
                DialogActionButtons(
                    confirmText: L10n.format("action_confirm"),
                    onConfirm: {
                        let f = DateFormatter()
                        let cal = Calendar.autoupdatingCurrent
                        f.locale = Locale(identifier: "en_US_POSIX")
                        f.calendar = cal
                        f.timeZone = cal.timeZone
                        f.dateFormat = "HH:mm"
                        let newTime = f.string(from: pickerTime)
                        switch target {
                        case .today:
                            dailyTime = newTime
                            prefs.setDailyReminderTime(newTime)
                        case .tomorrow:
                            tomorrowTime = newTime
                            prefs.setTomorrowReminderTime(newTime)
                        }
                        ReminderRescheduler.shared.request()
                        pickerTarget = nil
                    },
                    dismissText: L10n.format("action_cancel"),
                    onDismiss: { pickerTarget = nil },
                    // ← G5 锚点回归: HEAD 裸 HStack 按钮时代的 identifier
                    //   (ReminderPermissionUITests test02/03 依赖), 色块重写后随参数穿入
                    confirmIdentifier: "reminder_time_confirm",
                    dismissIdentifier: "reminder_time_cancel"
                )
                .padding()
            }
        }
        .sheetDetents([.height(400), .large])
        .onAppear {
            let cal = Calendar.autoupdatingCurrent
            pickerTime = cal.date(bySettingHour: parts.first ?? defaultHour,
                                  minute: parts.count > 1 ? parts[1] : 0,
                                  second: 0, of: Date()) ?? Date()
        }
    }

    // MARK: - Master 开关(通知权限)

    private func onMasterToggle(_ on: Bool) {
        if on {
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                DispatchQueue.main.async {
                    switch settings.authorizationStatus {
                    case .authorized, .provisional, .ephemeral:
                        notifDenied = false
                        masterEnabled = true
                        prefs.setReminderEnabled(true)
                        ReminderRescheduler.shared.request()
                        // 成就：开启提醒
                        AchievementTracker.shared.checkNotificationOn()
                    case .notDetermined:
                        // ← 全 app 唯一系统权限弹窗点(用户显式开 master 才申请)
                        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                            DispatchQueue.main.async {
                                if granted {
                                    notifDenied = false
                                    masterEnabled = true
                                    prefs.setReminderEnabled(true)
                                    ReminderRescheduler.shared.request()
                                    // 成就：开启提醒
                                    AchievementTracker.shared.checkNotificationOn()
                                } else {
                                    // Notification permission does not control
                                    // ActivityKit permission. Keep both channels
                                    // available for independent configuration.
                                    notifDenied = true
                                    masterEnabled = true
                                    prefs.setReminderEnabled(true)
                                    ReminderRescheduler.shared.request()
                                }
                            }
                        }
                    default:
                        // Permission is a channel capability, not the app's master preference.
                        notifDenied = true
                        masterEnabled = true
                        prefs.setReminderEnabled(true)
                        ReminderRescheduler.shared.request()
                    }
                }
            }
        } else {
            // 关闭 master 只设 reminder_master=false + cancelAll(); scheduleAll 与各接收路径
            // 均双重检查 isReminderEnabled, 无需覆写子开关(否则重开 master 后配置全丢)。
            notifDenied = false
            masterEnabled = false
            prefs.setReminderEnabled(false)
            if #available(iOS 16.1, *) { ClassDayActivityManager.refresh() }
            // cancelAll 为 suspend, 后台执行避免主线程阻塞(IO 协程)
            Task.detached(priority: .background) {
                await NotificationScheduler.shared.cancelAll()
            }
        }
    }

    /// ← 原版本 requestNotificationPermission(): 可靠性诊断行「通知权限未满足」的直达入口。
    /// iOS 权限政策(2026-10): 系统申请只允许发生在 master 开关 —— 本入口不另调
    /// requestAuthorization, 直接复用 onMasterToggle(true) 状态机:
    /// notDetermined → 弹窗申请; denied → 点亮系统设置引导行并回退开关; granted → 开。
    /// granted/denied 终态后 .task + didBecomeActive 会重取诊断快照, 行状态自动同步。
    private func requestNotificationPermission() {
        onMasterToggle(true)
    }

    private func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - 动态示例(只读当前课表, 不参与调度)← loadReminderSchedulePreview

    private func loadReminderSchedulePreview() async -> ReminderSchedulePreview? {
        await ReminderPreviewLoader.load()
    }

    private func buildDailyPreviewText(day: ReminderDayPreview, dateLabelKey: String) -> String {
        ReminderPreviewLoader.buildDailyPreviewText(day: day, dateLabelKey: dateLabelKey)
    }

    private func buildBeforeClassPreviewText(preview: ReminderSchedulePreview) -> String {
        ReminderPreviewLoader.buildBeforeClassPreviewText(preview: preview)
    }
}

// MARK: - 动态示例数据模型 ← 原 private data classes

/// ← private data class ReminderCoursePreview
struct ReminderCoursePreview {
    let date: Date
    let course: CourseEntity
    let startTime: String   // "HH:mm" 或 "--:--"
}

/// ← private data class ReminderDayPreview
struct ReminderDayPreview {
    let date: Date
    let courses: [CourseEntity]
    let firstCourse: ReminderCoursePreview?
}

/// ← private data class ReminderSchedulePreview
struct ReminderSchedulePreview {
    let today: ReminderDayPreview
    let tomorrow: ReminderDayPreview
    let nextClass: ReminderCoursePreview?
}

/// ← loadReminderSchedulePreview + buildDailyPreviewText + buildBeforeClassPreviewText
/// (ReminderScreen.kt 顶层私有函数; 提为 internal 供 ReminderScreenPreviewFormatTests 直测)
enum ReminderPreviewLoader {

    /// ← courseStartTime(course, nodes): ownTime 且 startTime 可解析("H:mm")优先,
    /// 否则按 startNode 查节点表; 都拿不到 → nil(排序时落最后 / 预览显示 "--:--")。
    static func courseStartTime(_ course: CourseEntity, nodes: [TimeTableUtils.NodeTime]) -> Date? {
        let cal = DateUtils.isoCalendar
        let today = cal.startOfDay(for: Date())
        if course.ownTime {
            let trimmed = course.startTime.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                // ← DateTimeFormatter.ofPattern("H:mm"): 小时 1-2 位、分钟恰 2 位、范围双闸
                if let secs = Self.hmmSeconds(course.startTime) {
                    return today.addingTimeInterval(TimeInterval(secs))
                }
                return nil
            }
        }
        return nodes.first { $0.node == course.startNode }?.start
    }

    /// "H:mm" → 当日秒数; 非法 → nil。(TimeTableUtils.hmToSeconds 要求两位小时,
    /// 不匹配 原版本 "H:mm" 模式 —— 与 ClassDndScheduler.courseInterval 的 Int 拆分同语义)
    static func hmmSeconds(_ s: String) -> Int? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        guard parts[0].count == 1 || parts[0].count == 2, parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 3600 + m * 60
    }

    /// 今日、次日和下节课示例共用调休感知取课；按源日周次投影到补班日。
    static func coursesOn(_ date: Date, table: TimeTableEntity, courses: [CourseEntity],
                          transfers: [HolidayTransferEntry], nodes: [TimeTableUtils.NodeTime]) -> [CourseEntity] {
        HolidayTransferOps.coursesForDate(date, startDate: table.startDate, maxWeek: table.maxWeek,
                                         courses: courses, transfers: transfers)
            .sorted { a, b in
                let sa = courseStartTime(a, nodes: nodes)
                let sb = courseStartTime(b, nodes: nodes)
                switch (sa, sb) {
                case (nil, nil): return a.startNode < b.startNode
                case (nil, .some): return false
                case (.some, nil): return true
                case let (.some(x), .some(y)) where x == y: return a.startNode < b.startNode
                case let (.some(x), .some(y)): return x < y
                }
            }
    }

    /// ← loadReminderSchedulePreview(): 只读当前表; 任何失败 → nil(回退通用示例)。
    static func load(
        repo: ScheduleRepository = ScheduleRepository(AppDatabase.getShared()),
        now: Date = Date(),
        timeZone: TimeZone = Calendar.autoupdatingCurrent.timeZone
    ) async -> ReminderSchedulePreview? {
        guard let table = WidgetTableResolver.resolveCurrentTable(repo) else { return nil }
        // ← runCatching + takeIf { isNotEmpty() }: 查询失败/无课 → nil(回退通用示例)
        guard let courses = try? repo.getCourses(table.id), !courses.isEmpty else { return nil }
        let period = table.periodTableId.flatMap { try? repo.getPeriodTable($0) }
        let clock = CourseReminderCalendar(timeZone: timeZone)
        let civilCal = CourseOccurrences.calendar
        let todayDay = clock.civilDay(containing: now) ?? civilCal.startOfDay(for: now)
        let transfers = AppPrefs.shared.getHolidayTransfers(table.id)

        func resolvedTimeJson(for date: Date) -> String {
            table.hydratedWith(period, forDateKey: HolidayTransferOps.dayKey(date)).timeJson
        }

        func courseStart(for course: CourseEntity, on date: Date) -> Date? {
            let timeJson = resolvedTimeJson(for: date)
            if let seconds = ReminderBellTimes(timeJson).bounds(for: course).start,
               let instant = clock.instant(on: date, wallSeconds: seconds) {
                return instant
            }
            if course.ownTime && !course.startTime.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let seconds = Self.hmmSeconds(course.startTime),
               let instant = clock.instant(on: date, wallSeconds: seconds) {
                return instant
            }
            let fallbackNodes = TimeTableUtils.parseNodes(timeJson)
            if let legacy = fallbackNodes.first(where: { $0.node == course.startNode })?.start {
                let comps = DateUtils.isoCalendar.dateComponents([.hour, .minute, .second], from: legacy)
                let secs = (comps.hour ?? 0) * 3600 + (comps.minute ?? 0) * 60 + (comps.second ?? 0)
                return clock.instant(on: date, wallSeconds: secs)
            }
            return nil
        }

        func coursesOn(_ date: Date) -> [CourseEntity] {
            let hydrated = table.hydratedWith(period, forDateKey: HolidayTransferOps.dayKey(date))
            return HolidayTransferOps.coursesForDate(date, startDate: hydrated.startDate, maxWeek: hydrated.maxWeek,
                                                     courses: courses, transfers: transfers)
                .sorted { a, b in
                    let sa = courseStart(for: a, on: date)
                    let sb = courseStart(for: b, on: date)
                    switch (sa, sb) {
                    case (nil, nil): return a.startNode < b.startNode
                    case (nil, .some): return false
                    case (.some, nil): return true
                    case let (.some(x), .some(y)) where x == y: return a.startNode < b.startNode
                    case let (.some(x), .some(y)): return x < y
                    }
                }
        }

        func formatClock(_ date: Date?) -> String {
            guard let date else { return "--:--" }
            return clock.timeText(for: date)
        }

        func dayPreview(_ date: Date) -> ReminderDayPreview {
            let dayCourses = coursesOn(date)
            let first = dayCourses.first.map { course in
                ReminderCoursePreview(
                    date: date,
                    course: course,
                    startTime: formatClock(courseStart(for: course, on: date))
                )
            }
            return ReminderDayPreview(date: date, courses: dayCourses, firstCourse: first)
        }

        // ← nextClass: 搜索窗口 maxWeek.coerceAtLeast(1)*7+7 天
        var nextClass: ReminderCoursePreview? = nil
        let searchDays = max(table.maxWeek, 1) * 7 + 7
        for offset in 0...searchDays {
            guard let date = civilCal.date(byAdding: .day, value: offset, to: todayDay) else { continue }
            let candidate = coursesOn(date)
                .compactMap { course -> (course: CourseEntity, start: Date)? in
                    guard let start = courseStart(for: course, on: date) else { return nil }
                    if offset == 0 && start <= now { return nil }
                    return (course, start)
                }
                .min(by: { $0.start < $1.start })
                .map { ReminderCoursePreview(date: date, course: $0.course, startTime: clock.timeText(for: $0.start)) }
            if let candidate = candidate {
                nextClass = candidate
                break
            }
        }

        return ReminderSchedulePreview(
            today: dayPreview(todayDay),
            tomorrow: dayPreview(civilCal.date(byAdding: .day, value: 1, to: todayDay) ?? todayDay),
            nextClass: nextClass
        )
    }

    /// ← start.format(PREVIEW_TIME_FORMAT) ?: "--:--" (HH:mm)
    static func timeText(_ start: Date?) -> String {
        guard let start = start else { return "--:--" }
        return TimeTableUtils.formatTime(start)
    }

    /// ← buildDailyPreviewText(context, day, dateLabelRes)
    static func buildDailyPreviewText(day: ReminderDayPreview, dateLabelKey: String) -> String {
        let dateLabel = L10n.format(dateLabelKey,
                                    DateUtils.shortDateSlash(day.date),
                                    DateUtils.localizedDay(DateUtils.todayDayOfWeek(today: day.date)))
        guard let first = day.firstCourse else {
            return L10n.format("reminder_daily_preview_dynamic_no_course", dateLabel)
        }
        // ← 原版本 ifBlank: 纯空白也算空 → 落默认文案(与 isEmpty 不同)
        let courseName = first.course.courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.format("default_course_name") : first.course.courseName
        let room = first.course.room.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.format("notif_room_unknown") : first.course.room
        // ← 原版本 trim().takeIf{…}.let{ getString(…, it) }: 传入的是 trim 后的名字
        let teacherTrimmed = first.course.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        let teacherText = teacherTrimmed.isEmpty
            ? "" : L10n.format("reminder_preview_teacher", teacherTrimmed)
        // 模板含混合位置符(%@…%lld…%4$s): Darwin String(format:) 会崩溃(实测), 走 resolveFormat
        let tmpl = L10n.t("reminder_daily_preview_dynamic")
        return Self.resolveFormat(tmpl, [dateLabel, String(day.courses.count), courseName,
                                         first.startTime, room, teacherText])
    }

    /// ← buildBeforeClassPreviewText(context, preview)
    static func buildBeforeClassPreviewText(preview: ReminderSchedulePreview) -> String {
        guard let next = preview.nextClass else {
            return L10n.format("reminder_before_class_preview_dynamic_no_course")
        }
        let dateLabel = L10n.format("reminder_preview_date",
                                    DateUtils.shortDateSlash(next.date),
                                    DateUtils.localizedDay(DateUtils.todayDayOfWeek(today: next.date)))
        // ← 原版本 ifBlank(空白视为空) + teacher 传 trim 后的名字(与 daily 构建函数同语义)
        let courseName = next.course.courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.format("default_course_name") : next.course.courseName
        let room = next.course.room.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.format("notif_room_unknown") : next.course.room
        let teacherTrimmed = next.course.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        let teacherText = teacherTrimmed.isEmpty
            ? "" : L10n.format("reminder_preview_teacher", teacherTrimmed)
        let tmpl = L10n.t("reminder_before_class_preview_dynamic")
        return Self.resolveFormat(tmpl, [dateLabel, courseName, next.startTime, room, teacherText])
    }

    /// 原版本 位置参数语义(%1$s..%N$s / %N$lld / 顺序 %@ %lld)在 Darwin 上的等价实现:
    /// 顺序 %@/%lld 依序消耗实参, %N$xx 显式取第 N 个(1-based)。
    /// 仅 reminder_daily_preview_dynamic / reminder_before_class_preview_dynamic 两模板需要
    /// (它们混用顺序与显式位置符); 其余键走 L10n.format。纯函数, 单测锁定。
    static func resolveFormat(_ template: String, _ args: [String]) -> String {
        var out = ""
        var seq = 0   // 顺序占位符消费指针
        var i = template.startIndex
        while i < template.endIndex {
            guard template[i] == "%" else {
                out.append(template[i]); i = template.index(after: i); continue
            }
            // 解析 %% / %N$x / %@ / %lld
            let next = template.index(after: i)
            if next < template.endIndex && template[next] == "%" {
                out.append("%"); i = template.index(after: next); continue
            }
            var j = next
            var numStr = ""
            while j < template.endIndex, template[j].isNumber {
                numStr.append(template[j]); j = template.index(after: j)
            }
            let positional = j < template.endIndex && template[j] == "$"
            if positional { j = template.index(after: j) }
            // 读类型字符(可能多字符: lld / s / d, 仅 ASCII —— isLetter 是 Unicode
            // 感知的, 会把紧随其后的 CJK 正文吞进 spec)。'@'(Darwin 顺序占位符)
            // 是单字符转换符, 消费一个即停。
            var spec = ""
            while j < template.endIndex, template[j].isASCII, template[j].isLetter {
                spec.append(template[j]); j = template.index(after: j)
            }
            if spec.isEmpty, j < template.endIndex, template[j] == "@" {
                j = template.index(after: j)
            }
            let idx: Int
            if positional, let n = Int(numStr) {
                idx = n - 1
            } else {
                idx = seq; seq += 1
            }
            out.append((idx >= 0 && idx < args.count) ? args[idx] : "")
            i = j
        }
        return out
    }
}

// ← MasterToggleRow(带图标)
private struct MasterToggleRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @Binding var masterEnabled: Bool
    let onToggle: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconBox(icon: .notifications)
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(L10n.format("reminder_master_title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colors.onSurface)
                Text(L10n.format("reminder_master_sub"))
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { masterEnabled },
                set: { onToggle($0) }
            ))
            .toggleStyle(SleepyToggleStyle(disabledUncheckedBorderOpacity: 0.12))
            .tint(colors.primary)
            .labelsHidden()
            .accessibilityIdentifier("reminder_master_toggle")
        }
        .padding(.vertical, 4)
    }
}

// ← SubToggleRow(带图标子开关)
private struct SubToggleRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let icon: AndroidSettingsIcon.Name
    let title: String
    let subtitle: String
    @Binding var checked: Bool
    let onCheckedChange: (Bool) -> Void
    var toggleId: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            IconBox(icon: icon)
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colors.onSurface)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { checked },
                set: { onCheckedChange($0) }
            ))
            .toggleStyle(SleepyToggleStyle(disabledUncheckedBorderOpacity: 0.12))
            .tint(colors.primary)
            .labelsHidden()
            .modifier(OptionalToggleId(id: toggleId))
        }
        .frame(minHeight: SettingsLayout.minRowHeight)
        .padding(.vertical, 4)
    }
}

private struct OptionalToggleId: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id = id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

// ← ReminderTimeRow(可点时间行, label 左 + 值右 primary)
private struct ReminderTimeRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let label: String
    let time: String
    var rowId: String? = nil
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack {
                Text(label)
                    .font(.system(size: 14))
                    .foregroundColor(colors.onSurface)
                Spacer()
                Text(time)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(colors.primary)
            }
            .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(SleepyButtonStyle())
        .modifier(OptionalToggleId(id: rowId))
    }
}

// ← ReminderToggleRow(无图标, 课前子项/日期规则子开关)
// tag = 原版本 同名参数: 尾随「实验」pill(labelSmall 11 primary, 胶囊底 primary α0.12,
// padding 6×2)。enabled 参数 原版本 仅在 dateRulesEnabled==true 分支传 false 不可达, iOS 省略。
private struct ReminderToggleRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    let subtitle: String
    var tag: String? = nil
    var identifier: String? = nil
    @Binding var checked: Bool
    let onCheckedChange: (Bool) -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                HStack(spacing: 6) {   // ← 原 Spacer(6.dp) 标题与 tag 间距
                    Text(title)
                        .font(.system(size: 14))
                        .foregroundColor(colors.onSurface)
                    if let tag = tag {
                        Text(tag)
                            .font(.system(size: 11, weight: .medium))
                            .tracking(0.5)   // ← M3 labelSmall letterSpacing 0.5
                            .foregroundColor(colors.primary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(colors.primary.opacity(0.12))
                            .clipShape(Capsule())   // ← RoundedCornerShape(50)
                    }
                }
                if !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            Spacer()
            if let identifier {
                toggle.accessibilityIdentifier(identifier)
            } else {
                toggle
            }
        }
        .padding(.vertical, 8)
    }

    private var toggle: some View {
        Toggle(title, isOn: Binding(get: { checked }, set: { onCheckedChange($0) }))
            .toggleStyle(SleepyToggleStyle(disabledUncheckedBorderOpacity: 0.12))
            .tint(colors.primary)
            .labelsHidden()
    }
}

/// 通知权限 denied 手动引导行 — iOS 系统弹窗一次性, denied 后代码无法再弹,
/// 唯一恢复 = 用户去系统设置开启通知。文案 + 直达「设置」按钮(Scheme 2 色块行风格)。
private struct NotifDeniedRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(L10n.format("reminder_notif_denied_title"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colors.primary)
                Text(L10n.format("reminder_notif_denied_sub"))
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Button(action: onOpenSettings) {
                Text(L10n.format("action_settings"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colors.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(colors.primaryContainer)
                    .cornerRadius(SleepyShapes.small)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reminder_notif_open_settings")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .accessibilityIdentifier("reminder_notif_denied_row")
    }
}

// ← IconBox
private struct IconBox: View {
    @Environment(\.localWakeUpColors) private var colors
    let icon: AndroidSettingsIcon.Name

    var body: some View {
        AndroidSettingsIcon(name: icon, size: 20)
            .foregroundColor(colors.onPrimaryContainer)
            .frame(width: 36, height: 36)
            .background(colors.primaryContainer)
            .cornerRadius(SleepyShapes.small)
    }
}

// ← ReminderCard
private struct ReminderCard<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
    }
}

// ← SubDivider
private struct SubDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            .fill(colors.outline.opacity(SleepyTheme.Alpha.hairline))
            .frame(height: 1)
    }
}
