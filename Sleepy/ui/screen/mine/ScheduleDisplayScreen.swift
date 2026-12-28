// ScheduleDisplayScreen.swift — ← ui/screen/mine/ScheduleDisplayScreen.kt (v1.1.0 #519)
// 课表显示设置页 — 共同设置节(公共页脚)+ 视图专属设置节(四张默认收起折叠卡夹节次表头导航行)。
// 单滚动容器保各滑杆进页基线存活; 29 项控件只改组织不改读写语义。

import SwiftUI
import Combine
import WidgetKit

/// Shared display controls retain the original preference actions.
struct ScheduleDisplayContent: View {
    enum Section { case all, grid, week, conflict }
    var section: Section = .all
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @State private var gridScale: Double = AppPrefs.shared.getGridScale()
    @State private var weekScale: Double = AppPrefs.shared.getWeekScale()
    @State private var cornerRatio: Double = AppPrefs.shared.getGridCornerRatio()
    @State private var conflictStyle: String = AppPrefs.shared.getConflictStyle()
    @State private var conflictStackInset: Double = AppPrefs.shared.getConflictStackInset()
    @State private var conflictRailInset: Double = AppPrefs.shared.getConflictRailInset()
    @State private var conflictFoldSize: Double = AppPrefs.shared.getConflictFoldSize()
    // 同一页面身份内仅捕获一次，切换冲突样式/重复 onAppear 都保留进页基线。
    @State private var baselineGridScale: Double? = nil
    @State private var baselineWeekScale: Double? = nil
    @State private var baselineCornerRatio: Double? = nil
    @State private var baselineConflictStackInset: Double? = nil
    @State private var baselineConflictRailInset: Double? = nil
    @State private var baselineConflictFoldSize: Double? = nil

    // ← continuousGlassInput = liquidGlassControlsEnabled(): 玻璃模式拖动中保留连续回显,
    //   中途量化会取消输入 epoch; 松手才量化落库。classic 拖动中即量化(与安卓一致)。
    private var continuousGlassInput: Bool { uiStyle == .liquidGlass }

    var body: some View {
        // ← v1.1.0 ALL/生产顺序: gridScale → weekScale → cornerRatio → conflict
        VStack(spacing: SettingsLayout.cardGap) {
            if section == .all || section == .grid {
            DisplaySlider(
                label: L10n.t("settings_pill_scale"), value: $gridScale,
                valueText: "\(Int(gridScale * 100))%", range: 0.7...1.3,
                epsilon: 0.025,
                onValueChange: { gridScale = continuousGlassInput ? $0 : Double(Int($0 * 20)) / 20 },
                onFinished: {
                    if continuousGlassInput { gridScale = Double(Int(gridScale * 20)) / 20 }
                    AppPrefs.shared.setGridScale(gridScale)
                },
                baseline: baselineGridScale
            )
            }
            if section == .all || section == .week {
            DisplaySlider(
                label: L10n.t("settings_pill_week_scale"), value: $weekScale,
                valueText: "\(Int(weekScale * 100))%", range: 0.7...1.3,
                epsilon: 0.025,
                onValueChange: { weekScale = continuousGlassInput ? $0 : Double(Int($0 * 20)) / 20 },
                onFinished: {
                    if continuousGlassInput { weekScale = Double(Int(weekScale * 20)) / 20 }
                    AppPrefs.shared.setWeekScale(weekScale)
                },
                baseline: baselineWeekScale
            )
            }
            if section == .all || section == .grid {
            DisplaySlider(
                label: L10n.t("settings_pill_corner"), value: $cornerRatio,
                valueText: "\(Int(cornerRatio * 100))%", range: 0...2,
                epsilon: 0.025,
                onValueChange: { cornerRatio = continuousGlassInput ? $0 : Double(Int($0 * 20)) / 20 },
                onFinished: {
                    if continuousGlassInput { cornerRatio = Double(Int(cornerRatio * 20)) / 20 }
                    AppPrefs.shared.setGridCornerRatio(cornerRatio)
                },
                baseline: baselineCornerRatio
            )
            }
            if section == .all || section == .conflict {
            // 冲突课程样式 — 课表显示 Section 的下级分组: 子标题降级区分
            if section == .all {
                Text(L10n.t("settings_conflict_style"))
                    .font(SleepyTypography.labelMedium)
                    .foregroundColor(colors.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, SettingsLayout.descriptionGap)
            }
            conflictStylePicker
            conflictStyleSlider
            }
        }
        .onAppear { captureBaselines() }
    }

