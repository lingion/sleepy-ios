// SettingsCards.swift — ← ui/component/SettingsCards.kt
// 设置页公共卡片 — 自 AppearanceScreen 抽出(外观/通用两页共用):
// MainTabTitle 主标签页大标题 / SectionHeader 分组标题 / SettingsCard 折叠卡 /
// SettingsChoiceControl 多选一 / DisplayModeOption 单选项 / SettingToggleRow 开关行。

import SwiftUI
import UIKit  // SettingsChoiceLayout 实测需 UIFont/NSString sizing(同目录 PillNavigationBar 惯例)

// ← Android SettingsLayout：设置页的尺寸与文字层级(docs/design/typography-hierarchy.md)。
enum SettingsLayout {
    static let pageInset: CGFloat = 16
    static let cardInset: CGFloat = 16
    static let cardGap: CGFloat = 12
    static let sectionGap: CGFloat = 24
    static let headerGap: CGFloat = 8
    static let descriptionGap: CGFloat = 4
    static let controlGap: CGFloat = 12
    static let minRowHeight: CGFloat = 52   // ← v1.1.0 minRowHeight 52(原 48)
    static let dividerInset: CGFloat = 16   // ← v1.1.0 分隔线水平内距 dividerInset=md
    /// 行内文字上下内距; 行尾开关不再叠加高度。
    static let rowInset: CGFloat = 12
    /// 分组标题(经典半粗); 玻璃风格走 sectionTitleStyle 取中等字重。
    static let headingStyle = Font.system(size: 14, weight: .semibold)
    /// 卡片标题: 拥有多个控件或整段内容的卡片, 与行标题同号、重一级。
    static let cardTitleStyle = Font.system(size: 14, weight: .semibold)
    /// 内容主名(课表、作息表、课程名)。
    static let contentNameStyle = Font.system(size: 16, weight: .semibold)
    static let itemStyle = Font.system(size: 14)
    static let descriptionStyle = Font.system(size: 12)

    static func sectionTitleStyle(liquidGlass: Bool) -> Font {
        liquidGlass ? SleepyTypography.titleSmall : headingStyle
    }
}

/// 主标签页大标题。有标题的主标签页都用它, 左边线落在页面内距上。
struct MainTabTitle: View {
    @Environment(\.localWakeUpColors) private var colors
    let text: String
    /// 标题落在卡片内时(今天页头卡)传 onSurface; 缺省 onBackground。
    var color: Color? = nil

    var body: some View {
        Text(text)
            .sleepyScaledFont(28, weight: .bold, relativeTo: .title)
            .foregroundColor(color ?? colors.onBackground)
    }
}

/// 设置卡片内的行分隔线。outlineVariant 不再叠透明度, 叠 hairline 后在卡片底色上几乎不可见。
struct SettingsRowDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    /// 已带内边距的卡片传 0, 避免重复缩进。
    var inset: CGFloat = SettingsLayout.dividerInset

    var body: some View {
        Rectangle()
            .fill(colors.outlineVariant)
            .frame(height: 1)
            .padding(.horizontal, inset)
    }
}

/// 页内加载指示器: 主题主色、固定占位, 可带一行说明文字。
struct SleepyLoadingIndicator: View {
    @Environment(\.localWakeUpColors) private var colors
    var label: String? = nil

    var body: some View {
        HStack(spacing: SettingsLayout.controlGap) {
            ProgressView()
                .tint(colors.primary)
                .controlSize(.small)
                .frame(width: 48, height: 48)
            if let label {
                Text(label)
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
        }
    }
}

/// 进入下一级的箭头: 各设置页共用, 透明度一致。
struct SettingsDisclosureIndicator: View {
    @Environment(\.localWakeUpColors) private var colors

    var body: some View {
        AndroidMaterialIcon(name: .chevronRight, size: 20)
            .foregroundColor(colors.onSurfaceVariant.opacity(SleepyTheme.Alpha.inactive))
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    var first = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.headerGap) {
            // ← #524 SettingsSectionTitle classic: 标题水平 cardInset 16 内距(底部间距由 headerGap 8 承担)
            SectionHeader(title: title)
                .padding(.horizontal, SettingsLayout.cardInset)
            content()
        }
        .padding(.top, first ? 0 : SettingsLayout.sectionGap - SettingsLayout.cardGap)
    }
}

// ← #524 LocalMaterialOptionRowInset: 裸分组行自带 16pt 水平内距, 已垫卡内行归零。
//   iOS 等价 = Environment 传递; SettingsGroupedList 提供 cardInset, SettingsGroupedContent 重置 0。
private struct SettingsOptionRowInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

