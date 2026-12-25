import SwiftUI
import WidgetKit
import Combine
import GRDB

enum WideGridPreviewStatus { case loading, ready, empty, noTable, unavailable, error }

/// Screen-owned observation and cancellation. No stock courses are substituted for the binding.
@MainActor final class WeekGridWidePreviewModel: ObservableObject {
    @Published private(set) var frame: WeekData?
    @Published private(set) var status: WideGridPreviewStatus = .loading
    @Published private(set) var now = Date()
    private var observation: AnyCancellable?
    private var loadTask: Task<Void, Never>?
    private var kind: String = WeekGridWideMode.vertical.widgetKind

    func start(kind: String) {
        stop()
        self.kind = kind
        guard let repo = WidgetLoader.makeRepo() else { status = .error; return }
        observation = ValueObservation.tracking { db -> [Row] in
            // Observing every row also catches edits with unchanged course/table counts.
            try ["time_tables", "courses", "period_tables", "course_colors"].flatMap {
                try Row.fetchAll(db, sql: "SELECT * FROM \($0)")
            }
        }
        .publisher(in: repo.database.dbQueue)
        .sink(receiveCompletion: { [weak self] result in
            if case .failure = result { self?.status = .error }
        }, receiveValue: { [weak self] _ in self?.refresh() })
    }

    func refresh() {
        loadTask?.cancel()
        // ← #533 拖动契约: 已有旧帧时保留旧帧重取 (外观滑杆拖动触发的 refresh
        // 不退化成加载态); 仅首次装载显示 loading。
        if frame == nil { status = .loading }
        let requestedKind = kind
        guard let mode = WeekGridWideMode(kind: requestedKind) else { status = .unavailable; return }
        loadTask = Task {
            let binding = WidgetBindingStore.get(requestedKind)
            let settings = WeekGridWideSettingsStore.read(kind: requestedKind)
            let alias = AppPrefs.shared.isWidgetUseAlias()
            let theme = AppPrefs.shared.getThemeKey()
            let date = Date()
            let source = await WidgetWeekDataLoader.resolve(requestedKind, now: date)
            let data = await WeekGridWideDataLoader.dataForSource(source, mode: mode, now: date)
            guard !Task.isCancelled, requestedKind == kind,
                  binding == WidgetBindingStore.get(requestedKind),
                  settings == WeekGridWideSettingsStore.read(kind: requestedKind),
                  alias == AppPrefs.shared.isWidgetUseAlias(), theme == AppPrefs.shared.getThemeKey() else { return }
            now = date
            frame = data
            status = source == nil ? .noTable : data.days.allSatisfy { $0.courses.isEmpty } ? .empty : .ready
        }
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        observation?.cancel()
        observation = nil
    }
}