    private var conflictStylePicker: some View {
        // ← 原版本 ScheduleDisplayScreen.kt SegmentedSwitcher(options,
        //   selected = conflictStyle, containerColor = surfaceContainerHighest) +
        //   Modifier.fillMaxWidth(): Picker(.segmented) 无法 honor containerColor
        //   降对比与 thumb 弹簧, 换共享组件(PeriodHeaderSettingsScreen 同款)。
        //   原版本 无 height 覆盖 → 组件默认高度, 不外加 frame; 放不下时组件内改竖排。
        SettingsChoiceControl(
            options: [("stack", L10n.t("settings_conflict_stack")),
                      ("fold", L10n.t("settings_conflict_fold")),
                      ("rail", L10n.t("settings_conflict_rail"))],
            selected: conflictStyle,
            onSelect: { v in
                // ← 原 onSelect 内直写 AppPrefs.setConflictStyle, 无 onChange 回路
                conflictStyle = v
                AppPrefs.shared.setConflictStyle(v)
            }
        )
    }

    @ViewBuilder
    private var conflictStyleSlider: some View {
        switch conflictStyle {
        case "stack":
            DisplaySlider(
                label: L10n.t("settings_conflict_stack_inset"), value: $conflictStackInset,
                valueText: "\(Int(conflictStackInset))dp",
                range: AppPrefs.CONFLICT_TOP_INSET_RANGE.lowerBound...AppPrefs.CONFLICT_TOP_INSET_RANGE.upperBound,
                epsilon: 0.5,
                onValueChange: { conflictStackInset = continuousGlassInput ? $0 : $0.rounded() },
                onFinished: {
                    if continuousGlassInput { conflictStackInset = conflictStackInset.rounded() }
                    AppPrefs.shared.setConflictStackInset(conflictStackInset)
                },
                baseline: baselineConflictStackInset
            )
        case "rail":
            DisplaySlider(
                label: L10n.t("settings_conflict_rail_inset"), value: $conflictRailInset,
                valueText: "\(Int(conflictRailInset))dp",
                range: AppPrefs.CONFLICT_TOP_INSET_RANGE.lowerBound...AppPrefs.CONFLICT_TOP_INSET_RANGE.upperBound,
                epsilon: 0.5,
                onValueChange: { conflictRailInset = continuousGlassInput ? $0 : $0.rounded() },
                onFinished: {
                    if continuousGlassInput { conflictRailInset = conflictRailInset.rounded() }
                    AppPrefs.shared.setConflictRailInset(conflictRailInset)
                },
                baseline: baselineConflictRailInset
            )
        case "fold":
            DisplaySlider(
                label: L10n.t("settings_conflict_fold_size"), value: $conflictFoldSize,
                valueText: "\(Int(conflictFoldSize))dp",
                range: AppPrefs.CONFLICT_FOLD_SIZE_RANGE.lowerBound...AppPrefs.CONFLICT_FOLD_SIZE_RANGE.upperBound,
                epsilon: 0.5,
                onValueChange: { conflictFoldSize = continuousGlassInput ? $0 : $0.rounded() },
                onFinished: {
                    if continuousGlassInput { conflictFoldSize = conflictFoldSize.rounded() }
                    AppPrefs.shared.setConflictFoldSize(conflictFoldSize)
                },
                baseline: baselineConflictFoldSize
            )
        default:
            EmptyView()
        }
    }

    private func captureBaselines() {
        guard baselineGridScale == nil else { return }
        baselineGridScale = gridScale
        baselineWeekScale = weekScale
        baselineCornerRatio = cornerRatio
        baselineConflictStackInset = conflictStackInset
        baselineConflictRailInset = conflictRailInset
        baselineConflictFoldSize = conflictFoldSize
    }
}

