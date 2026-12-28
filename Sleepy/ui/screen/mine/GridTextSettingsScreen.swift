// GridTextSettingsScreen.swift — ← ui/screen/mine/GridTextSettingsScreen.kt 逐行翻译 (GPL-3.0)
// 网格课程卡片里课程名与副信息的字号、行数和位置。顶部预览固定不动, 拖动时即时变化。
//
// 平台偏差(交付报告详述): 原版本 预览卡尺寸取自 rememberGridPreviewMetrics(), 复用
// 周视图网格最近一次实际测得的行高/列宽/节次样本, 与真实网格像素级一致。本次未移植该
// 取样链路(GridEnvironment/GridPreviewMetrics, 依赖对 CardsGridView 做结构性改动, 见
// PeriodHeaderColumnSizing.swift 顶部说明), 预览卡改用固定近似尺寸; 文字渲染本身
// (GridCardText/CourseOverlayCard)与真实网格完全同源, 只有外框大小是近似值。

import SwiftUI

/// 预览固定在顶部时, 除两节课卡片以外至少要有的高度: 预览边距加上能操作的滑杆区域。
private let gridTextMinSliderArea: CGFloat = 300
private let gridTextScaleStep: CGFloat = 0.05
private let gridTextPositionStep: CGFloat = 0.05

/// 一段文字四条滑杆的现值。
private final class GridTextDraft: ObservableObject {
    @Published var scale: CGFloat
    @Published var lines: CGFloat
    @Published var x: CGFloat
    @Published var y: CGFloat

    init(_ spec: GridTextSpec) {
        scale = spec.scale; lines = CGFloat(spec.maxLines); x = spec.x; y = spec.y
    }

    func set(_ spec: GridTextSpec) {
        scale = spec.scale; lines = CGFloat(spec.maxLines); x = spec.x; y = spec.y
    }

    func toSpec() -> GridTextSpec {
        GridTextSpec(scale: scale, maxLines: Int(lines.rounded()), x: x, y: y)
    }
}

