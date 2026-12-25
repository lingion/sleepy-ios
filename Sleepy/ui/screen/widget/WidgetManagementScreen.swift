// WidgetManagementScreen.swift — ← ui/screen/widget/WidgetManagementScreen.kt
// 列出桌面上已放置的 Sleepy 小组件,点击行进入 WidgetEditScreen 选该组件呈现的课表。
// 空态文案引导去系统桌面添加(添加动作完全在 launcher,App 内无法代劳)。
//
// v1.0.62 B4 (+34 对齐): ①标题栏右上「＋」进 WidgetGallery 画廊页直接添加;
//   ②画廊 pin/编辑绑定后回本页重扫已放置实例(原版本 ON_RESUME 重扫同义);
//   ③空态文案改 widget_manage_empty_v2(引导右上「＋」)。
//
// ★ 平台差异(差异表#8 附注): 原版本 用 AppWidgetManager.getAppWidgetIds 枚举 10 个
//   receiver 变体的已放置实例;iOS 等价物 = WidgetCenter.getCurrentConfigurations(),
//   返回的 WidgetInfo 只有 kind + family,无稳定实例 ID → 行键 = kind+family,
//   同 kind 的多实例显示为相同行(粒度上限即 per-kind,见 WidgetBindingStore.swift 头注)。

import SwiftUI
import WidgetKit

// ← PlacedWidgetItem — 原版本 1:1, 实例 ID 换成 kind(平台差异表#8)
struct PlacedWidgetItem: Identifiable {
    let kind: String
    let family: WidgetFamily
    let tableName: String?
    var id: String { kind + "|" + family.description }
    // ← variant.displayNameRes — kind → 既有 widget 标签键 (WidgetVariantInfo.kt 顺序)
    var displayName: String {
        allWidgetVariants.first { $0.kind == kind }.map { L10n.format($0.displayNameKey) } ?? kind
    }
}

// ← WidgetManagementViewModel.reload 的取数序列(AppWidgetManager 枚举 + 绑定表名)。
//   async 形态 iOS 16+, 部署目标 15.6 → completion API + withCheckedContinuation。
//   v1.0.62 B4: internal 化 — WidgetSettingsScreen 页尾「刷新所有小组件」按钮的
//   存在条件与「添加或管理」列表同一条数据源(单一真源, 零新通路)。
func loadPlacedWidgets() async -> [PlacedWidgetItem] {
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("-SLEEPY_UI_TEST_SEED"), arguments.contains("-SLEEPY_UI_TEST_PLACED_WIDGETS") {
        // Only the host's installed-widget list is injected. Rows, editors,
        // bindings, settings stores, loaders and preview views remain production code.
        return WeekGridWideMode.allCases.map {
            PlacedWidgetItem(kind: $0.widgetKind, family: .systemMedium, tableName: nil)
        }
    }
    guard let repo = WidgetLoader.makeRepo() else {
        return []
    }
    let infos: [WidgetInfo] = await withCheckedContinuation { cont in
        WidgetCenter.shared.getCurrentConfigurations { result in
            cont.resume(returning: (try? result.get()) ?? [])
        }
    }
    let knownKinds = Set(allWidgetVariants.map(\.kind))
    return infos.filter { knownKinds.contains($0.kind) }.map { info in
        PlacedWidgetItem(
            kind: info.kind,
            family: info.family,
            // ← tableName = 绑定表名,nil = 跟随默认(widget_edit_default_label)
            tableName: WidgetBindingStore.resolveBoundTable(info.kind, repo: repo)?.name
        )
    }
}