// 分组行分隔线只在 grouped-list 玻璃变体绘制(安卓 classic DisplayModeOption/SettingToggleRow
// 不画线, 分隔线属 glasmio grouped list; iOS 按既有玻璃策略以 uiStyle 分支适配)。
private struct SettingsGroupedSeparatorsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var settingsOptionRowInset: CGFloat {
        get { self[SettingsOptionRowInsetKey.self] }
        set { self[SettingsOptionRowInsetKey.self] = newValue }
    }
    var settingsGroupedSeparators: Bool {
        get { self[SettingsGroupedSeparatorsKey.self] }
        set { self[SettingsGroupedSeparatorsKey.self] = newValue }
    }
}

// ← SettingsGroupedList: 分组容器(surfaceContainer + large 圆角), 向子行委托 16pt 水平内距。
struct SettingsGroupedList<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
        .environment(\.settingsOptionRowInset, SettingsLayout.cardInset)
        .environment(\.settingsGroupedSeparators, uiStyle == .liquidGlass)
    }
}

// ← SettingsGroupedContent: 已垫内容容器(默认 16/16, 左边线与分组标题重合),
//   行内距归零(卡已垫, 行不重复)。
struct SettingsGroupedContent<Content: View>: View {
    var horizontalInset: CGFloat = SettingsLayout.cardInset
    var verticalInset: CGFloat = SettingsLayout.cardInset
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.cardGap) {
            content()
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, verticalInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.settingsOptionRowInset, 0)
    }
}

// ← DisplaySettingsGroup(ScheduleDisplayGroups.kt): 只提供既有卡面, 不加导航层。
//   classic = surfaceContainer large 圆角 padding 16 间距 12;
//   glasmio = SettingsGroupedList, richContent 时 SettingsGroupedContent(16/16)。
struct DisplaySettingsGroup<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    var richContent: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        if uiStyle == .liquidGlass {
            SettingsGroupedList {
                if richContent {
                    SettingsGroupedContent(horizontalInset: SettingsLayout.cardInset, verticalInset: 16, content: content)
                } else {
                    content()
                }
            }
        } else {
            VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
                content()
            }
            .padding(SettingsLayout.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
        }
    }
}

// ← SettingsFooter: 轻量页脚说明(classic 水平 16 内距, 12sp, onSurfaceVariant)。
//   对齐安卓 #574: 上下各 8 改只留顶部 8, 与下一个元素的间距交给外层容器自己的
//   行距承担, 不再双重叠加。
struct SettingsFooter: View {
    @Environment(\.localWakeUpColors) private var colors
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(SettingsLayout.descriptionStyle)
            .foregroundColor(colors.onSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SettingsLayout.cardInset)
            .padding(.top, SettingsLayout.headerGap)
    }
}

// ← SettingsListRow(classic 路径): 标题 14 + 可选 detail 12 + disclosure 20@inactive,
//   行 padding 水平 16 垂直 12, min 52; 顶分隔线水平内距 dividerInset 16, 首行关闭。
struct SettingsListRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    var detail: String? = nil
    var showTopSeparator: Bool = true
    var highlighted: Bool = false
    let onClick: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if showTopSeparator {
                SettingsRowDivider()
            }
            Button(action: onClick) {
                HStack(spacing: SettingsLayout.controlGap) {
                    VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                        Text(title)
                            .font(SettingsLayout.itemStyle)
                            .foregroundColor(highlighted ? colors.primary : colors.onSurface)
                        if let detail = detail, !detail.isEmpty {
                            Text(detail)
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.onSurfaceVariant)
                        }
                    }
                    Spacer()
                    SettingsDisclosureIndicator()
                        .accessibilityIdentifier("settings-disclosure")
                }
                .padding(.horizontal, SettingsLayout.cardInset)
                .padding(.vertical, SettingsLayout.rowInset)
                .frame(maxWidth: .infinity, minHeight: SettingsLayout.minRowHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(SleepyButtonStyle())
        }
    }
}