struct GridTextSettingsScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.colorScheme) private var colorScheme
    let onBack: () -> Void

    // 滑杆残影标在进页时的值上, 之后不再改动
    // ← @State 而非普通 let: View 结构体在每次父视图重渲染时都会用 init 重新构造一份,
    //   普通存储属性的默认表达式会跟着重算; @State 的存储绑定在视图身份上, 只在该身份
    //   第一次出现时跑一次, 后续重渲染读的是同一份值 — 与 PeriodHeaderSettingsScreen
    //   的 baselineHanging 同一道理("同一页面身份内仅捕获一次")。
    @State private var baseline: GridCardTextSpec
    @StateObject private var name: GridTextDraft
    @StateObject private var sub: GridTextDraft
    private let subInfo = AppPrefs.shared.getGridSubInfo()
    @State private var topScrolled = false

    init(onBack: @escaping () -> Void) {
        self.onBack = onBack
        let baseline = AppPrefs.shared.getGridCardText()
        _baseline = State(initialValue: baseline)
        _name = StateObject(wrappedValue: GridTextDraft(baseline.name))
        _sub = StateObject(wrappedValue: GridTextDraft(baseline.sub))
    }

    private func commit() {
        AppPrefs.shared.setGridCardText(GridCardTextSpec(name: name.toSpec(), sub: sub.toSpec()))
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.t("grid_text_title"), scrolled: topScrolled, onBack: onBack)
            GeometryReader { geo in
                let pinned = geo.size.height - 170 >= gridTextMinSliderArea
                VStack(spacing: 0) {
                    if pinned {
                        preview.padding(SettingsLayout.pageInset)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: SettingsLayout.cardGap) {
                            if !pinned {
                                preview.padding(.top, SettingsLayout.pageInset)
                            }
                            SettingsSection(title: L10n.t("grid_text_course_name"), first: true) {
                                sliders(for: name, baseline: baseline.name, lines: AppPrefs.GRID_NAME_LINES_RANGE)
                            }
                            if subInfo == "none" {
                                SettingsFooter(L10n.t("grid_text_sub_hidden"))
                            } else {
                                SettingsSection(title: L10n.t(subInfo == "teacher" ? "settings_grid_sub_teacher" : "settings_grid_sub_room")) {
                                    sliders(for: sub, baseline: baseline.sub, lines: AppPrefs.GRID_SUB_LINES_RANGE)
                                }
                            }
                            ResetAppearanceButton(tag: "grid-text-reset") {
                                let defaults = GridCardTextSpec()
                                name.set(defaults.name)
                                sub.set(defaults.sub)
                                commit()
                            }
                        }
                        .padding(.horizontal, SettingsLayout.pageInset)
                        .padding(.bottom, SettingsLayout.pageInset + SleepyTheme.Spacing.lg)
                    }
                }
            }
        }
        .background(colors.background)
        .navigationBarHidden(true)
        .accessibilityIdentifier("settings_grid_text_page")
    }

    private var preview: some View {
        let courseName = L10n.t("grid_text_sample_course")
        let room = L10n.t("grid_text_sample_room")
        let teacher = L10n.t("grid_text_sample_teacher")
        let spec = GridCardTextSpec(name: name.toSpec(), sub: sub.toSpec())
        // 近似卡片尺寸(见文件头说明): 单节课卡与双节课卡, 宽度按常见 7 天网格一天列宽估算。
        let cardWidth: CGFloat = 108
        let cardHeights: [CGFloat] = [68, 140]
        return HStack(spacing: 12) {
            ForEach(Array(cardHeights.enumerated()), id: \.offset) { index, height in
                let course = CourseEntity(groupId: "grid-text-preview-\(index)", tableId: 0, courseName: courseName,
                                          teacher: teacher, room: room, day: 1, startNode: 1, step: 1,
                                          startWeek: 1, endWeek: 1, color: "")
                CourseOverlayCard(course: course, isDark: colorScheme == .dark, cardText: spec, onClick: {})
                    .frame(width: cardWidth, height: height)
                    .accessibilityIdentifier("grid-text-preview-card-\(index)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(12)
        .background(colors.surfaceContainerLow)
        .cornerRadius(SleepyShapes.medium)
        .accessibilityIdentifier("grid-text-preview")
    }

    @ViewBuilder
    private func sliders(for draft: GridTextDraft, baseline: GridTextSpec, lines: ClosedRange<Int>) -> some View {
        DisplaySettingsGroup {
            VStack(spacing: SettingsLayout.controlGap) {
                steppedSlider(
                    label: L10n.t("appearance_text_size"), value: draft.scale,
                    valueText: percentText(draft.scale),
                    range: Double(AppPrefs.GRID_CARD_TEXT_SCALE_RANGE.lowerBound)...Double(AppPrefs.GRID_CARD_TEXT_SCALE_RANGE.upperBound),
                    step: Double(gridTextScaleStep), initial: Double(baseline.scale),
                    onChange: { draft.scale = CGFloat($0) }, onCommit: commit)
                steppedSlider(
                    label: L10n.t("grid_text_max_lines"), value: draft.lines,
                    valueText: "\(Int(draft.lines.rounded()))",
                    range: Double(lines.lowerBound)...Double(lines.upperBound),
                    step: 1, initial: Double(baseline.maxLines),
                    onChange: { draft.lines = CGFloat($0) }, onCommit: commit)
                steppedSlider(
                    label: L10n.t("grid_text_vertical"), value: draft.y,
                    valueText: positionText(draft.y, start: "grid_text_top", end: "grid_text_bottom"),
                    range: 0...1, step: Double(gridTextPositionStep), initial: Double(baseline.y),
                    onChange: { draft.y = CGFloat($0) }, onCommit: commit)
                steppedSlider(
                    label: L10n.t("grid_text_horizontal"), value: draft.x,
                    valueText: positionText(draft.x, start: "grid_text_left", end: "grid_text_right"),
                    range: 0...1, step: Double(gridTextPositionStep), initial: Double(baseline.x),
                    onChange: { draft.x = CGFloat($0) }, onCommit: commit)
            }
        }
    }

    /// 带刻度的设置滑杆, 复用 NativeBaselineSlider(与 PeriodHeaderSettingsScreen 悬挂量滑杆同款):
    /// 松手吸附到步进, 残影标在进页基线上。
    private func steppedSlider(
        label: String, value: CGFloat, valueText: String,
        range: ClosedRange<Double>, step: Double, initial: Double,
        onChange: @escaping (Double) -> Void, onCommit: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(SettingsLayout.itemStyle).foregroundColor(colors.onSurfaceVariant)
                Spacer()
                Text(valueText).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
            }
            NativeBaselineSlider(
                value: Double(value), range: range, baseline: initial, label: label, valueText: valueText,
                onValueChange: onChange,
                onFinished: onCommit,
                step: step)
        }
    }

    private func percentText(_ value: CGFloat) -> String { "\(Int((snapTo(value, gridTextScaleStep) * 100).rounded()))%" }

    private func positionText(_ value: CGFloat, start: String, end: String) -> String {
        let snapped = snapTo(value, gridTextPositionStep)
        if snapped == 0 { return L10n.t(start) }
        if snapped == 0.5 { return L10n.t("grid_text_middle") }
        if snapped == 1 { return L10n.t(end) }
        return "\(Int((snapped * 100).rounded()))%"
    }
}

/// 取整到最近的刻度。用刻度数的倒数相除, 避免 0.05 累乘出 1.0000001 这样的值。
func snapTo(_ value: CGFloat, _ step: CGFloat) -> CGFloat {
    let perUnit = 1 / step
    return (value * perUnit).rounded() / perUnit
}

/// 外观子页底部的恢复默认按钮。
struct ResetAppearanceButton: View {
    @Environment(\.localWakeUpColors) private var colors
    let tag: String
    var label: String = L10n.t("appearance_reset_defaults")
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            Text(label)
                .font(SettingsLayout.itemStyle)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(SleepyButtonStyle())
        .background(colors.secondaryContainer)
        .foregroundColor(colors.onSecondaryContainer)
        .cornerRadius(SleepyShapes.medium)
        .accessibilityIdentifier(tag)
    }
}