// ← ScheduleDisplayGroups.kt DisplayBlock: 组内非标准行内容的内距; 标准设置行
//   (SettingToggleRow/DisplayModeOption)自带内距, 不能再套这一层。折叠卡
//   (SettingsCard)内经典/玻璃两种样式的左右内距都由卡片本身的 cardInset 提供,
//   这里只读外层的 settingsOptionRowInset 环境值(裸放在 SettingsCard 里时为 0,
//   放在 SettingsGroupedList/DisplaySettingsGroup 里时为 cardInset), 自己只再补
//   垂直 rowInset(12), 内部各行间距 cardGap(12)。
struct DisplayBlock<Content: View>: View {
    @Environment(\.settingsOptionRowInset) private var rowInset
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.cardGap) {
            content()
        }
        .padding(.horizontal, rowInset)
        .padding(.vertical, SettingsLayout.rowInset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ← ScheduleDisplayGroups.kt DisplayChoiceBlock: 卡片内的多选一, 标题、(可选)
//   说明、控件顺序固定。
struct DisplayChoiceBlock<Control: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    var description: String? = nil
    @ViewBuilder let control: () -> Control

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(title)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                if let description {
                    Text(description)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            control()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ← v1.1.0 课表显示页本体: 共同设置节(CommonDisplaySettings+公共页脚) +
//   视图专属设置节(周/网格折叠卡 → 节次表头导航行 → 冲突/节假日折叠卡, 顺序固定)。
//   四折叠卡默认全收起(rememberSaveable false 等价); 折叠态入独立键
//   settings_display_expanded_sections, 不污染其他页的 settings_expanded_sections。
struct ScheduleDisplayScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.localNavExtraBottomPadding) private var navExtra
    let onBack: () -> Void
    var viewModel: ScheduleViewModel? = nil
    init(onDismiss: @escaping () -> Void, viewModel: ScheduleViewModel? = nil) {
        self.onBack = onDismiss; self.viewModel = viewModel
    }
    init(onBack: @escaping () -> Void, viewModel: ScheduleViewModel? = nil) {
        self.onBack = onBack; self.viewModel = viewModel
    }

    @State private var expandedSections: Set<String> = DisplayExpandedSectionsStore.load()
    @State private var topScrolled = false
    @SleepyNavigationState private var showPeriodHeaders = false
    // v1.1.3 #576: 网格卡片文字(课程名/副信息)设置入口
    @SleepyNavigationState private var showGridTextSettings = false

    private func toggleSection(_ key: String) {
        if expandedSections.contains(key) { expandedSections.remove(key) }
        else { expandedSections.insert(key) }
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format("mine_schedule_settings"), scrolled: topScrolled, onBack: onBack)
            // 单滚动容器: 折叠/滚动不销毁滑杆进页基线(基线在 ScheduleDisplayContent @State)
            ScrollView {
                VStack(spacing: SettingsLayout.cardGap) {
                    SettingsSection(title: L10n.format("settings_appearance_common"), first: true) {
                        CommonDisplaySettings(viewModel: viewModel,
                                              expandedSections: $expandedSections,
                                              onToggleSection: toggleSection)
                        SettingsFooter(L10n.format("settings_display_shared_footer"))
                    }
                    SettingsSection(title: L10n.format("settings_display_views_section")) {
                        VStack(spacing: SettingsLayout.cardGap) {
                            SettingsCard(title: L10n.format("settings_start_view_full"),
                                         expanded: expandedSections.contains("week"),
                                         onToggle: { toggleSection("week") }) {
                                WeekDisplaySettings()
                            }
                            SettingsCard(title: L10n.format("settings_start_view_cards"),
                                         expanded: expandedSections.contains("grid"),
                                         onToggle: { toggleSection("grid") }) {
                                GridDisplaySettings()
                            }
                            AppearanceNavigationRow(title: L10n.format("appearance_period_header"),
                                                    onClick: { showPeriodHeaders = true })
                                .accessibilityIdentifier("settings_period_header")
                            AppearanceNavigationRow(title: L10n.t("grid_text_title"),
                                                    onClick: { showGridTextSettings = true })
                                .accessibilityIdentifier("settings_grid_text")
                            SettingsCard(title: L10n.format("settings_conflict_style"),
                                         expanded: expandedSections.contains("conflict"),
                                         onToggle: { toggleSection("conflict") }) {
                                // SettingsCard 的展开内容已经自带卡面内距和背景色,
                                // 这里不再套 DisplaySettingsGroup 的那一层卡, 避免卡中卡;
                                // 内容本身不再贴卡边, 改用 DisplayBlock 自带内距(对齐安卓)。
                                DisplayBlock {
                                    ScheduleDisplayContent(section: .conflict)
                                }
                            }
                            SettingsCard(title: L10n.format("settings_appearance_holidays"),
                                         expanded: expandedSections.contains("holiday"),
                                         onToggle: { toggleSection("holiday") }) {
                                HolidayDisplaySettings()
                            }
                        }
                    }
                }
                .padding(.horizontal, SettingsLayout.pageInset)
                .padding(.top, SettingsLayout.pageInset)
                .padding(.bottom, 24 + navExtra)
                .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            }
            .coordinateSpace(name: SettingsTopBarScrollProbe.space)
        }
        .background(colors.background)
        .navigationBarHidden(true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("schedule_display_settings")
        .onChange(of: expandedSections) { DisplayExpandedSectionsStore.save($0) }
        .sleepyNavigationPage(isPresented: $showPeriodHeaders, changes: _showPeriodHeaders.changes, canvas: {
            colors.background.ignoresSafeArea()
        }) {
            PeriodHeaderSettingsScreen(onBack: { showPeriodHeaders = false })
        }
        .sleepyNavigationPage(isPresented: $showGridTextSettings, changes: _showGridTextSettings.changes, canvas: {
            colors.background.ignoresSafeArea()
        }) {
            GridTextSettingsScreen(onBack: { showGridTextSettings = false })
        }
    }
}

