// PeriodHeaderSettingsScreen.swift — ← ui/screen/mine/PeriodHeaderSettingsScreen.kt
// 节次表头设置页: 五种样式实时预览(阿拉伯/中文/财务/圈圈/罗马) + 布局切换(老式/三行式)
// + 显示节号开关 + 三行式悬挂量滑杆(-1..1, 0.1 步进)。
//
// 偏好读写: AppPrefs.getPeriodHeaderLayout/Style/Hanging + isPeriodHeaderShowX
// (v1.0.60 已落地 iOS AppPrefs — 见 AppPrefs.swift "节次表头设置" MARK)。

import SwiftUI

struct PeriodHeaderSettingsScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    let onBack: () -> Void

    private let prefs = AppPrefs.shared

    @State private var layout: String = AppPrefs.shared.getPeriodHeaderLayout()
    @State private var style: String = AppPrefs.shared.getPeriodHeaderStyle()
    @State private var hangingUnits: Float = AppPrefs.shared.getPeriodHeaderHanging()
    @State private var showX: Bool = AppPrefs.shared.isPeriodHeaderShowX()
    // v1.0.62 B4: 旧式表头「隐藏时间行」(← AppPrefs.isPeriodHeaderHideTime)
    @State private var hideTime: Bool = AppPrefs.shared.isPeriodHeaderHideTime()
    @State private var timeAlignment: String = AppPrefs.shared.getPeriodHeaderTimeAlignment()
    // 同一页面身份内仅捕获一次，切换布局/重复 onAppear 都保留进页基线。
    @State private var baselineHanging: Float? = nil
    @State private var topScrolled = false
    // v1.1.3 #576: 字号/栏宽系数, 范围 0.7...1.5, 默认 1(← AppPrefs.PERIOD_HEADER_SIZE_RANGE)
    @State private var headerFontScale: Float = AppPrefs.shared.getPeriodHeaderFontScale()
    @State private var headerWidthScale: Float = AppPrefs.shared.getPeriodHeaderWidthScale()
    @State private var baselineHeaderFontScale: Float? = nil
    @State private var baselineHeaderWidthScale: Float? = nil

    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.t("appearance_period_header"), scrolled: topScrolled, onBack: onBack)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // ── 实时预览 ──
                    HeaderStylePreviews(
                        layout: layout,
                        selectedStyle: style,
                        hangingUnits: hangingUnits,
                        showX: showX,
                        hideTime: hideTime,
                        centerTime: timeAlignment == "center",
                        fontScale: headerFontScale,
                        widthScale: headerWidthScale,
                        onStyleSelected: { value in
                            style = value
                            prefs.setPeriodHeaderStyle(value)
                        })

                    // ── 布局切换(legacy / three_line) ──
                    SettingsFlatCard(title: L10n.t("appearance_header_layout"),
                                     options: [L10n.t("appearance_layout_legacy"), L10n.t("appearance_layout_three_line")],
                                     selectedIndex: Binding(get: { layout == "three_line" ? 1 : 0 }, set: {
                                         layout = $0 == 1 ? "three_line" : "legacy"
                                         prefs.setPeriodHeaderLayout(layout)
                                     }))

                    // ── 显示节号 + 三行式悬挂量 ──
                    VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
                        SettingToggleRow(label: L10n.t("appearance_header_show_x"), checked: showX) {
                            showX = $0
                            prefs.setPeriodHeaderShowX($0)
                        }
                        // v1.0.62 B4: 隐藏时间行仅适用旧式两行表头; 三行式以时间为主体, 不适用。
                        if layout == "legacy" {
                            SettingToggleRow(label: L10n.t("appearance_header_hide_time"),
                                             subtitle: L10n.t("appearance_header_hide_time_sub"), checked: hideTime) {
                                hideTime = $0
                                prefs.setPeriodHeaderHideTime($0)
                            }
                        }
                        if layout == "three_line" {
                            // ← 对齐安卓 v1.1.3 DisplayBlock: 这块说明+滑杆补垂直 rowInset(12)
                            //   内距(此前没有套 SettingsGroupedContent, 起点是 0, 直接补到目标值)。
                            VStack(spacing: 4) {
                                Text("\(L10n.t("appearance_header_hanging"))  \(String(format: "%+.1f", hangingUnits))")
                                    .font(SettingsLayout.itemStyle)   // ← bodyMedium
                                    .foregroundColor(colors.onSurfaceVariant)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                NativeBaselineSlider(
                                    value: Double(hangingUnits),
                                    range: -1...1,
                                    baseline: baselineHanging.map { Double($0) },
                                    label: L10n.t("appearance_header_hanging"),
                                    valueText: String(format: "%+.1f", hangingUnits),
                                    onValueChange: { v in
                                        hangingUnits = Float((v * 10).rounded() / 10)
                                    },
                                    onFinished: {
                                        prefs.setPeriodHeaderHanging(hangingUnits)
                                    },
                                    hapticIntervals: 20) // -1...1 按 0.1 取整, 共 20 段
                                    .frame(height: 44)
                            }
                            .padding(.vertical, SettingsLayout.rowInset)
                        }
                    }
                    .padding(SettingsLayout.cardInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(colors.surfaceContainer)
                    .cornerRadius(SleepyShapes.large)

                    if layout == "legacy", !hideTime {
                        SettingsFlatCard(title: L10n.t("appearance_header_time_alignment"),
                                         options: [L10n.t("appearance_header_alignment_dash"), L10n.t("appearance_header_alignment_center")],
                                         selectedIndex: Binding(get: { timeAlignment == "center" ? 1 : 0 }, set: {
                                             timeAlignment = $0 == 1 ? "center" : "dash"
                                             prefs.setPeriodHeaderTimeAlignment(timeAlignment)
                                         }))
                    }

                    // v1.1.3 #576: 左侧节次栏字号与栏宽, 70%..150%, 默认 100%, 可一键恢复默认。
                    // 已接入真实周视图网格(CardsGridView, periodHeaderColumnSize/gridHeaderColumn),
                    // 上方实时预览与网格同一入口, 拖动滑杆时预览与网格同步变化。
                    VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
                        VStack(spacing: 4) {
                            Text("\(L10n.t("appearance_text_size"))  \(Int((headerFontScale * 100).rounded()))%")
                                .font(SettingsLayout.itemStyle)
                                .foregroundColor(colors.onSurfaceVariant)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            NativeBaselineSlider(
                                value: Double(headerFontScale),
                                range: Double(AppPrefs.PERIOD_HEADER_SIZE_RANGE.lowerBound)...Double(AppPrefs.PERIOD_HEADER_SIZE_RANGE.upperBound),
                                baseline: baselineHeaderFontScale.map { Double($0) },
                                label: L10n.t("appearance_text_size"),
                                valueText: "\(Int((headerFontScale * 100).rounded()))%",
                                onValueChange: { v in headerFontScale = Float((v * 20).rounded() / 20) },
                                onFinished: { prefs.setPeriodHeaderFontScale(headerFontScale) },
                                step: 0.05)
                                .frame(height: 44)
                        }
                        VStack(spacing: 4) {
                            Text("\(L10n.t("appearance_header_width"))  \(Int((headerWidthScale * 100).rounded()))%")
                                .font(SettingsLayout.itemStyle)
                                .foregroundColor(colors.onSurfaceVariant)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            NativeBaselineSlider(
                                value: Double(headerWidthScale),
                                range: Double(AppPrefs.PERIOD_HEADER_SIZE_RANGE.lowerBound)...Double(AppPrefs.PERIOD_HEADER_SIZE_RANGE.upperBound),
                                baseline: baselineHeaderWidthScale.map { Double($0) },
                                label: L10n.t("appearance_header_width"),
                                valueText: "\(Int((headerWidthScale * 100).rounded()))%",
                                onValueChange: { v in headerWidthScale = Float((v * 20).rounded() / 20) },
                                onFinished: { prefs.setPeriodHeaderWidthScale(headerWidthScale) },
                                step: 0.05)
                                .frame(height: 44)
                        }
                        Text(L10n.t("appearance_header_size_note"))
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.onSurfaceVariant)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ResetAppearanceButton(tag: "period-header-size-reset", label: L10n.t("appearance_reset_header_size")) {
                            headerFontScale = 1
                            headerWidthScale = 1
                            prefs.setPeriodHeaderFontScale(1)
                            prefs.setPeriodHeaderWidthScale(1)
                        }
                    }
                    .padding(SettingsLayout.cardInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(colors.surfaceContainer)
                    .cornerRadius(SleepyShapes.large)
                }
                .padding(16)
                .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            }
            .coordinateSpace(name: SettingsTopBarScrollProbe.space)
        }
        .background(colors.background)
        .navigationBarHidden(true)
        .onAppear { captureBaselines() }
    }

    private func captureBaselines() {
        guard baselineHanging == nil else { return }
        baselineHanging = hangingUnits
        baselineHeaderFontScale = headerFontScale
        baselineHeaderWidthScale = headerWidthScale
    }
}

