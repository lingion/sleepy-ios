// WidgetEditScreen.swift — ← ui/screen/widget/WidgetEditScreen.kt
//   + WidgetEditSection.kt + WidgetEditScheduleSection.kt (三文件合一, 职责分区注释保留)。
// 逐 widget 编辑页: 选这个小组件呈现哪张课表。改绑定写 WidgetBindingStore 并触发
// WidgetCenter.reloadAllTimelines (← WidgetUpdater.notifyDataChanged), 桌面即时重绘。
//
// 平台差异(差异表#8): 原版本 widgetId:Int → iOS kind:String (粒度 per-kind,
// 见 WidgetBindingStore.swift 头注); section 扩展点等价物见下方注释块。

import SwiftUI
import WidgetKit

// ← WidgetEditScope: 传给每个 section 的状态 + 选择回调 (tableId nil = 清绑定回默认)
//   issue#26: useAlias/onUseAliasChange — widget 场景 课程名显示 原名/别名 (全局一档);
//   默认参数兜底, 旧构造点(未传)不破编译。
//   设计 §6 (v1.0.60 对齐): receiverSimpleName → iOS 无 receiver, 等价族信息 =
//   WidgetKit family (小/中/大); scrollEnabled / compactTodayFirst — per-kind 一档
//   (差异表#8: 原版本 per-widgetId → iOS per-kind)。
struct WidgetEditScope {
    let kind: String
    let currentBinding: Int64?
    let availableTables: [TimeTableEntity]
    let onSelectTable: (Int64?) -> Void
    var useAlias: Bool = false
    var onUseAliasChange: (Bool) -> Void = { _ in }
    // ← 设计 §6: family = 族判断依据(系统小=原版本「· 小」变体); nil = 未知
    var family: WidgetFamily? = nil
    // ← 强制滚动(实验) — 本 kind 一档, 默认 false = FIXED 固定窗口
    var scrollEnabled: Bool = false
    var onScrollEnabledChange: (Bool) -> Void = { _ in }
    // ← 最小档三天窗口 — 本 kind 一档 (仅系统小 family 显示); true = 今日居第一位
    var compactTodayFirst: Bool = true
    var onCompactTodayFirstChange: (Bool) -> Void = { _ in }
    var wideGridSettings: WeekGridWideSettings = WeekGridWideSettings()
    var onWideGridSettingsChange: (WeekGridWideSettings) -> Void = { _ in }
    // ← v1.1.0 #510: 逐 kind 外观 + 全局自定义色板 (回调写 WidgetAppearanceStore + reload)
    var appearance: WidgetAppearance = WidgetAppearance()
    var onAppearanceChange: (WidgetAppearance) -> Void = { _ in }
    var customBackgroundColors: [String] = []
    var onAddCustomBackgroundColor: (String) -> Void = { _ in }
    var onRemoveCustomBackgroundColor: (String) -> Void = { _ in }
}

// ← WidgetEditSection.kt 的协议扩展点在 SwiftUI 下不成立(existential View 不能做
//   ForEach 内容, Xcode14/Swift5.8)。等价扩展点 = 本文件直接加同级 section struct +
//   WidgetEditScreen.sections 里加一项 — 与 原版本 "新文件+列表加一项" 同构。
//   当前两节 (WidgetEditScheduleSection + WidgetEditAliasSection), 保持直连组合。

// ← WidgetEditViewModel.reload / setBinding / setUseAlias 的取数与落库序列:
//   availableTables = 有课的表 (← WidgetEditCore.filterAvailableTables, 保序)
//   currentBinding = WidgetEditCore.displayBinding(WidgetBindingStore.get(kind))
//   (← vm.reload L72-74: 首装哨兵 0/非正值 → nil = 「默认」行选中, 非「无选中」);
//   选择回调写库 + WidgetCenter 通知。
//   useAlias = AppPrefs.isWidgetUseAlias; 切换回调写库(set 内已刷 timeline)。
func makeWidgetEditScope(kind: String,
                         family: WidgetFamily? = nil,
                         onSelect: @escaping (Int64?) -> Void,
                         onUseAliasChange: @escaping (Bool) -> Void = { _ in },
                         onScrollEnabledChange: @escaping (Bool) -> Void = { _ in },
                         onCompactTodayFirstChange: @escaping (Bool) -> Void = { _ in },
                         onWideGridSettingsChange: @escaping (WeekGridWideSettings) -> Void = { _ in },
                         onAppearanceChange: @escaping (WidgetAppearance) -> Void = { _ in },
                         onAddCustomBackgroundColor: @escaping (String) -> Void = { _ in },
                         onRemoveCustomBackgroundColor: @escaping (String) -> Void = { _ in }) -> WidgetEditScope {
    let repo = WidgetLoader.makeRepo()
    let all = repo.map { (try? $0.getAllTables()) ?? [] } ?? []
    var available: [TimeTableEntity] = []
    for table in all {
        let count = ((try? repo?.getCourses(table.id)) ?? []).count
        if count > 0 {
            available.append(table)
        }
    }
    return WidgetEditScope(
        kind: kind,
        currentBinding: WidgetEditCore.displayBinding(WidgetBindingStore.get(kind)),
        availableTables: available,
        onSelectTable: onSelect,
        useAlias: AppPrefs.shared.isWidgetUseAlias(),
        onUseAliasChange: onUseAliasChange,
        family: family,
        // ← 迁移语义: 显式值 ?: 旧全局 — 显式值由 per-kind store 持有, 旧全局
        //   走 AppPrefs (compact 默认 true, scroll 默认 false, 与原实现一致)。
        //   三天窗口 (WidgetCompactWindow.swift) + 滚动 (WidgetScrollStore.swift)
        //   已在 v1.0.60 落位, 本节仅接 store 接口。
        scrollEnabled: WidgetScrollStore.isScrollEnabled(kind: kind),
        onScrollEnabledChange: onScrollEnabledChange,
        compactTodayFirst: WidgetCompactWindowStore.isTodayFirst(kind),
        onCompactTodayFirstChange: onCompactTodayFirstChange,
        wideGridSettings: WeekGridWideSettingsStore.read(kind: kind),
        onWideGridSettingsChange: onWideGridSettingsChange,
        appearance: WidgetAppearanceStore.read(kind),
        onAppearanceChange: onAppearanceChange,
        customBackgroundColors: WidgetAppearanceStore.readCustomColors(),
        onAddCustomBackgroundColor: onAddCustomBackgroundColor,
        onRemoveCustomBackgroundColor: onRemoveCustomBackgroundColor
    )
}