// ← CommonDisplaySettings(ScheduleDisplayGroups.kt L73-245): 共同设置内容体,
//   自带全部偏好状态(与安卓 remember 逐一对应); 读写仍走 AppPrefs 既有键。
//   viewModel 为 iOS 侧等价接线: 最近有课日开关/触发/范围变更后重算周视图
//   (安卓在 VM 层收集 prefs 流重算, iOS 显式调用, 行为不变)。
struct CommonDisplaySettings: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.settingsOptionRowInset) private var rowInset
    var viewModel: ScheduleViewModel? = nil
    @Binding var expandedSections: Set<String>
    let onToggleSection: (String) -> Void

    // 显式 init: 私有存储属性会把合成 memberwise init 降为 private, 显式保 internal。
    init(viewModel: ScheduleViewModel? = nil,
         expandedSections: Binding<Set<String>>,
         onToggleSection: @escaping (String) -> Void) {
        self.viewModel = viewModel
        self._expandedSections = expandedSections
        self.onToggleSection = onToggleSection
    }

    @State private var startView: String = AppPrefs.shared.getStartView()
    @State private var showViewSwitcher: Bool = AppPrefs.shared.isShowViewSwitcher()
    @State private var visibleDays: Set<Int> = AppPrefs.shared.getVisibleDays()
    @State private var showDate: Bool = AppPrefs.shared.isShowDate()
    @State private var displayMode: String = AppPrefs.shared.getDisplayMode()
    @State private var nearestBusyDay = AppPrefs.shared.isNearestBusyDay()
    @State private var nearestTrigger = AppPrefs.shared.getNearestBusyDayTrigger()
    @State private var nearestSchedule = AppPrefs.shared.isNearestBusyDaySchedule()
    @State private var nearestToday = AppPrefs.shared.isNearestBusyDayToday()
    @State private var nearestWidgetToday = AppPrefs.shared.isNearestBusyDayWidgetToday()
    @State private var nearestWidgetTwoDay = AppPrefs.shared.isNearestBusyDayWidgetTwoDay()
    @State private var nearestWidgetWeekGrid = AppPrefs.shared.isNearestBusyDayWidgetWeekGrid()
    @State private var nearestWidgetWeekList = AppPrefs.shared.isNearestBusyDayWidgetWeekList()
    private let prefs = AppPrefs.shared

    private func refreshWidgets() { WidgetCenter.shared.reloadAllTimelines() }

    var body: some View {
        VStack(spacing: SettingsLayout.cardGap) {
            startViewCard
            DisplaySettingsGroup {
                SettingToggleRow(label: L10n.format("settings_show_view_switcher"),
                                 checked: showViewSwitcher, showTopSeparator: false) {
                    showViewSwitcher = $0; prefs.setShowViewSwitcher($0)
                }
            }
            visibleDaysCard
            DisplaySettingsGroup {
                SettingToggleRow(label: L10n.format("settings_appearance_header_date"),
                                 subtitle: L10n.format("settings_appearance_header_date_sub"),
                                 checked: showDate, showTopSeparator: false) {
                    showDate = $0; prefs.setShowDate($0); refreshWidgets()
                }
            }
            displayModeCard
            nearestBusyDayGroup
        }
    }

    private var startViewCard: some View {
        SettingsFlatCard(title: L10n.format("settings_appearance_default_view"),
                         subtitle: L10n.format("settings_appearance_default_view_sub"),
                         options: [
                             L10n.format("settings_start_view_full"),
                             L10n.format("settings_start_view_cards"),
                             L10n.format("tab_today")
                         ],
                         selectedIndex: Binding(get: {
                             switch startView {
                             case "full": return 0
                             case "today": return 2
                             default: return 1
                             }
                         }, set: {
                             switch $0 {
                             case 0: startView = "full"
                             case 2: startView = "today"
                             default: startView = "cards"
                             }
                             prefs.setStartView(startView)
                         }))
    }

    // ← 显示星期折叠卡: 玻璃态说明走 SettingsFooter, classic 走 bodySmall;
    //   七天 = SettingToggleRow(showTopSeparator = day > 1), 至少留 1 天守卫不变。
    private var visibleDaysCard: some View {
        SettingsCard(title: L10n.format("settings_visible_days"),
                     expanded: expandedSections.contains("visibleDays"),
                     onToggle: { onToggleSection("visibleDays") }) {
            VStack(alignment: .leading, spacing: 0) {
                // ← 对齐安卓: 两种界面风格共用同一条说明文字, 只补水平内距,
                //   不再按 uiStyle 分叉成 SettingsFooter/纯文字两条路径。
                Text(L10n.format("settings_visible_days_sub"))
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                    .padding(.horizontal, rowInset)
                ForEach(1...7, id: \.self) { day in
                    // classicRowTap: 旧 VisibleDayRow 两态整行点击通路恢复
                    // (2026-10 XCUITest「点可见日行」修复不随迁移丢失)。
                    SettingToggleRow(label: DateUtils.localizedDay(day),
                                     checked: visibleDays.contains(day),
                                     showTopSeparator: day > 1,
                                     classicRowTap: true) { selected in
                        let next = selected ? visibleDays.union([day]) : visibleDays.subtracting([day])
                        guard !next.isEmpty else { return }
                        visibleDays = next
                        prefs.setVisibleDays(next)
                        refreshWidgets()
                    }
                }
            }
        }
    }

    // 课程时间显示: 节次 / 时间 — ← SettingsFlatCard(标题行右侧 tab)
    private var displayModeCard: some View {
        SettingsFlatCard(
            title: L10n.format("settings_display_mode"),
            subtitle: L10n.format("settings_appearance_time_scope"),
            options: [
                L10n.format("settings_display_node"),
                L10n.format("settings_display_time")
            ],
            selectedIndex: Binding(
                get: { displayMode == "time" ? 1 : 0 },
                set: { idx in
                    let v = idx == 1 ? "time" : "node"
                    guard v != displayMode else { return }
                    displayMode = v
                    prefs.setDisplayMode(v)
                    refreshWidgets()
                }
            ),
            onSelect: { _ in }
        )
    }

    // ← 最近有课日: 主开关 + 展开区(触发二档分段夹两条 0.5 分隔线 + 六范围开关)。
    //   v1.1.0 触发器不再是嵌套 SettingsFlatCard, 而是 Text+SegmentedSwitcher+说明行。
    // @MainActor: 本计算属性内直接调用 viewModel(@MainActor) 方法, 不像 body 那样
    // 能从 View 协议见证推断隔离域, 需显式标注(否则 release 工具链按非隔离闭包报错)。
    @MainActor
    private var nearestBusyDayGroup: some View {
        DisplaySettingsGroup {
            SettingToggleRow(label: L10n.format("settings_nearest_busy_day"),
                             subtitle: L10n.format("settings_nearest_busy_day_sub"),
                             checked: nearestBusyDay, showTopSeparator: false) {
                nearestBusyDay = $0; prefs.setNearestBusyDay($0)
                viewModel?.recalculateWeekDisplay(); refreshWidgets()
            }
            if nearestBusyDay {
                // ← 这两条是安卓 HorizontalDivider(固定 dividerInset=16), 不随
                //   settingsOptionRowInset 环境值走, 与 MaterialRowSeparator 不同。
                Rectangle()
                    .fill(colors.outlineVariant.opacity(0.5))
                    .frame(height: 1)
                    .padding(.horizontal, SettingsLayout.dividerInset)
                DisplayBlock {
                    DisplayChoiceBlock(title: L10n.format("settings_nearest_busy_day_trigger"),
                                       description: L10n.format("settings_nearest_busy_day_trigger_sub")) {
                        SettingsChoiceControl(
                            options: [(NearestBusyDayTrigger.afterClasses, L10n.format("settings_nearest_busy_day_trigger_after_classes")),
                                      (NearestBusyDayTrigger.emptyDay, L10n.format("settings_nearest_busy_day_trigger_empty_day"))],
                            selected: nearestTrigger == .emptyDay ? .emptyDay : .afterClasses,
                            onSelect: { next in
                                guard next != nearestTrigger else { return }
                                nearestTrigger = next
                                prefs.setNearestBusyDayTrigger(next)
                                viewModel?.recalculateWeekDisplay(); refreshWidgets()
                            })
                    }
                }
                Rectangle()
                    .fill(colors.outlineVariant.opacity(0.5))
                    .frame(height: 1)
                    .padding(.horizontal, SettingsLayout.dividerInset)
                SettingToggleRow(label: L10n.format("settings_nearest_busy_day_scope_schedule"),
                                 checked: nearestSchedule, showTopSeparator: false) {
                    nearestSchedule = $0; prefs.setNearestBusyDaySchedule($0)
                    viewModel?.recalculateWeekDisplay()
                }
                SettingToggleRow(label: L10n.format("settings_nearest_busy_day_scope_today"),
                                 checked: nearestToday) {
                    nearestToday = $0; prefs.setNearestBusyDayToday($0)
                    viewModel?.recalculateWeekDisplay()
                }
                SettingToggleRow(label: L10n.format("settings_nearest_busy_day_scope_widget_today"),
                                 checked: nearestWidgetToday) {
                    nearestWidgetToday = $0; prefs.setNearestBusyDayWidgetToday($0); refreshWidgets()
                }
                SettingToggleRow(label: L10n.format("settings_nearest_busy_day_scope_widget_twoday"),
                                 checked: nearestWidgetTwoDay) {
                    nearestWidgetTwoDay = $0; prefs.setNearestBusyDayWidgetTwoDay($0); refreshWidgets()
                }
                SettingToggleRow(label: L10n.format("settings_nearest_busy_day_scope_widget_weekgrid"),
                                 subtitle: L10n.format("settings_nearest_busy_day_scope_widget_weekgrid_sub"),
                                 checked: nearestWidgetWeekGrid) {
                    nearestWidgetWeekGrid = $0; prefs.setNearestBusyDayWidgetWeekGrid($0); refreshWidgets()
                }
                SettingToggleRow(label: L10n.format("settings_nearest_busy_day_scope_widget_weeklist"),
                                 checked: nearestWidgetWeekList) {
                    nearestWidgetWeekList = $0; prefs.setNearestBusyDayWidgetWeekList($0); refreshWidgets()
                }
            }
        }
    }
}