struct WidgetEditWideGridSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var previews = WeekGridWidePreviewModel()
    let scope: WidgetEditScope

    static func appliesTo(kind: String) -> Bool { WeekGridWideMode(kind: kind) != nil }

    var body: some View {
        if Self.appliesTo(kind: scope.kind) {
            VStack(alignment: .leading, spacing: SettingsLayout.headerGap) {
                // ← v1.1.0 WidgetEditWideGridSection.kt titleRes = widget_wide_grid_preview
                //   ("Widget preview"/组件预览): 分区标题对齐安卓; 下方 Picker 是 iOS
                //   liquidGlass 侧布局选择器专属语义, 保留 widget_wide_grid_layout。
                SectionHeader(title: L10n.format("widget_wide_grid_preview"))
                    .padding(.horizontal, SettingsLayout.cardInset)
                    .accessibilityIdentifier("widget_edit_wide_heading")
                VStack(alignment: .leading, spacing: 12) {
                    if let message = statusMessage {
                        Text(message).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                            .accessibilityIdentifier("wide-preview-status")
                    }
                    previewCard(for: scope.wideGridSettings.mode)
                    if scope.wideGridSettings.mode == .horizontal {
                        if style == .liquidGlass {
                            Picker(L10n.format("widget_wide_grid_layout"), selection: Binding(
                                get: { scope.wideGridSettings.labelSide },
                                set: { scope.onWideGridSettingsChange(WeekGridWideSettings(mode: .horizontal, labelSide: $0)) }
                            )) {
                                ForEach(WeekGridWideLabelSide.allCases, id: \.self) { side in
                                    Text(L10n.format(side.labelKey))
                                        .tag(side)
                                        .accessibilityIdentifier("wide-label-\(side.rawValue)")
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .tint(colors.primary)
                            .accessibilityIdentifier("wide-label-picker")
                        } else {
                            ForEach(WeekGridWideLabelSide.allCases, id: \.self) { side in
                                Button { scope.onWideGridSettingsChange(WeekGridWideSettings(mode: .horizontal, labelSide: side)) } label: {
                                    HStack(spacing: 12) {
                                        MaterialSelectionIndicator(kind: .radio, selected: scope.wideGridSettings.labelSide == side)
                                            .frame(width: 48, height: 48)
                                        Text(L10n.format(side.labelKey))
                                        Spacer()
                                    }
                                    .foregroundColor(colors.onSurface).padding(8)
                                }
                                .buttonStyle(SleepyButtonStyle())
                                .accessibilityAddTraits(scope.wideGridSettings.labelSide == side ? .isSelected : [])
                                .accessibilityIdentifier("wide-label-\(side.rawValue)")
                            }
                        }
                    }
                }
            }
            .task(id: refreshKey) { previews.start(kind: scope.kind) }
            .onDisappear { previews.stop() }
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
                if scenePhase == .active { previews.refresh() }
            }
            .onReceive(NotificationCenter.default.publisher(for: L10n.didChangeNotification)) { _ in
                if scenePhase == .active { previews.refresh() }
            }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
                if scenePhase == .active { previews.refresh() }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active { previews.start(kind: scope.kind) } else { previews.stop() }
            }
            .onChange(of: colorScheme) { _ in previews.refresh() }
        }
    }

    private func previewCard(for mode: WeekGridWideMode) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.format(mode.labelKey))
                .font(SettingsLayout.cardTitleStyle)
                .foregroundColor(colors.onSurface)
                .accessibilityIdentifier("wide-preview-caption-\(mode.rawValue)")
            preview(for: mode)
        }
        .padding(SettingsLayout.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
    }

    @ViewBuilder
    private func preview(for mode: WeekGridWideMode) -> some View {
        if let data = previews.frame {
            WeekGridWideWidgetEntryView(entry: WeekGridWideWidgetEntry(date: previews.now,
                data: data, settings: WeekGridWideSettings(mode: mode, labelSide: scope.wideGridSettings.labelSide)))
                .environment(\.sleepyWidgetGalleryFamily, .systemMedium)
                .environment(\.sleepyWidgetGalleryDate, previews.now)
                // ← #533: 预览消费当前外观 (拖动实时落库 → scope 即时重读);
                // refresh() 保留旧帧, 拖动期间不退化加载态。
                .environment(\.sleepyWidgetAppearanceOverride, scope.appearance)
                .aspectRatio(329.0 / 158.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .allowsHitTesting(false)
                .accessibilityIdentifier("wide-preview-\(mode.rawValue)")
        } else {
            ZStack {
                if previews.status == .loading { SleepyLoadingIndicator() }
                else { Text(statusMessage ?? L10n.format("widget_wide_grid_preview_error")).font(SettingsLayout.descriptionStyle) }
            }
            .frame(maxWidth: .infinity).aspectRatio(329.0 / 158.0, contentMode: .fit)
        }
    }

    private var refreshKey: String {
        "\(scope.kind)|\(scope.currentBinding ?? 0)|\(scope.useAlias)|\(scope.wideGridSettings.mode)|\(scope.wideGridSettings.labelSide)"
    }

    private var statusMessage: String? {
        switch previews.status {
        case .loading: return L10n.format("loading")
        case .ready: return nil
        case .empty: return L10n.format("widget_wide_grid_empty")
        case .noTable: return L10n.format("widget_create_schedule")
        case .unavailable: return L10n.format("widget_wide_grid_unavailable")
        case .error: return L10n.format("widget_wide_grid_preview_error")
        }
    }
}