func applyWidgetBinding(kind: String, tableId: Int64?) {
    if let id = tableId {
        WidgetBindingStore.put(kind, tableId: id)
    } else {
        WidgetBindingStore.remove(kind)
    }
    WidgetCenter.shared.reloadAllTimelines()
}

struct WidgetEditScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.localNavExtraBottomPadding) private var navExtra
    let kind: String
    // ← 设计 §6: family(系统小/中/大) = 原 receiverSimpleName 的 iOS 等价族信息,
    //   由管理页 WidgetInfo.family 传入 (nil = 未知, 族门控节按各自规则处理)
    var family: WidgetFamily? = nil
    let onDismiss: () -> Void

    // ← state: currentBinding + availableTables (选完 reload, 选中态即时切换)
    @State private var scope: WidgetEditScope?

    @State private var topScrolled = false

    // ← sections: 后续 per-widget 见本文件头注 (SwiftUI 扩展点等价物)
    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format("widget_edit_title"), scrolled: topScrolled, onBack: onDismiss)
            ScrollView {
                LazyVStack(spacing: SettingsLayout.sectionGap) {
                    if let s = scope {
                        // 仅呈现 WidgetKit 渲染实际消费的设置。
                        // 预览置顶不变量 (#533, ← 安卓 sections buildList 注释): 带预览图的
                        // 分区永远排在所有交互控件之前 — 宽网格族预览在 WideGrid 分区,
                        // 其余 kind 预览在 Appearance 分区头部, 两者互斥, 谁承载预览谁先上。
                        if WidgetEditWideGridSection.appliesTo(kind: s.kind) {
                            WidgetEditWideGridSection(scope: s)
                        }
                        WidgetEditAppearanceSection(scope: s)
                        WidgetEditScheduleSection(scope: s)
                        WidgetEditAliasSection(scope: s)
                        WidgetEditCompactWindowSection(scope: s)
                    }
                }
                .padding(SettingsLayout.pageInset)
                .padding(.bottom, navExtra)
                .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            }
            .coordinateSpace(name: SettingsTopBarScrollProbe.space)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(colors.background)
        .onAppear {
            reloadScope()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("widget_edit_screen_\(kind)")
    }

    // ← vm.reload(): 选完/切完重读 scope, 选中态即时切换 — 全部回调同走"写库 + 重读"管线
    private func reloadScope() {
        scope = makeWidgetEditScope(
            kind: kind,
            family: family,
            onSelect: { tableId in
                applyWidgetBinding(kind: kind, tableId: tableId)
                reloadScope()
            },
            onUseAliasChange: { v in
                // ← vm.setUseAlias: 写 AppPrefs(内部已 WidgetCenter 全量刷) + reload
                AppPrefs.shared.setWidgetUseAlias(v)
                reloadScope()
            },
            onScrollEnabledChange: { v in
                // ← vm.setScrollEnabled: 写 per-kind store + reload + 全量重推
                //   (评审 #25: 否则「看着没生效」)
                WidgetScrollStore.setScrollEnabled(kind: kind, enabled: v)
                WidgetCenter.shared.reloadAllTimelines()
                reloadScope()
            },
            onCompactTodayFirstChange: { v in
                // ← vm.setCompactTodayFirst: 与 setScrollEnabled 同管线
                WidgetCompactWindowStore.setTodayFirst(kind, v)
                WidgetCenter.shared.reloadAllTimelines()
                reloadScope()
            },
            onWideGridSettingsChange: { settings in
                WeekGridWideSettingsStore.write(settings, kind: kind)
                WidgetCenter.shared.reloadTimelines(ofKind: kind)
                reloadScope()
            },
            onAppearanceChange: { appearance in
                // ← vm.setAppearance: 写 Store + 全量刷 widget + 重读
                WidgetAppearanceStore.write(kind, appearance)
                WidgetCenter.shared.reloadAllTimelines()
                reloadScope()
            },
            onAddCustomBackgroundColor: { hex in
                // ← vm.addCustomBackgroundColor: normalize → 入色板 → 选中该色
                // (0% 透明时抬到 85, 否则选色后仍全透明「看着没生效」)。
                guard let normalized = WidgetAppearanceCore.normalizeHex(hex) else { return }
                WidgetAppearanceStore.addCustomColor(normalized)
                var next = WidgetAppearanceStore.read(kind)
                next.backgroundColorHex = normalized
                if next.opacity == 0 { next.opacity = 85 }
                WidgetAppearanceStore.write(kind, next)
                WidgetCenter.shared.reloadAllTimelines()
                reloadScope()
            },
            onRemoveCustomBackgroundColor: { hex in
                // ← vm.removeCustomBackgroundColor: 移出色板; 当前选中该色 → 回跟随主题。
                guard let normalized = WidgetAppearanceCore.normalizeHex(hex) else { return }
                WidgetAppearanceStore.removeCustomColor(normalized)
                let current = WidgetAppearanceStore.read(kind)
                if let selected = current.backgroundColorHex,
                   selected.caseInsensitiveCompare(normalized) == .orderedSame {
                    var next = current
                    next.backgroundColorHex = nil
                    WidgetAppearanceStore.write(kind, next)
                    WidgetCenter.shared.reloadAllTimelines()
                }
                reloadScope()
            }
        )
    }
}