// ← SectionHeader
struct SectionHeader: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
            Text(title)
                .font(SettingsLayout.sectionTitleStyle(liquidGlass: uiStyle == .liquidGlass))
                .foregroundColor(colors.onSurfaceVariant)
            if let subtitle = subtitle, !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(subtitle)
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ← SettingsCard: 折叠卡(箭头随展开旋转, 内容高度+淡入同拍)
//
// 展开动画 ← 原版本 AnimatedVisibility(expandVertically()+fadeIn() /
// shrinkVertically()+fadeOut()): Compose 侧可见性切换由 AnimatedVisibility 自带
// 动画, 不依赖调用方是否包动画; iOS 的 transition 只在「动画事务内的状态变更」
// 生效, 而调用方(GeneralSettingsScreen.toggleSection)是裸改状态 —— 因此这里用
// .animation(value: expanded): 无论状态来自卡片点击还是
// 外部切 set, 都与 原版本 一样自动展开/收起。箭头 .rotationEffect(对应
// animateFloatAsState)与内容 .transition 由同一 value 驱动 → 同拍。
struct SettingsCard<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let expanded: Bool
    let onToggle: () -> Void
    @ViewBuilder let content: () -> Content

    init(title: String, expanded: Bool, onToggle: @escaping () -> Void,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.expanded = expanded
        self.onToggle = onToggle
        self.content = content
    }

    var body: some View {
        // ← v1.1.0 AccordionHeader: 只有 header 可点切换, 内容不继承点击
        //   (header padding 水平 16, min 48; chevron 24 随展开旋转)。
        //   对齐安卓 #574: 标题文字自带垂直 8 内距, 外层 Row 上下内距 8 改 2
        //   (默认字号下 min 48 的夹制结果不变, 大字号/无障碍缩放时更准确)。
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: SettingsLayout.headerGap) {
                Text(title)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                    .padding(.vertical, 8)
                Spacer()
                // 箭头随展开旋转, 与内容动画同拍
                // ← AccordionChevron animateFloatAsState(if (expanded) 180f else 0f) 24dp
                AndroidSettingsIcon(name: .expandMore, size: 24)
                    .foregroundColor(colors.onSurfaceVariant)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .padding(.horizontal, SettingsLayout.cardInset)
            .padding(.vertical, 2)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .onTapGesture { onToggle() }
            .accessibilityIdentifier("card_\(title)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) { onToggle() }
            // ← accordionToggle semantics stateDescription(accordion_expanded/collapsed)
            .accessibilityValue(L10n.format(expanded ? "accordion_expanded" : "accordion_collapsed"))
            // 展开动画: 高度+淡入同拍 ← AccordionContent(expandVertically+fadeIn)
            if expanded {
                // ← AccordionContent 内容 padding start/end=16 top=headerGap 8 bottom=16
                VStack(alignment: .leading, spacing: 0) {
                    content()
                }
                .padding(.horizontal, SettingsLayout.cardInset)
                .padding(.top, SettingsLayout.headerGap)
                .padding(.bottom, SettingsLayout.cardInset)
                // ← glasmio SettingsCard = SettingsGroupedList 包 AccordionContent:
                //   卡内行同样拿到 grouped 分隔线语义(visibleDays day>1 顶线)与
                //   零行内距(卡已垫 16, 行不重复)。classic 不画行线, 与安卓一致。
                .environment(\.settingsOptionRowInset, 0)
                .environment(\.settingsGroupedSeparators, uiStyle == .liquidGlass)
                .transition(SleepyMotionPolicy(reduceMotion: reduceMotion).expand)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
        // 高度展开 + 箭头旋转 + 内容淡入统一由 expanded 变化驱动(= 原实现
        // AnimatedVisibility/animateFloatAsState 的「谁切都动画」), 不依赖调用方包 withAnimation
        .animation(SleepyMotionPolicy(reduceMotion: reduceMotion).fastSpatial, value: expanded)
    }
}

// ← SettingsFlatCard: 平铺卡(不折叠)。顺序固定为标题、说明、控件;
//   控件独占一行撑满卡片内宽, 放不下时整组改单选行(见 SettingsChoiceControl)。
//   options 为空 = 单开关卡, 由 content 自行露出控件; content 为尾槽。
struct SettingsFlatCard<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    var subtitle: String? = nil
    let options: [String]
    @Binding var selectedIndex: Int
    /// ← 原 onSelect 默认 {}; nil = 只回写 selectedIndex。
    var onSelect: ((Int) -> Void)?
    let content: () -> Content

    init(title: String,
         subtitle: String? = nil,
         options: [String] = [],
         // ← 原版本 selectedKey: Int = 0 — 默认值对齐, 单开关卡无需显式传绑定
         selectedIndex: Binding<Int> = .constant(0),
         onSelect: ((Int) -> Void)? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.options = options
        self._selectedIndex = selectedIndex
        self.onSelect = onSelect
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(title)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                if let subtitle = subtitle, !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(subtitle)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !options.isEmpty {
                SettingsChoiceControl(
                    options: options.enumerated().map { ($0.offset, $0.element) },
                    selected: selectedIndex,
                    onSelect: { idx in
                        selectedIndex = idx
                        onSelect?(idx)
                    },
                    accessibilityTitle: title)
            }
            content()
        }
        .padding(.horizontal, SettingsLayout.cardInset)
        .padding(.vertical, SettingsLayout.rowInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
        .accessibilityElement(children: .contain)
    }
}