// ← WeekDisplaySettings(ScheduleDisplayGroups.kt L248-287): 周视图内容体,
//   自带折叠卡(SettingsCard)卡面; 顺序 = 周缩放滑杆 →
//   双列开关 → (条件)双列模式两单选 → 隐藏空日 → 别名。
struct WeekDisplaySettings: View {
    @State private var twoColumn: Bool = AppPrefs.shared.isWeekTwoColumn()
    @State private var twoColumnMode: String = AppPrefs.shared.getWeekTwoColumnMode()
    @State private var hideEmpty: Bool = AppPrefs.shared.isWeekHideEmptyDays()
    @State private var useAlias: Bool = AppPrefs.shared.isWeekUseAlias()
    private let prefs = AppPrefs.shared

    var body: some View {
        // SettingsCard(settings_start_view_full)已经给展开内容垫了卡面内距和背景,
        // 这里不再套 DisplaySettingsGroup 的那一层卡, 避免卡中卡; 行距改 0, 各行
        // (DisplayBlock/SettingToggleRow/DisplayModeOption)各自带内距, 不再外加。
        VStack(alignment: .leading, spacing: 0) {
            DisplayBlock {
                ScheduleDisplayContent(section: .week)
            }
            SettingToggleRow(label: L10n.format("settings_week_two_column"),
                             checked: twoColumn, showTopSeparator: false) {
                twoColumn = $0; prefs.setWeekTwoColumn($0)
            }
            if twoColumn {
                DisplayModeOption(label: L10n.format("settings_week_two_column_days"),
                                  subtitle: "", selected: twoColumnMode == "days",
                                  showTopSeparator: false) {
                    twoColumnMode = "days"; prefs.setWeekTwoColumnMode("days")
                }
                DisplayModeOption(label: L10n.format("settings_week_two_column_balance"),
                                  subtitle: "", selected: twoColumnMode == "balance") {
                    twoColumnMode = "balance"; prefs.setWeekTwoColumnMode("balance")
                }
            }
            SettingToggleRow(label: L10n.format("settings_week_hide_empty"), checked: hideEmpty) {
                hideEmpty = $0; prefs.setWeekHideEmptyDays($0)
            }
            SettingToggleRow(label: L10n.format("settings_week_alias"), checked: useAlias) {
                useAlias = $0; prefs.setWeekUseAlias($0)
            }
        }
    }
}