// MARK: - 预览网格(样式选择)

/// 五种样式的实时预览 — 每张卡取网格当前真实列宽/行高/字号(currentGridPreviewMetrics +
/// metrics.header(当前选中样式)), 五张卡同宽同高同字号; 未选中的样式文字放不下时由
/// 单元格自身缩字, 选中后才按它自己解出的列宽显示, 渲染用的那一节节次取
/// metrics.sampleSlot(网格里的最后一节, 节号通常最宽)。
/// 选中态 primaryContainer, 未选中 surfaceContainer, 圆角 medium。
private struct HeaderStylePreviews: View {
    @Environment(\.localWakeUpColors) private var colors
    let layout: String
    let selectedStyle: String
    let hangingUnits: Float
    let showX: Bool
    // v1.0.62 B4: 旧式表头「隐藏时间行」实时值(预览卡与列宽同步反映)
    let hideTime: Bool
    let centerTime: Bool
    // v1.1.3 #576: 左侧节次栏字号/栏宽用户系数, 与真实网格同一入口共用。
    let fontScale: Float
    let widthScale: Float
    let onStyleSelected: (String) -> Void

    /// ← 原版本 styles: 五种样式的 FlowRow 标签
    private static let styles: [(String, String)] = [
        ("arabic", "1  2  3"),
        ("chinese", "一  二  三"),
        ("financial", "壹  贰  叁"),
        ("circled", "①  ②  ③"),
        ("roman", "Ⅰ  Ⅱ  Ⅲ"),
    ]