/// 多选一控件的尺寸规则(纯函数, 便于测试)。
enum SettingsChoiceLayout {
    private static let labelFont = UIFont.systemFont(ofSize: 14, weight: .semibold)

    /// 任一选项在等宽分段里放不下(文字 + 左右各 6, 外加轨道内距 8)即返回 false。
    static func fits(labels: [String], availableWidth: CGFloat) -> Bool {
        let maxLabel = labels
            .map { ceil(($0 as NSString).size(withAttributes: [.font: labelFont]).width) }
            .max() ?? 0
        return (maxLabel + 12) * CGFloat(labels.count) + 8 <= availableWidth
    }

    /// controlHeight = max(文字高 + 16, classic 44 / 玻璃 48)。
    static func controlHeight(labels: [String], liquidGlass: Bool) -> CGFloat {
        let maxLabelHeight = labels
            .map { ceil(($0 as NSString).size(withAttributes: [.font: labelFont]).height) }
            .max() ?? 0
        return max(maxLabelHeight + 16, liquidGlass ? 48 : 44)
    }
}

/// 设置与编辑页的多选一控件: 独占一行撑满, 各选项等宽; 放不下时按原顺序改为单选行,
/// 不缩字号不截断。onPage = 直接铺在页面上(默认轨道色), 否则视为位于卡片内。
struct SettingsChoiceControl<T: Hashable>: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let options: [(T, String)]
    let selected: T
    let onSelect: (T) -> Void
    var onPage: Bool = false
    var accessibilityTitle: String = ""
    @State private var availableWidth: CGFloat = 0

    init(options: [(T, String)], selected: T, onSelect: @escaping (T) -> Void,
         onPage: Bool = false, accessibilityTitle: String = "") {
        self.options = options
        self.selected = selected
        self.onSelect = onSelect
        self.onPage = onPage
        self.accessibilityTitle = accessibilityTitle
    }

    var body: some View {
        let labels = options.map { $0.1 }
        Group {
            // 首帧尚未量到宽度时按单行处理, 避免先闪一次单选行。
            if availableWidth == 0 || SettingsChoiceLayout.fits(labels: labels, availableWidth: availableWidth) {
                SegmentedSwitcher(
                    options: options,
                    selected: selected,
                    onSelect: onSelect,
                    containerColor: onPage ? nil : colors.surfaceContainerHighest,
                    height: SettingsChoiceLayout.controlHeight(labels: labels, liquidGlass: uiStyle == .liquidGlass),
                    accessibilityTitle: accessibilityTitle,
                    usesSettingsType: true)
            } else if onPage {
                SettingsGroupedList { rows }
            } else {
                VStack(spacing: 0) { rows }
                    .environment(\.settingsOptionRowInset, 0)
            }
        }
        .frame(maxWidth: .infinity)
        .background(GeometryReader { geometry in
            Color.clear
                .onAppear { availableWidth = geometry.size.width }
                .onChange(of: geometry.size.width) { availableWidth = $0 }
        })
    }

    private var rows: some View {
        ForEach(Array(options.enumerated()), id: \.offset) { index, pair in
            DisplayModeOption(label: pair.1, subtitle: "", selected: pair.0 == selected,
                              showTopSeparator: index > 0,
                              identifier: "seg_\(pair.1)") {
                onSelect(pair.0)
            }
        }
    }
}

extension SettingsFlatCard where Content == EmptyView {
    /// 无 content 重载 — ← 原 content 默认 {}; 既有调用方
    /// (GeneralSettingsScreen/HolidaySettingsScreen 各平铺卡)签名不变即编译。
    init(title: String,
         subtitle: String? = nil,
         options: [String] = [],
         selectedIndex: Binding<Int> = .constant(0),
         onSelect: ((Int) -> Void)? = nil) {
        self.init(title: title,
                  subtitle: subtitle,
                  options: options,
                  selectedIndex: selectedIndex,
                  onSelect: onSelect) { EmptyView() }
    }
}