// ← GridDisplaySettings(ScheduleDisplayGroups.kt L290-372): 网格内容体, 顺序 =
//   网格缩放/圆角滑杆 → 副信息标签+三档分段 → 别名 → 高级实验标题 → 实验开关组。
struct GridDisplaySettings: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.settingsOptionRowInset) private var rowInset
    @State private var subInfo: String = AppPrefs.shared.getGridSubInfo()
    @State private var useAlias: Bool = AppPrefs.shared.isGridUseAlias()
    private let prefs = AppPrefs.shared

    private func refreshWidgets() { WidgetCenter.shared.reloadAllTimelines() }

    var body: some View {
        // SettingsCard(settings_start_view_cards)已经给展开内容垫了卡面内距和背景,
        // 这里不再套 DisplaySettingsGroup 的那一层卡, 避免卡中卡; 行距改 0, 各行
        // (DisplayBlock/SettingToggleRow)各自带内距, 不再外加; 两种界面风格共用
        // 同一条分隔线+说明文字结构, 不再分支(对齐安卓, 也少一组没人需要的分叉)。
        VStack(alignment: .leading, spacing: 0) {
            DisplayBlock {
                ScheduleDisplayContent(section: .grid)
                DisplayChoiceBlock(title: L10n.format("settings_grid_sub_info")) {
                    SettingsChoiceControl(
                        options: [("room", L10n.format("settings_grid_sub_room")),
                                  ("teacher", L10n.format("settings_grid_sub_teacher")),
                                  ("none", L10n.format("settings_grid_sub_none"))],
                        selected: subInfo,
                        onSelect: { v in
                            guard v != subInfo else { return }
                            subInfo = v
                            prefs.setGridSubInfo(v)
                            refreshWidgets()
                        },
                        accessibilityTitle: L10n.format("settings_grid_sub_info"))
                }
            }
            SettingToggleRow(label: L10n.format("settings_grid_alias"),
                             checked: useAlias, showTopSeparator: false) {
                useAlias = $0; prefs.setGridUseAlias($0)
            }
            Rectangle()
                .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
                .frame(height: 1)
            Text(L10n.format("settings_appearance_advanced_experimental"))
                .font(SettingsLayout.descriptionStyle)
                .foregroundColor(colors.onSurfaceVariant)
                .padding(.horizontal, rowInset)
                .padding(.top, SettingsLayout.rowInset)
            GridLabSettings(refreshWidgets: refreshWidgets)
        }
    }
}