    /// 五个样式选项的卡片取网格当前的列宽、行高、字号和圆角, 与网格里的节次卡片一样大;
    /// 未选中的样式也用这个大小, 文字放不下时由单元格自行缩小, 选中后才按它自己的列宽显示;
    /// 五个样式共用同一次 metrics.header(selectedStyle) 求解结果。
    private var metrics: GridPreviewMetrics { currentGridPreviewMetrics() }

    private var column: GridHeaderColumn {
        metrics.header(layout: layout, style: selectedStyle, hangingUnits: CGFloat(hangingUnits),
                        showX: showX, hideTime: hideTime, centerTime: centerTime,
                        fontScale: CGFloat(fontScale), widthScale: CGFloat(widthScale))
    }

    private static let labelFont = UIFont.systemFont(ofSize: 11)
    private var labelSizes: [CGSize] {
        Self.styles.map { _, label in (label as NSString).size(withAttributes: [.font: Self.labelFont]) }
    }

    /// 外层方块的宽度: 卡片本身的列宽(全样式共用)与最长标签文字宽两者取大, 下限 60pt。
    private var tileContentWidth: CGFloat {
        max(60, column.size.width, labelSizes.map(\.width).max() ?? 0)
    }
    private var labelHeight: CGFloat { labelSizes.map(\.height).max() ?? 0 }