// ← DisplayModeOption
struct DisplayModeOption: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @Environment(\.settingsOptionRowInset) private var rowInset
    @Environment(\.settingsGroupedSeparators) private var groupedSeparators
    let label: String
    let subtitle: String
    let selected: Bool
    /// ← v1.1.0 showTopSeparator 默认 true(长选项列表调用方传 index > 0);
    ///   分隔线只在 grouped-list 玻璃变体绘制(classic 行不画线, 与安卓一致)。
    var showTopSeparator: Bool = true
    /// 缺省锚点为 opt_<label>; 分段控件的单选行形态传 seg_<label>, 与分段形态一致。
    var identifier: String? = nil
    let onClick: () -> Void

    /// G5 锚点(自动取 label)
    var aid: String { identifier ?? "opt_\(label)" }

    var body: some View {
        VStack(spacing: 0) {
            if showTopSeparator && groupedSeparators && uiStyle == .liquidGlass {
                SettingsRowDivider()
            }
            Button(action: onClick) {
                HStack(spacing: SettingsLayout.controlGap) {
                    VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                        Text(label)
                            .font(SettingsLayout.itemStyle)
                            .foregroundColor(selected ? colors.primary : colors.onSurface)
                        // ← 原 if (subtitle.isNotEmpty())
                        if !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(subtitle)
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.onSurfaceVariant)
                        }
                    }
                    .padding(.vertical, SettingsLayout.rowInset)
                    Spacer()
                    if selected {
                        AndroidMaterialIcon(name: .check, size: 20)
                            .foregroundColor(colors.primary)
                            .accessibilityIdentifier("display-mode-check")
                    }
                }
                // ← padding(horizontal = LocalMaterialOptionRowInset); 上下内距在文字列上
                .padding(.horizontal, rowInset)
                .frame(maxWidth: .infinity, minHeight: SettingsLayout.minRowHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(SleepyButtonStyle())
            .accessibilityIdentifier(aid)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
        }
    }
}

// ← SettingToggleRow
struct SettingToggleRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @Environment(\.settingsOptionRowInset) private var rowInset
    @Environment(\.settingsGroupedSeparators) private var groupedSeparators
    let label: String
    /// ← 原 `subtitle: String? = null` — 可空契约, nil = 无副标题行。
    ///   既有调用方传 "" 哨兵仍编译(String→String? 自动提升), 且按无副标题处理。
    var subtitle: String? = nil
    let checked: Bool
    /// ← v1.1.0 showTopSeparator 默认 true; 分隔线只在 grouped-list 玻璃变体绘制。
    var showTopSeparator: Bool = true
    /// ← glasmio SettingsPreferenceEntry onClick = onCheckedChange(!checked) + Role.Switch:
    ///   玻璃整行可点; 安卓 classic Row 无整行点击(仅 Switch)。visibleDays 传 true
    ///   恢复旧 VisibleDayRow 两态整行通路(2026-10 XCUITest 修复, 行为零回归)。
    var classicRowTap: Bool = false
    let onCheckedChange: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if showTopSeparator && groupedSeparators && uiStyle == .liquidGlass {
                SettingsRowDivider()
            }
            HStack(spacing: SettingsLayout.controlGap) {
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(label)
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurface)
                    // ← 原 if (subtitle != null); "" 哨兵同样视为无
                    if let subtitle = subtitle, !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(subtitle)
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                }
                .padding(.vertical, SettingsLayout.rowInset)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { checked },
                    set: { onCheckedChange($0) }
                ))
                .toggleStyle(SleepyToggleStyle())
                .tint(colors.primary)   // checkedTrackColor=primary
                .labelsHidden()
            }
            // ← padding(horizontal = LocalMaterialOptionRowInset); 上下内距在文字列上, 开关不撑高行
            .padding(.horizontal, rowInset)
            .frame(minHeight: SettingsLayout.minRowHeight)
            // ← 整行热区: 玻璃 = SettingsPreferenceEntry onClick 语义; classic 仅
            //   classicRowTap 调用方(visibleDays)保留旧整行通路。不做 a11y 合并
            //   (合并吞 switch 命中, 2026-10 全量 run 实证), 内层 Toggle 仍是
            //   无障碍 switch 节点, 行手势只补坐标点击通路。
            .contentShape(Rectangle())
            .onTapGesture {
                guard uiStyle == .liquidGlass || classicRowTap else { return }
                onCheckedChange(!checked)
            }
        }
    }
}

// InfoCard — 通用信息卡(About/License 等用)，内边距跟随设置页公共 token。
// ← AboutScreen.kt InfoCard; v7.10.18 提到 SettingsCards.swift 共享, LicenseScreen 也用。
struct InfoCard<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    var horizontalInset: CGFloat = SettingsLayout.cardInset
    var verticalInset: CGFloat = SettingsLayout.rowInset
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, verticalInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
    }
}