// ← GridDisplaySettings 高级实验组(原 GeneralSettingsScreen.LabSection 迁入,
//   控件与读写逐项不变; vertPunct 死状态未随迁 — 安卓 GridDisplaySettings 无此控件,
//   iOS 原实现也只读不显, 偏好键本身保留在 AppPrefs 不动)。
struct GridLabSettings: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.settingsOptionRowInset) private var rowInset
    let refreshWidgets: () -> Void

    @State private var gridAdaptiveHeight: Bool = AppPrefs.shared.isGridAdaptiveHeight()
    @State private var gridPinchZoom: Bool = AppPrefs.shared.isGridPinchZoom()
    @State private var autoHideEmptyEvening: Bool = AppPrefs.shared.isGridAutoHideEmptyEvening()
    @State private var eveningStart: String = AppPrefs.shared.getGridEveningStart()
    @State private var gridShowSeparators: Bool = AppPrefs.shared.isGridShowSeparators()
    @State private var gridLongBreakSpacing: Bool = AppPrefs.shared.isGridLongBreakSpacing()

    private let prefs = AppPrefs.shared

    var body: some View {
        // 行距改 0, 这组实验开关与 GridDisplaySettings 的其余行同属一个零间距序列,
        // 每行自带 rowInset 垂直内距(对齐安卓 GridDisplaySettings 同级平铺结构)。
        VStack(alignment: .leading, spacing: 0) {
            SettingToggleRow(label: L10n.format("settings_grid_adaptive_height"),
                             subtitle: L10n.format("settings_grid_adaptive_height_sub"),
                             checked: gridAdaptiveHeight) {
                gridAdaptiveHeight = $0
                prefs.setGridAdaptiveHeight($0)
            }
            SettingToggleRow(label: L10n.format("settings_grid_pinch_zoom"),
                             subtitle: L10n.format("settings_grid_pinch_zoom_sub"),
                             checked: gridPinchZoom) {
                gridPinchZoom = $0
                prefs.setGridPinchZoom($0)
            }
            SettingToggleRow(label: L10n.format("settings_grid_auto_hide_evening"),
                             subtitle: L10n.format("settings_grid_auto_hide_evening_sub"),
                             checked: autoHideEmptyEvening) {
                autoHideEmptyEvening = $0
                prefs.setGridAutoHideEmptyEvening($0)
            }
            if autoHideEmptyEvening {
                HStack(spacing: 12) {
                    Text(L10n.format("settings_grid_evening_start"))
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    TimePickerField(
                        value: eveningStart,
                        onValueChange: {
                            eveningStart = $0
                            prefs.setGridEveningStart($0)
                        },
                        label: ""
                    )
                    .frame(width: 150)
                }
                .padding(.horizontal, rowInset)
                .padding(.vertical, 8)
            }
            SettingToggleRow(label: L10n.format("settings_grid_show_separators"),
                             subtitle: L10n.format("settings_appearance_separator_scope"),
                             checked: gridShowSeparators) {
                gridShowSeparators = $0
                prefs.setGridShowSeparators($0)
                refreshWidgets()
            }
            SettingToggleRow(label: L10n.format("settings_grid_long_break_spacing"),
                             subtitle: L10n.format("settings_appearance_break_scope"),
                             checked: gridLongBreakSpacing) {
                gridLongBreakSpacing = $0
                prefs.setGridLongBreakSpacing($0)
                refreshWidgets()
            }
        }
    }
}