struct WidgetManagementScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    @Environment(\.scenePhase) private var scenePhase
    let onDismiss: () -> Void
    var loadItems: () async -> [PlacedWidgetItem] = loadPlacedWidgets

    // ← vm.state (WidgetManagementViewModel)
    @State private var items: [PlacedWidgetItem] = []
    // 点击行 → 编辑页(等价 原版本 onSelect(id) 导航)
    @SleepyNavigationState private var editTarget: PlacedWidgetItem? = nil
    // v1.0.62 B4: 标题栏右上「＋」进画廊页直接添加(设计 §3)
    @SleepyNavigationState private var showGallery = false

    @State private var topScrolled = false

    var body: some View {
        VStack(spacing: 0) {
            // ← TopAppBar + actions{ IconButton(Add) }: 48pt触控槽与 Android 同源。
            SettingsTopBar(title: L10n.format("widget_manage_title"), scrolled: topScrolled, onBack: onDismiss) {
                Button(action: { showGallery = true }) {
                    AndroidMaterialIcon(name: .add, size: 24)   // ← 原 Icon 默认 24dp
                        .frame(width: uiStyle == .classic ? 48 : 34, height: uiStyle == .classic ? 48 : 34)
                        .foregroundColor(colors.onBackground)
                        .contentShape(Rectangle())
                }
                .sleepyPlatformButtonStyle(cornerRadius: 20, compact: true, shape: .circle)
                .frame(width: 48, height: 48)
                .accessibilityIdentifier("widget_gallery_add")
                .accessibilityLabel(L10n.format("widget_gallery_title"))
                .padding(.trailing, 4)   // ← TopAppBarHorizontalPadding 4dp
            }
            if items.isEmpty {
                VStack(spacing: 16) {
                    Text(L10n.format("widget_manage_empty_v2"))
                        .font(SleepyTypography.bodyLarge)
                        .foregroundColor(colors.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    Button { showGallery = true } label: {
                        Text(L10n.format("widget_gallery_title"))
                            .font(SleepyTypography.labelLarge)
                            .foregroundColor(colors.onSecondaryContainer)
                            .padding(.horizontal, 24)
                            .frame(height: uiStyle == .liquidGlass ? nil : 48)
                            .sleepyControlSurface(cornerRadius: SleepyShapes.large,
                                                  tint: colors.secondaryContainer, prominent: true)
                    }
                    .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                    .frame(minHeight: 48)
                    .tint(colors.secondaryContainer)
                    .accessibilityIdentifier("widget_empty_gallery")
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items) { item in
                            PlacedWidgetRow(item: item) { editTarget = item }
                        }
                    }
                    .padding(.horizontal, 16)
                    // ← 原版本 WidgetManagementScreen.kt L97 仅 horizontal 16, 无纵向 padding
                    .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
                }
                .coordinateSpace(name: SettingsTopBarScrollProbe.space)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(colors.background)
        .task { items = await loadItems() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { items = await loadItems() }
            }
        }
        .sleepyNavigationPage(item: $editTarget, changes: _editTarget.changes, onDismiss: {
            Task { items = await loadItems() }
        }, canvas: {
            colors.background.ignoresSafeArea()
        }) { target in
            // ← family 透传 (设计 §6): 编辑页族门控 (滚动/三天窗口节) 依据
            WidgetEditScreen(kind: target.kind, family: target.family,
                             onDismiss: { editTarget = nil })
        }
        .sleepyNavigationPage(isPresented: $showGallery, changes: _showGallery.changes, onDismiss: {
            Task { items = await loadItems() }
        }, canvas: {
            colors.background.ignoresSafeArea()
        }) {
            WidgetGalleryScreen(onDismiss: { showGallery = false })
        }
    }
}

// 已放置小组件行: 与其他列表卡片同一套底色、圆角与内边距
private struct PlacedWidgetRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let item: PlacedWidgetItem
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack {
                // ← 原版本 PlacedWidgetRow L123 Column 无 verticalArrangement → 间距 0
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(item.displayName)
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurface)
                    // ← tableName ?: widget_edit_default_label
                    Text(item.tableName ?? L10n.format("widget_edit_default_label"))
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
            }
            .padding(SettingsLayout.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier("widget_manage_row_\(item.kind)")
    }
}