    var body: some View {
        // ← 对齐安卓 v1.1.3: 行距 8 改 controlGap(12)。
        VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
            Text(L10n.t("appearance_header_preview"))
                .font(SettingsLayout.cardTitleStyle)   // ← titleSmall
                .foregroundColor(colors.onSurface)

            // ← FlowRow 等价: 换行流式布局
            FlowLayout(spacing: 8, estimatedWidths: Self.styles.map { _ in tileContentWidth + 12 }, items: Self.styles) { _, pair in
                styleCard(value: pair.0, label: pair.1)
            }
        }
    }

    private func styleCard(value: String, label: String) -> some View {
        let isSelected = value == selectedStyle
        let column = self.column
        let shape = RoundedRectangle(cornerRadius: 8 * metrics.scale * min(metrics.cornerRatio, 1))
        return Button {
            onStyleSelected(value)
        } label: {
            // ← 对齐安卓 v1.1.3: 行距 5 改 descriptionGap(4, 对应安卓 Spacing.xxs)。
            VStack(spacing: SettingsLayout.descriptionGap) {
                // 预览卡: 宽高取网格当前真实列宽/行高(currentGridPreviewMetrics), 全部样式共用
                // 同一尺寸; 整列对齐(sharedPlacement/legacyAxis)只属于选中的样式, 其余各自居中。
                // 3pt 内边距在卡面之内, 与 SingleTimeHeadCell 的 3dp 内边距逐层相等。
                PeriodHeaderCellContent(
                    displayStart: metrics.sampleSlot.displayStart,
                    displayEnd: metrics.sampleSlot.displayEnd,
                    nodeStart: metrics.sampleSlot.nodeStart,
                    nodeEnd: metrics.sampleSlot.nodeEnd,
                    isPlaceholder: metrics.sampleSlot.isPlaceholder,
                    layout: layout,
                    style: value,
                    scale: metrics.scale,
                    hangingUnitsOverride: CGFloat(hangingUnits),
                    showXOverride: showX,
                    hideTimeOverride: hideTime,
                    centerTimeOverride: centerTime,
                    sharedFont: column.font,
                    sharedPlacement: isSelected ? column.placements?.last : nil,
                    sharedLegacyAxis: isSelected ? column.legacyAxis : nil,
                    textScale: column.size.textScale)
                .padding(periodHeaderCardPadDp * metrics.scale)
                .frame(width: column.size.width, height: metrics.headerCardHeight)
                .background(colors.surfaceContainerLow)
                .clipShape(shape)

                Text(label)
                    .frame(height: labelHeight)
                    .font(.system(size: 11))   // ← labelSmall
                    .foregroundColor(isSelected ? colors.onPrimaryContainer : colors.onSurfaceVariant)
            }
            // ← 对齐安卓 v1.1.3: 内距 6 改 headerGap(8, 对应安卓 Spacing.xs)。
            .padding(SettingsLayout.headerGap)
            // 五个样式方块同宽(tileContentWidth), 与里面的节次卡片宽度各自独立。
            .frame(width: tileContentWidth)
            .background(isSelected ? colors.primaryContainer : colors.surfaceContainer)
            .cornerRadius(SleepyShapes.medium)
        }
        .buttonStyle(SleepyButtonStyle())
    }
}

// MARK: - 简易流式布局(← Compose FlowRow)

/// 水平流式排列, 放不下自动换行 — Compose FlowRow 的 SwiftUI 等价。
private struct FlowLayout<Item, Content: View>: View {
    let spacing: CGFloat
    let estimatedWidths: [CGFloat]
    let items: [Item]
    @ViewBuilder let content: (Int, Item) -> Content
    @State private var containerWidth: CGFloat = 0

    var body: some View {
        Group {
            if #available(iOS 16.0, *) {
                FlowWrappingLayout(spacing: spacing) {
                    ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                        content(idx, item)
                    }
                }
            } else {
                let rows = Self.wrappedRows(widths: estimatedWidths, maxWidth: containerWidth, spacing: spacing)
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, indices in
                        HStack(spacing: spacing) {
                            ForEach(indices, id: \.self) { idx in
                                content(idx, items[idx])
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: FlowWidthPreferenceKey.self, value: proxy.size.width)
                    }
                )
                .onPreferenceChange(FlowWidthPreferenceKey.self) { containerWidth = $0 }
            }
        }
    }

    private static func wrappedRows(widths: [CGFloat], maxWidth: CGFloat, spacing: CGFloat) -> [[Int]] {
        guard !widths.isEmpty else { return [] }
        let limit = maxWidth > 0 ? maxWidth : CGFloat.greatestFiniteMagnitude
        var rows: [[Int]] = [[]]
        var rowWidth: CGFloat = 0
        for (idx, w) in widths.enumerated() {
            let needed = rows[rows.count - 1].isEmpty ? w : rowWidth + spacing + w
            if !rows[rows.count - 1].isEmpty && needed > limit {
                rows.append([idx])
                rowWidth = w
            } else {
                rows[rows.count - 1].append(idx)
                rowWidth = needed
            }
        }
        return rows
    }
}

private struct FlowWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

@available(iOS 16.0, *)
private struct FlowWrappingLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = proposal.width ?? .infinity
        var y: CGFloat = 0
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let needed = rowWidth == 0 ? size.width : rowWidth + spacing + size.width
            if rowWidth > 0 && needed > limit {
                maxUsedWidth = max(maxUsedWidth, rowWidth)
                y += rowHeight + spacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = needed
                rowHeight = max(rowHeight, size.height)
            }
        }
        maxUsedWidth = max(maxUsedWidth, rowWidth)
        return CGSize(width: proposal.width ?? maxUsedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX + 0.5 {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