// ← rememberSaveable(weekExpanded/gridExpanded/conflictExpanded/holidayExpanded 默认 false)
//   的 iOS 等价: 沿用 SettingsExpandedSectionsStore 先例(变更即落 sleepy_prefs, 跨启动保真),
//   键空间独立(本页四折叠卡专用), 默认空集 = 全收起。
enum DisplayExpandedSectionsStore {
    static let KEY = "settings_display_expanded_sections"

    static func load() -> Set<String> {
        Set(AppPrefs.shared.sharedBackedStore.stringArray(forKey: KEY) ?? [])
    }

    static func save(_ sections: Set<String>) {
        AppPrefs.shared.sharedBackedStore.set(sections.sorted(), forKey: KEY)
    }
}

/// A read-only production grid, shown before the controls it explains.
struct ScheduleSettingsPreview: View {
    @Environment(\.localWakeUpColors) private var colors
    let viewModel: ScheduleViewModel?
    @State private var revision = 0
    var body: some View {
        let sample = WidgetGallerySampleData.make()
        let state = viewModel?.state
        let courses = state?.currentWeekCourses ?? sample.week.days.flatMap(\.courses)
        let timeJson = state?.effectiveCurrentTable?.timeJson ?? sample.week.days.first?.timeJson ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.format("course_color_preview")).font(SettingsLayout.cardTitleStyle)
            CardsGridView(courses: courses, timeSlots: TimeTableUtils.renderSlots(timeJson: timeJson),
                          timeJson: timeJson, visibleDays: AppPrefs.shared.getVisibleDays(),
                          showDate: AppPrefs.shared.isShowDate(),
                          startDate: state?.currentTable?.startDate ?? "",
                          currentWeek: state?.selectedWeek ?? 1, onCourseClick: { _ in })
                .frame(height: 250).clipped().allowsHitTesting(false).accessibilityHidden(true)
        }
        .padding(12).background(colors.surfaceContainer).cornerRadius(SleepyShapes.large)
        .id(revision)
        .accessibilityIdentifier("settings_display_preview")
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            revision &+= 1
        }
        .onReceive(viewModel?.objectWillChange.eraseToAnyPublisher() ?? Empty<Void, Never>().eraseToAnyPublisher()) { _ in
            revision &+= 1
        }
    }
}

private struct DisplaySlider: View {
    @Environment(\.localWakeUpColors) private var colors
    let label: String
    @Binding var value: Double  // 直接绑定父 view 的 @State;回写量化值,滑块与标签同步
    let valueText: String
    let range: ClosedRange<Double>
    // ← v1.1.0 epsilon 显式传 baselineTolerance: 百分比杆 0.025、dp 杆 0.5,
    //   不再用组件默认的 range 跨度×0.025(dp 杆跨度 16/20 时默认容差过窄)。
    var epsilon: Double = 0.025
    let onValueChange: (Double) -> Void
    let onFinished: () -> Void
    /// 进页初值；nil 时不显示幽灵标记。
    var baseline: Double? = nil

    var body: some View {
        VStack(spacing: SettingsLayout.descriptionGap) {
            // ← v1.1.0 DisplaySlider 标签行: label 左(weight 1f) + valueText 右, 两元素同 itemStyle
            HStack {
                Text(label)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(valueText)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            NativeBaselineSlider(value: value, range: range, baseline: baseline,
                                 label: label, valueText: valueText,
                                 onValueChange: onValueChange, onFinished: onFinished,
                                 baselineTolerance: epsilon)
                .frame(height: 44)
        }
    }
}