// ← WidgetEditAppearanceSection.kt (v1.1.0 #510 + #533 预览置顶): "小组件外观" 分区 —
//   实时预览 + 背景不透明度滑杆 (幽灵基线) + 底色板 (默认主题/5 预设/自定义) +
//   Today/TwoDay 样式开关 + 恢复默认外观。全部注册 kind 显示 (背景项);
//   宽网格族的预览由 WidgetEditWideGridSection 承载, 本节不重复画预览。
//   non-private: 门控纯函数与预览采样供 SleepyTests 锁死 (同 CompactWindowSection 先例)。
struct WidgetEditAppearanceSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let scope: WidgetEditScope

    // 拖动中的实时不透明度 (预览消费此值而非 Store 旧值); nil = 未拖动, 用 scope 值。
    @State private var liveOpacity: Int? = nil
    // 幽灵基线: 进页按 kind 采样一次 Store, 绝不接落库 setter (← opacityBaseline
    // remember(widgetId) 契约; 拖动即落库会让 scope.appearance.opacity 跟着当前值跑)。
    @State private var opacityBaseline: Int? = nil
    @State private var showColorPicker = false
    @State private var previewToday: WidgetData? = nil
    @State private var previewTwoDay: TwoDayData? = nil
    @State private var previewWeek: WeekData? = nil
    @State private var previewCardWidth: CGFloat = 0

    static func appliesTo(kind: String) -> Bool { WidgetAppearanceScope.appliesTo(kind: kind) }

    private var liveAppearance: WidgetAppearance {
        var a = scope.appearance
        if let liveOpacity { a.opacity = liveOpacity }
        return a
    }

    private var standardPreview: Bool { WidgetAppearanceScope.supportsStyleToggles(kind: scope.kind) }
    private var wideGridPreview: Bool { WidgetEditWideGridSection.appliesTo(kind: scope.kind) }

    var body: some View {
        if Self.appliesTo(kind: scope.kind) {
            VStack(alignment: .leading, spacing: SettingsLayout.headerGap) {
                Text(L10n.format("widget_appearance_section_title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colors.onSurface)
                    .accessibilityIdentifier("widget_appearance_heading")

                if !wideGridPreview {
                    previewCard
                }

                VStack(alignment: .leading, spacing: 12) {
                    opacityControl
                    SettingsRowDivider()
                    backgroundColorControl
                    if standardPreview {
                        SettingsRowDivider()
                        toggleRow(label: L10n.format("widget_course_color_marker"),
                                  isOn: scope.appearance.courseColorMarker,
                                  identifier: "widget_course_marker") { checked in
                            var next = liveAppearance
                            next.courseColorMarker = checked
                            scope.onAppearanceChange(next)
                        }
                        SettingsRowDivider()
                        toggleRow(label: L10n.format("widget_show_remaining_course_capsule"),
                                  isOn: scope.appearance.showRemainingCourseCapsule,
                                  identifier: "widget_capsule") { checked in
                            var next = liveAppearance
                            next.showRemainingCourseCapsule = checked
                            scope.onAppearanceChange(next)
                        }
                    }
                    SettingsRowDivider()
                    Button {
                        // ← 重置按钮: write 默认值 (色板全局共享, 不随单 kind 重置清空)
                        liveOpacity = 100
                        scope.onAppearanceChange(WidgetAppearance())
                    } label: {
                        Text(L10n.format("widget_reset_appearance"))
                            .font(.system(size: 16))
                            .foregroundColor(colors.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SleepyButtonStyle())
                    .accessibilityIdentifier("widget_reset_appearance")
                }
                .padding(.vertical, 8)
                .background(colors.surfaceContainer)
                .cornerRadius(SleepyShapes.large)
            }
            .onAppear {
                // ← remember(widgetId) 随 composable 销毁重采: push/pop 不销毁
                // section 时退出重进也要重采, 每次 onAppear 无条件覆盖。
                opacityBaseline = WidgetAppearanceStore.read(scope.kind).opacity
            }
            .task(id: previewReloadKey) { await loadPreview() }
            .sheet(isPresented: $showColorPicker) {
                // ← ColorPickerDialog 复用: iOS 等价 = NativeColorPicker (原生取色面板)
                NativeColorPicker(initialHex: scope.appearance.backgroundColorHex
                    ?? WidgetAppearanceCore.formatRgbHex(0xFF67_50A4)) { hex in
                    showColorPicker = false
                    scope.onAddCustomBackgroundColor(hex)
                }
            }
        }
    }

    // MARK: 不透明度滑杆 (← GlassSlider: 0..100 整数, 拖动实时落库, 幽灵基线 0.5 容差)

    private var opacityControl: some View {
        let value = liveAppearance.opacity
        return VStack(alignment: .leading, spacing: 4) {
            Text(L10n.format("widget_background_opacity", value))
                .font(.system(size: 16))
                .foregroundColor(colors.onSurface)
            NativeBaselineSlider(
                value: Double(value), range: 0...100,
                baseline: opacityBaseline.map(Double.init),
                label: L10n.format("widget_background_opacity", value),
                valueText: "\(value)",
                onValueChange: { raw in
                    let rounded = min(max(Int(raw.rounded()), 0), 100)
                    liveOpacity = rounded
                    // ← onValueChange: 拖动期间实时写 Store + reload (幽灵基线不受影响)
                    if rounded != scope.appearance.opacity {
                        var next = scope.appearance
                        next.opacity = rounded
                        scope.onAppearanceChange(next)
                    }
                },
                onFinished: {},
                step: 1,
                baselineTolerance: 0.5,
                onValueCommit: { raw in
                    let committed = min(max(Int(raw.rounded()), 0), 100)
                    liveOpacity = committed
                    if committed != scope.appearance.opacity {
                        var next = scope.appearance
                        next.opacity = committed
                        scope.onAppearanceChange(next)
                    }
                },
                identifier: "widget_opacity_slider",
                // 液态玻璃样式沿用连续滑杆的 40 段触感; Material 样式逐 1% 触感。
                hapticIntervals: style == .liquidGlass ? SliderHapticTicks.continuousIntervals : nil)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    // MARK: 底色板 (← DefaultThemeSwatch + PRESET + custom + AddCustomColorButton)

    private var backgroundColorControl: some View {
        let selectedHex = WidgetAppearanceCore.normalizeHex(scope.appearance.backgroundColorHex)
        let removable = selectedHex.flatMap { hex in
            scope.customBackgroundColors.contains { $0.caseInsensitiveCompare(hex) == .orderedSame } ? hex : nil
        }
        let swatches = Array(NSOrderedSet(array: WidgetAppearanceCore.PRESET_BACKGROUND_HEXES
            + scope.customBackgroundColors)) as? [String] ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.format("widget_background_color"))
                    .font(.system(size: 16))
                    .foregroundColor(colors.onSurface)
                Spacer()
                Text(selectedHex ?? L10n.format("widget_background_color_default"))
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                if let removable {
                    Button {
                        scope.onRemoveCustomBackgroundColor(removable)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(colors.onSurfaceVariant)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SleepyButtonStyle())
                    .accessibilityLabel(L10n.format("widget_remove_custom_color"))
                    .accessibilityIdentifier("widget_remove_custom_color")
                }
            }
            // ← FlowRow: 预设 + 自定义 (distinct 保序) + 添加按钮, 36dp 圆形色板
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36, maximum: 36), spacing: 10)],
                      alignment: .leading, spacing: 10) {
                defaultSwatch(selected: selectedHex == nil)
                ForEach(swatches, id: \.self) { hex in
                    colorSwatch(hex: hex,
                                selected: selectedHex?.caseInsensitiveCompare(hex) == .orderedSame)
                }
                addSwatch
            }
        }
        .padding(.horizontal, 16)
    }

    private func defaultSwatch(selected: Bool) -> some View {
        Button {
            var next = liveAppearance
            next.backgroundColorHex = nil
            scope.onAppearanceChange(next)
        } label: {
            Circle()
                .fill(colors.surfaceContainer)
                .frame(width: 36, height: 36)
                .overlay(
                    Image(systemName: selected ? "checkmark" : "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(selected ? colors.primary : colors.onSurfaceVariant)
                )
                .overlay(Circle().stroke(selected ? colors.primary : Color.clear, lineWidth: 2))
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityLabel(L10n.format("widget_background_color_default"))
        .accessibilityIdentifier("widget_bg_swatch_default")
    }

    private func colorSwatch(hex: String, selected: Bool) -> some View {
        let argb = WidgetAppearanceCore.parseHexRgb(hex) ?? 0xFF00_0000
        let checkTint: Color = WidgetAppearanceCore.isDarkBackground(argb) ? .white : .black
        return Button {
            // ← 选色: 0% 透明时抬到 85 (否则选了色仍全透明不可见)
            var next = liveAppearance
            if next.opacity == 0 { next.opacity = 85; liveOpacity = 85 }
            next.backgroundColorHex = hex
            scope.onAppearanceChange(next)
        } label: {
            Circle()
                .fill(WidgetAppearanceCore.color(argb))
                .frame(width: 36, height: 36)
                .overlay(
                    Group {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(checkTint)
                        }
                    }
                )
                .overlay(Circle().stroke(selected ? colors.primary : colors.onSurfaceVariant.opacity(0.3),
                                         lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityLabel(hex)
        .accessibilityIdentifier("widget_bg_swatch_\(hex)")
    }

    private var addSwatch: some View {
        Button {
            showColorPicker = true
        } label: {
            Circle()
                .strokeBorder(colors.onSurfaceVariant.opacity(0.6),
                              style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .frame(width: 36, height: 36)
                .overlay(
                    AndroidMaterialIcon(name: .add, size: 18)
                        .foregroundColor(colors.onSurfaceVariant)
                )
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityLabel(L10n.format("widget_add_custom_color"))
        .accessibilityIdentifier("widget_bg_swatch_add")
    }

    private func toggleRow(label: String, isOn: Bool, identifier: String,
                           onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(label, isOn: Binding(get: { isOn }, set: onChange))
            .toggleStyle(.switch)
            .tint(colors.primary)
            .font(.system(size: 16))
            .padding(.horizontal, 16)
            .accessibilityIdentifier(identifier)
    }

    // MARK: 实时预览 (← WidgetAppearancePreview: 真实数据优先, 空日回退, 全无课示例)

    private var previewReloadKey: String {
        // themeKey 入预览键 (主题切换立即重渲染); 外观经环境注入实时消费, 不入键。
        "\(scope.kind)|\(scope.currentBinding ?? 0)|\(scope.useAlias)|\(AppPrefs.shared.getThemeKey())"
    }

    private var previewFamily: WidgetFamily {
        WidgetAppearancePreviewLayout.family(kind: scope.kind, requested: scope.family)
    }

    private var previewCard: some View {
        let size = WidgetGalleryData.previewSize(of: previewFamily)
        let scale = WidgetAppearancePreviewLayout.scale(contentWidth: size.width,
                                                        cardWidth: previewCardWidth)
        return ZStack {
            // ← 预览衬底 0xFF30362E (半透明/全透明外观下可辨)
            RoundedRectangle(cornerRadius: SleepyShapes.large)
                .fill(Color(.sRGB, red: 0x30 / 255.0, green: 0x36 / 255.0, blue: 0x2E / 255.0))
            // 按该档位的真实尺寸排版再整体缩小, 大档内容不会被压扁或裁掉。
            previewFace
                .environment(\.sleepyWidgetGalleryFamily, previewFamily)
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale)
                .frame(width: size.width * scale, height: size.height * scale)
        }
        .frame(maxWidth: .infinity)
        .frame(height: size.height * scale + WidgetAppearancePreviewLayout.inset * 2)
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { previewCardWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { previewCardWidth = $0 }
        })
        .accessibilityIdentifier("widget_appearance_preview")
    }

    @ViewBuilder
    private var previewFace: some View {
        if scope.kind == "TodayWidgetRV", let data = previewToday {
            TodayWidgetEntryView(entry: TodayWidgetEntry(date: data.date, data: data,
                                                         nowMin: WidgetWindows.nowMinutes(Date())))
                .environment(\.sleepyWidgetAppearanceOverride, liveAppearance)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .allowsHitTesting(false)
        } else if scope.kind == "TwoDayWidgetRV", let data = previewTwoDay {
            TwoDayWidgetEntryView(entry: TwoDayWidgetEntry(date: Date(), data: data,
                                                           nowMin: WidgetWindows.nowMinutes(Date())))
                .environment(\.sleepyWidgetAppearanceOverride, liveAppearance)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .allowsHitTesting(false)
        } else if let week = previewWeek {
            weekPreviewFace(week)
        } else {
            SleepyLoadingIndicator()
        }
    }

    @ViewBuilder
    private func weekPreviewFace(_ week: WeekData) -> some View {
        Group {
            switch scope.kind {
            case "WeekGridWidgetV19":
                WeekGridWidgetEntryView(entry: WeekGridWidgetEntry(date: Date(), data: week))
            case "WeekListWidgetRV":
                WeekListWidgetEntryView(entry: WeekListWidgetEntry(date: Date(), data: week))
            default:
                WeekViewWidgetEntryView(entry: WeekViewWidgetEntry(date: Date(), data: week))
            }
        }
        .environment(\.sleepyWidgetAppearanceOverride, liveAppearance)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .allowsHitTesting(false)
    }

    private func loadPreview() async {
        if scope.kind == "TodayWidgetRV" {
            previewToday = await WidgetAppearancePreview.loadToday(kind: scope.kind)
        } else if scope.kind == "TwoDayWidgetRV" {
            previewTwoDay = await WidgetAppearancePreview.loadTwoDay(kind: scope.kind)
        } else if !wideGridPreview {
            previewWeek = await WidgetAppearancePreview.loadWeek(kind: scope.kind)
        }
    }
}

/// 外观预览的档位与缩放换算。
enum WidgetAppearancePreviewLayout {
    static let inset: CGFloat = 12

    static func family(kind: String, requested: WidgetFamily?) -> WidgetFamily {
        requested ?? (kind == "WeekGridWidgetV19" ? .systemLarge : .systemMedium)
    }

    /// 只缩小不放大; 卡片宽度尚未测得时按原尺寸。
    static func scale(contentWidth: CGFloat, cardWidth: CGFloat) -> CGFloat {
        let available = cardWidth - inset * 2
        guard contentWidth > 0, available > 0 else { return 1 }
        return min(1, available / contentWidth)
    }
}

// ← WidgetAppearancePreview.kt: 编辑页专用预览数据。示例课只存在预览模型, 绝不落库。
enum WidgetAppearancePreview {
    /// ← sampleCourses: 高数 1-2 节 + 大英 3-4 节, 六语文案, 固定色。
    static func sampleCourses(today: Date) -> [CourseEntity] {
        let dow = DateUtils.todayDayOfWeek(today: today)
        return [
            CourseEntity(groupId: "preview-1", tableId: -1,
                         courseName: L10n.t("widget_preview_sample_math"),
                         room: L10n.t("widget_preview_sample_math_room"), day: dow,
                         startNode: 1, step: 2, startWeek: 1, endWeek: 16,
                         color: "#FF6750A4", colorMode: 2, id: -1),
            CourseEntity(groupId: "preview-2", tableId: -1,
                         courseName: L10n.t("widget_preview_sample_english"),
                         room: L10n.t("widget_preview_sample_english_room"), day: dow,
                         startNode: 3, step: 2, startWeek: 1, endWeek: 16,
                         color: "#FF3D8BCD", colorMode: 2, id: -2)
        ]
    }

    static func todaySample(today: Date, themeKey: String = ThemePresets.KEY_DEFAULT,
                            isDark: Bool = false, themeMode: String? = nil) -> WidgetData {
        WidgetData(date: today, courses: sampleCourses(today: today),
                   timeJson: TimeTableUtils.DEFAULT_TIME_JSON, hasTable: true,
                   isDark: isDark, themeKey: themeKey, themeMode: themeMode)
    }

    /// ← loadToday: 今日有课 → 今日; 空日回退最近有课日 (display.targetDate);
    /// 全无课 → 六语示例 (保留真实主题)。
    static func loadToday(kind: String) async -> WidgetData {
        let today = Calendar.current.startOfDay(for: Date())
        let data = await TodayWidgetLoader.loadData(kind: kind)
        if !data.courses.isEmpty { return data }
        // root cause: the old code fed the already-resolved target back into loadData
        // as a second "now"; the second resolve's display/binding state can diverge
        // from the source used in the precheck, so fallback.courses can come back
        // empty even though that day was just confirmed to have courses, and the
        // title row still reads weekDisplayStatus=nearestBusyDay from the pre-fallback
        // data while the body falls through to an empty state. Build the WidgetData
        // directly from the already-resolved source instead of resolving a second time.
        if let source = await WidgetWeekDataLoader.resolve(kind, now: Date()),
           source.display.status == .nearestBusyDay {
            let target = source.localDate(onCivilDay: source.display.targetDate)
            let visible = source.coursesOnDisplayDate(target)
            if !Calendar.current.isDate(target, inSameDayAs: data.date), !visible.isEmpty {
                let civil = source.civilDay(onDisplayDate: target)
                return WidgetData(
                    date: target,
                    courses: visible,
                    timeJson: source.table(on: civil).timeJson,
                    hasTable: true,
                    isDark: data.isDark,
                    themeKey: data.themeKey,
                    themeMode: data.themeMode,
                    semesterStatus: source.semesterStatus(onDisplayDate: target, usesTransfer: true),
                    isToday: false,
                    isGrey: await HolidayManager.shouldGrey(civil, tableId: source.table.id),
                    weekDisplayStatus: .nearestBusyDay)
            }
        }
        return todaySample(today: today, themeKey: data.themeKey, isDark: data.isDark,
                           themeMode: data.themeMode)
    }

    /// ← .let { nearest -> if (nearest.size >= 2) nearest.take(2)
    ///    else listOf(target, target.plusDays(1)) }: 纯逻辑, 供 XCTest 锁死。
    static func twoDayFallbackDates(target: Date, nearest: [Date]) -> [Date] {
        if nearest.count >= 2 { return Array(nearest.prefix(2)) }
        let next = Calendar.current.date(byAdding: .day, value: 1, to: target) ?? target
        return [target, next]
    }

    /// ← loadTwoDay: 任一列有课 → 真实数据; 自动跳转态回退最近有课日
    /// (不足两个有课日 → [target, target+1]); 全无课 → 示例课 + 空列 (保留双列)。
    static func loadTwoDay(kind: String) async -> TwoDayData {
        let today = Calendar.current.startOfDay(for: Date())
        let data = await TwoDayWidgetDataLoader.loadData(kind: kind)
        if data.days.contains(where: { !$0.courses.isEmpty }) { return data }
        if let source = await WidgetWeekDataLoader.resolve(kind, now: Date()),
           source.display.status == .nearestBusyDay {
            let target = source.display.targetDate
            let days = twoDayFallbackDates(
                target: target,
                nearest: WeekDisplayResolver.findNearestBusyDays(
                    startDate: source.table.startDate,
                    actualWeek: source.display.actualWeek,
                    maxWeek: source.table.maxWeek,
                    today: source.display.today,
                    courses: source.courses,
                    count: 2,
                    transfers: source.transfers,
                    civilDates: true
                ).map { source.localDate(onCivilDay: $0) })
            // ← if (source.coursesOn(target).isNotEmpty()): target 无课不硬回退。
            if !source.coursesOnDisplayDate(target).isEmpty {
                var next = data
                next.days = days.map { date in
                    DayData(date: date, dayOfWeek: DateUtils.todayDayOfWeek(today: date),
                            courses: source.coursesOnDisplayDate(date),
                            timeJson: source.table(onDisplayDate: date).timeJson)
                }
                next.hasTable = true
                next.semesterStatus = .inRange
                return next
            }
        }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        return TwoDayData(days: [
            DayData(date: today, dayOfWeek: DateUtils.todayDayOfWeek(today: today),
                    courses: sampleCourses(today: today), timeJson: TimeTableUtils.DEFAULT_TIME_JSON),
            DayData(date: tomorrow, dayOfWeek: DateUtils.todayDayOfWeek(today: tomorrow),
                    courses: [], timeJson: TimeTableUtils.DEFAULT_TIME_JSON)
        ], hasTable: true, isDark: data.isDark, themeKey: data.themeKey, themeMode: data.themeMode)
    }

    /// ← loadWeek: Week-family (WeekGrid/WeekList/WeekView) edit-preview wrapper.
    /// Mirrors loadToday/loadTwoDay: real week if any day has courses; otherwise
    /// inject the same six-language sample courses into today's slot so the
    /// editor preview is never a genuinely empty week (issue: 预览无示例课表).
    static func loadWeek(kind: String) async -> WeekData {
        let data = await WeekGridWidgetLoader.loadWeekData(kind: kind)
        guard !data.hasTable || data.days.isEmpty || data.days.allSatisfy({ $0.courses.isEmpty }) else {
            return data
        }
        let today = Calendar.current.startOfDay(for: Date())
        let todayDow = DateUtils.todayDayOfWeek(today: today)
        let baseDays: [DayData] = data.days.isEmpty
            ? (1...7).map { dow in
                let date = Calendar.current.date(byAdding: .day, value: dow - todayDow, to: today) ?? today
                return DayData(date: date, dayOfWeek: dow, courses: [],
                               timeJson: TimeTableUtils.DEFAULT_TIME_JSON)
            }
            : data.days
        let days = baseDays.map { day -> DayData in
            guard day.dayOfWeek == todayDow else { return day }
            return DayData(date: day.date, dayOfWeek: day.dayOfWeek,
                           courses: sampleCourses(today: day.date),
                           timeJson: TimeTableUtils.DEFAULT_TIME_JSON, isGrey: day.isGrey)
        }
        return WeekData(days: days, hasTable: true, isDark: data.isDark, themeKey: data.themeKey,
                        themeMode: data.themeMode, showDate: data.showDate,
                        visibleDays: data.visibleDays.isEmpty ? Set(1...7) : data.visibleDays)
    }
}

// ← WidgetEditScheduleSection: "呈现的课表" 分区。
//   选中态 = primaryContainer 色块 + Check 图标 (ui-blocks-no-border-rule, 无描边)。
//   空表已被过滤 — 永不给用户绑到会渲染"请先创建课表"的表。
private struct WidgetEditScheduleSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let scope: WidgetEditScope

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.format("widget_edit_section_schedule"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colors.onSurface)
                .accessibilityIdentifier("widget_edit_schedule_heading")
            Spacer().frame(height: 8)
            // ← Surface(shape 16dp, surfaceContainer): 纵向 padding 4dp + 行列
            VStack(spacing: 0) {
                if style == .liquidGlass {
                    Picker(L10n.format("widget_edit_section_schedule"), selection: Binding<Int64?>(
                        get: { scope.availableTables.contains { $0.id == scope.currentBinding } ? scope.currentBinding : nil },
                        set: scope.onSelectTable
                    )) {
                        Text(L10n.format("widget_edit_default_label")).tag(Optional<Int64>.none)
                        ForEach(scope.availableTables) { table in
                            Text(table.name).tag(Optional(table.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(colors.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .accessibilityIdentifier("widget_schedule_picker")
                } else {
                    sectionRow(
                        label: L10n.format("widget_edit_default_label"),
                        selected: scope.currentBinding == nil,
                        checkSpacer: false // ← 原 DefaultRow 无 Spacer(8), 仅 TableRow 有
                    ) {
                        scope.onSelectTable(nil)
                    }
                    ForEach(scope.availableTables) { table in
                        sectionRow(
                            label: table.name,
                            selected: scope.currentBinding == table.id
                        ) {
                            scope.onSelectTable(table.id)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
        }
    }

    // ← DefaultRow / TableRow (合一, checkSpacer 区分: Default 无 Spacer(8), Table 有):
    //   bodyLarge 16 + Check primary
    private func sectionRow(label: String, selected: Bool, checkSpacer: Bool = true,
                            onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack {
                Text(label)
                    .font(.system(size: 16))
                    .foregroundColor(colors.onSurface)
                Spacer()
                if selected {
                    if checkSpacer {
                        Spacer().frame(width: 8)
                    }
                    AndroidMaterialIcon(name: .check, size: 24)
                        .foregroundColor(colors.primary)
                        .accessibilityLabel(L10n.format("selected"))
                        .accessibilityHidden(false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(selected ? colors.primaryContainer : colors.surfaceContainer)
        }
        .buttonStyle(SleepyButtonStyle())
    }
}

// ← WidgetEditAliasSection (issue#26): "课程名显示" 分区 — 原名/别名 全局一档,
//   所有小组件共享同一开关(渲染器无 widgetId, 读 AppPrefs — 与 colorless/separator 同先例)。
//   选中态 = primaryContainer 色块 + Check 图标 (ui-blocks-no-border-rule, 无描边),
//   与 WidgetEditScheduleSection.sectionRow 同模式。
private struct WidgetEditAliasSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let scope: WidgetEditScope

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.format("widget_edit_section_alias"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colors.onSurface)
                .accessibilityIdentifier("widget_edit_alias_heading")
            Spacer().frame(height: 8)
            // ← Surface(shape 16dp, surfaceContainer): 纵向 padding 4dp + 两行 optionRow
            VStack(spacing: 0) {
                if style == .liquidGlass {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(L10n.format("settings_name_alias"), isOn: Binding(
                            get: { scope.useAlias }, set: scope.onUseAliasChange
                        ))
                        .toggleStyle(.switch)
                        .tint(colors.primary)
                        .accessibilityIdentifier("widget_use_alias")
                        Text(L10n.format(scope.useAlias ? "settings_name_alias" : "settings_name_original"))
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    .padding(16)
                } else {
                    optionRow(
                        label: L10n.format("settings_name_original"),
                        selected: !scope.useAlias
                    ) {
                        scope.onUseAliasChange(false)
                    }
                    optionRow(
                        label: L10n.format("settings_name_alias"),
                        selected: scope.useAlias
                    ) {
                        scope.onUseAliasChange(true)
                    }
                }
            }
            .padding(.vertical, 4)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
        }
    }

    // ← OptionRow: bodyLarge 16 + Check 24 primary (原版本 AliasSection L89-95
    //   选中态直接放 Icon, 无 Spacer(8) — 同 DefaultRow), 选中 primaryContainer 底, padding 16×14
    private func optionRow(label: String, selected: Bool, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack {
                Text(label)
                    .font(.system(size: 16))
                    .foregroundColor(colors.onSurface)
                Spacer()
                if selected {
                    AndroidMaterialIcon(name: .check, size: 24)
                        .foregroundColor(colors.primary)
                        .accessibilityLabel(L10n.format("selected"))
                        .accessibilityHidden(false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(selected ? colors.primaryContainer : colors.surfaceContainer)
        }
        .buttonStyle(SleepyButtonStyle())
    }
}

// ← WidgetEditCompactWindowSection (2026-09-15 用户定稿): "三天窗口" 分区 —
//   三天窗口档位, 本 kind 一档。仅 WeekList/WeekView 两族的系统小 family
//   (原版本「· 小」变体 WeekListSmall/WeekViewSmall) 显示; 其它族与未知族
//   隐藏 (档位对其它变体无效果, 显示出来只会误导)。
//   non-private: 门控纯函数供 SleepyTests 锁死 (object 可被单测引用)。
struct WidgetEditCompactWindowSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let scope: WidgetEditScope

    /// 纯函数门控 — 单测锁死, 防止族名漂移。
    /// 原版本 appliesTo(receiverSimpleName) == WeekListSmall/WeekViewSmall →
    /// iOS 等价 = 族(kind) ∈ {WeekList, WeekView} 且 family == .systemSmall
    /// (「· 小」变体在 WidgetKit 的表达)。仅判 family 会把本节显示到
    /// Today/TwoDay/WeekGrid 的小档实例上, 设置无效果 = 误导, 违反 原版本 语义。
    static func appliesTo(kind: String, family: WidgetFamily?) -> Bool {
        family == .systemSmall && (kind.contains("WeekList") || kind.contains("WeekView"))
    }

    var body: some View {
        if Self.appliesTo(kind: scope.kind, family: scope.family) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.format("widget_edit_compact_title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colors.onSurface)
                Spacer().frame(height: 8)
                VStack(spacing: 0) {
                    if style == .liquidGlass {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(L10n.format("widget_edit_compact_today_first"), isOn: Binding(
                                get: { scope.compactTodayFirst }, set: scope.onCompactTodayFirstChange
                            ))
                            .toggleStyle(.switch)
                            .tint(colors.primary)
                            .accessibilityIdentifier("widget_compact_today_first")
                            Text(L10n.format(scope.compactTodayFirst
                                ? "widget_edit_compact_today_first" : "widget_edit_compact_today_second"))
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.onSurfaceVariant)
                        }
                        .padding(16)
                    } else {
                        optionRow(
                            label: L10n.format("widget_edit_compact_today_first"),
                            selected: scope.compactTodayFirst
                        ) {
                            scope.onCompactTodayFirstChange(true)
                        }
                        optionRow(
                            label: L10n.format("widget_edit_compact_today_second"),
                            selected: !scope.compactTodayFirst
                        ) {
                            scope.onCompactTodayFirstChange(false)
                        }
                    }
                }
                .background(colors.surfaceContainer)
                .cornerRadius(SleepyShapes.large)
            }
        }
    }

    // ← OptionRow: RadioButton + bodyLarge 16, padding horizontal 16 vertical 4
    //   Android uses the standard M3 RadioButton here.
    private func optionRow(label: String, selected: Bool, onSelect: @escaping () -> Void) -> some View {
        Button(action: onSelect) {
            HStack(spacing: 0) {
                MaterialSelectionIndicator(kind: .radio, selected: selected)
                    .frame(width: 48, height: 48)
                Text(label)
                    .font(.system(size: 16))
                    .foregroundColor(colors.onSurface)
                    .padding(.leading, SettingsLayout.controlGap)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
