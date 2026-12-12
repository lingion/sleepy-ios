// General settings and backup share their existing preference and migration actions.
// ← v1.1.0 #519: 显示设置内容体已迁至 ScheduleDisplayScreen(CommonDisplaySettings/
//   WeekDisplaySettings/GridDisplaySettings), 本页只余 通用(.general) 与 备份(.backup)。
import SwiftUI
import WidgetKit
import UniformTypeIdentifiers

@MainActor
struct GeneralSettingsScreen: View {
    enum Section { case general, backup }
    @Environment(\.localWakeUpColors) private var colors
    let onDismiss: () -> Void

    /// viewModel 形参保留(调用方 SleepyApp/MineScreen 仍传 scheduleViewModel, 签名不破);
    /// 原 issue#44 节假日二级页接线已随显示设置迁出 — 节假日页现由 Mine「节假日」行直达,
    /// 其 tableId/refreshTransfer 接线在 MineScreen。
    var viewModel: ScheduleViewModel? = nil
    var section: Section = .general

    private var pageTitle: String {
        switch section {
        case .general: return L10n.format("mine_general")
        case .backup: return L10n.format("settings_backup")
        }
    }

    // ← v1.1.0 #519: 显示设置内容体整体迁出至 ScheduleDisplayScreen
    //   (CommonDisplaySettings/WeekDisplaySettings/GridDisplaySettings),
    //   偏好读写与刷新回调随迁, 本页只余通用与备份两节。
    // ★ v1.0.61 数据迁移组(GeneralSettingsScreen.kt 分组⑥)
    @State private var migrationBusy = false
    @State private var webDAVBusy = false
    @State private var pendingImport: MigrationPreparedArchive?
    @State private var showImportDialog = false
    @State private var showExportPicker = false
    @State private var showImportPicker = false
    @State private var exportURL: URL? = nil
    @State private var migrationToast: String? = nil

    // ── 数据迁移(runMigrationImport / onMigrationExportClick / launchers) ──

    private func runMigrationImport(_ mode: MigrationExecutor.ImportMode) {
        guard !migrationBusy, !webDAVBusy, let prepared = pendingImport else { return }
        pendingImport = nil
        migrationBusy = true
        Task.detached(priority: .userInitiated) {
            let db = AppDatabase.getShared()
            let store = RuntimeMigrationPrefsStore()
            do {
                let report = try MigrationExecutor.apply(
                    prepared, mode: mode, prefsStore: store,
                    courseDao: db.courseDao, timeTableDao: db.timeTableDao,
                    periodTableDao: db.periodTableDao, importDraftDao: db.importDraftDao,
                    dbQueue: db.dbQueue
                )
                await MainActor.run {
                    migrationBusy = false
                    // ← 原版本 Toast settings_migration_import_done(课表数, 课程数)
                    migrationToast = L10n.format("settings_migration_import_done",
                                                 report.counts.timeTables, report.counts.courses)
                    // 偏好与小组件配置可能被替换, 迁移后统一刷新小组件
                    WidgetCenter.shared.reloadAllTimelines()
                    // 成就：导入备份
                    AchievementTracker.shared.checkImportBackup()
                }
            } catch {
                NSLog("SleepyMigration: import failed: %@", String(describing: error))
                await MainActor.run {
                    migrationBusy = false
                    migrationToast = L10n.format("settings_migration_import_fail")
                }
            }
        }
    }

    private nonisolated static func makeCompleteBackup() throws -> Data {
        try Task.checkCancellation()
        let db = AppDatabase.getShared()
        return try MigrationExecutor.export(
            selected: [.DATABASE, .PREFERENCES, .WIDGETS],
            prefsStore: RuntimeMigrationPrefsStore(),
            courseDao: db.courseDao, timeTableDao: db.timeTableDao,
            periodTableDao: db.periodTableDao, importDraftDao: db.importDraftDao,
            dbQueue: db.dbQueue
        ).bytes
    }

    private func onMigrationExportClick() {
        guard !migrationBusy, !webDAVBusy, pendingImport == nil else { return }
        migrationBusy = true
        Task.detached(priority: .userInitiated) {
            do {
                let bytes = try Self.makeCompleteBackup()
                // ← 原 stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US)
                let f = DateFormatter()
                f.dateFormat = "yyyyMMdd-HHmmss"
                f.locale = Locale(identifier: "en_US_POSIX")
                let fileName = "sleepy-backup-\(f.string(from: Date())).sleepybackup"
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(fileName)
                try bytes.write(to: url)
                await MainActor.run {
                    // Keep the lock until the save panel finishes or is dismissed.
                    exportURL = url
                    showExportPicker = true
                }
            } catch {
                NSLog("SleepyMigration: collect failed: %@", String(describing: error))
                await MainActor.run {
                    migrationBusy = false
                    migrationToast = L10n.format("settings_migration_export_fail")
                }
            }
        }
    }

    private func onImportFileResult(_ result: Result<[URL], Error>) {
        guard !migrationBusy, !webDAVBusy, pendingImport == nil,
              case .success(let urls) = result, let url = urls.first else { return }
        migrationBusy = true
        Task.detached(priority: .userInitiated) {
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            do {
                let prepared = try MigrationPreparedArchive.decode(Data(contentsOf: url))
                await MainActor.run {
                    migrationBusy = false
                    stageRestore(prepared)
                }
            } catch {
                await MainActor.run {
                    migrationBusy = false
                    migrationToast = L10n.t("settings_migration_import_fail")
                }
            }
        }
    }

    /// Neither source can write until the common confirmation chooses a mode.
    private func stageRestore(_ prepared: MigrationPreparedArchive) {
        guard !migrationBusy, pendingImport == nil else { return }
        pendingImport = prepared
        showImportDialog = true
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: pageTitle, onBack: onDismiss)
            ScrollView {
                VStack(spacing: SettingsLayout.cardGap) {
                    if section == .general {
                        LanguageSection()
                        SettingsSection(title: L10n.format("settings_performance")) {
                            InfoCard {
                                Text(L10n.format("settings_ios_refresh_policy"))
                                    .font(.system(size: 14))
                                    .foregroundColor(colors.onSurfaceVariant)
                            }
                        }
                        SettingsSection(title: L10n.format("settings_editing")) {
                            UndoDepthSettingsRow()
                                .padding(.horizontal, 16)
                                .background(colors.surfaceContainer)
                                .cornerRadius(SleepyShapes.large)
                        }
                    } else {
                        MigrationSection(busy: migrationBusy || webDAVBusy,
                                         onExport: onMigrationExportClick,
                                         onImport: {
                            if !migrationBusy && !webDAVBusy && pendingImport == nil { showImportPicker = true }
                        })
                        WebDAVBackupSection(busy: $webDAVBusy,
                                            localBusy: migrationBusy || showImportPicker || showExportPicker || pendingImport != nil,
                                            makeArchive: Self.makeCompleteBackup,
                                            onRestore: stageRestore)
                    }
                }
                .padding(16)
            }
        }
        .background(colors.background)
        .navigationBarHidden(true)
        // ← 原版本 Toast(迁移结果) → 底部胶囊浮层(仓库同款, 1.8s 自动消失)
        .overlay(alignment: .bottom) {
            if let msg = migrationToast {
                Text(msg)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colors.onSurface)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(colors.surfaceContainerHigh)
                    .cornerRadius(SleepyShapes.large)
                    .padding(.bottom, 24)
                    .transition(.opacity)
                    .task(id: msg) {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation { migrationToast = nil }
                    }
                    .accessibilityIdentifier("settings_migration_toast")
            }
        }
        // ← 原版本 AlertDialog(导入模式选择): 标题/正文/覆盖·合并/取消
        .alert(L10n.format("settings_migration_import_dialog_title"),
               isPresented: $showImportDialog) {
            Button(L10n.format("settings_migration_import_overwrite")) {
                runMigrationImport(.OVERWRITE)
            }
            Button(L10n.format("settings_migration_import_merge")) {
                runMigrationImport(.MERGE)
            }
            Button(L10n.format("cancel"), role: .cancel) {
                pendingImport = nil
            }
        } message: {
            Text(L10n.format("settings_migration_import_dialog_text"))
        }
        // Host .fileExporter and .fileImporter on separate zero-hit views so iOS < 17
        // SwiftUI does not drop the second document presenter after exporting once.
        .background {
            Color.clear
                .allowsHitTesting(false)
                .fileExporter(isPresented: $showExportPicker,
                              document: ExportedBackupFile(url: exportURL),
                              contentType: UTType.data,
                              defaultFilename: exportURL.map { $0.deletingPathExtension().lastPathComponent } ?? "sleepy-backup") { result in
                    migrationBusy = false
                    switch result {
                    case .success:
                        migrationToast = L10n.format("settings_migration_export_ok")
                    case .failure(let error):
                        // Reported cancellation errors are also silent.
                        if error is CancellationError { return }
                        NSLog("SleepyMigration: export failed: %@", String(describing: error))
                        migrationToast = L10n.format("settings_migration_export_fail")
                    }
                }
        }
        .onChange(of: showExportPicker) { presented in
            // fileExporter dismisses on cancellation without invoking
            // its completion handler. Release the lock in both paths.
            if !presented { migrationBusy = false }
        }
        // ← 原版本 OpenDocument(["application/zip","application/octet-stream"])
        //   = UTType.zip + UTType.data(octet-stream); .sleepybackup 内容即 zip,
        //   动态 extension UTType 不进 allowedContentTypes(未声明类型有崩溃风险)
        .background {
            Color.clear
                .allowsHitTesting(false)
                .fileImporter(isPresented: $showImportPicker,
                              allowedContentTypes: [.zip, .data],
                              allowsMultipleSelection: false,
                              onCompletion: onImportFileResult)
        }
    }
}


// ← 分组② 小组件 — v1.0.62 B4 整块移出至 WidgetSettingsScreen(独立页, 「我的」页进入;
//   原版本 GeneralSettingsScreen.kt −78 同口径: widget 块自通用页移出)。
//   偏好键零迁移: settings_widget_colorless / separator / nearest_busy_day 三开关
//   与「管理桌面小组件」入口行现宿主于 ui/screen/mine/WidgetSettingsScreen.swift。

// Language choices open an anchored native menu in both appearances.
private struct LanguageSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @State private var language: String = AppPrefs.shared.getLanguage()

    private let languages: [(String, String)] = [
        ("zh-CN", "简体中文"),
        ("zh-TW", "繁體中文"),
        ("en", "English"),
        ("ja", "日本語"),
        ("es", "Español")
    ]

    var body: some View {
        let currentLabel = languages.first { $0.0 == language }?.1 ?? language
        SettingsSection(title: L10n.format("settings_language"), first: true) {
            nativeLanguageMenu(currentLabel: currentLabel)
        }
    }

    private func nativeLanguageMenu(currentLabel: String) -> some View {
        Menu {
            Picker(L10n.format("settings_language"), selection: Binding(
                get: { language },
                set: { code in
                    guard code != language else { return }
                    // Let the native menu finish its selection before rebuilding the locale.
                    DispatchQueue.main.async {
                        language = code
                        AppPrefs.shared.setLanguage(code)
                        LocaleHelper.applyLanguage(code)
                    }
                }
            )) {
                ForEach(languages, id: \.0) { code, label in
                    Text(label).tag(code)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 12) {
                Text(L10n.format("settings_language"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colors.onSurface)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(currentLabel)
                        .font(.system(size: 16))
                        .lineLimit(1)
                    AndroidSettingsIcon(name: .expandMore, size: 16)
                }
                .foregroundColor(colors.onSurfaceVariant)
                .frame(maxWidth: 180, alignment: .trailing)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .buttonStyle(.plain)
        .accessibilityIdentifier("card_language")
        .accessibilityValue(currentLabel)
    }

}

/// The UI exposes Android's three modes while retaining the legacy integer key:
/// 0 = Off, any negative = Unlimited, positive = Limited.
enum UndoDepthMode: Hashable {
    case off, limited, unlimited

    init(depth: Int) {
        switch depth {
        case 0: self = .off
        case ..<0: self = .unlimited
        default: self = .limited
        }
    }

    var storedDepth: Int {
        switch self {
        case .off: return 0
        case .limited: return AppPrefs.DEFAULT_UNDO_DEPTH
        case .unlimited: return -1
        }
    }
}

/// Android's digits-only count draft: at most six ASCII digits; only a positive
/// integer can be committed. Empty/zero drafts remain editable without disabling undo.
enum UndoDepthInput {
    static func accepts(_ text: String) -> Bool {
        text.count <= 6 && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func value(_ text: String) -> Int? {
        guard accepts(text), let value = Int(text), value > 0 else { return nil }
        return value
    }
}

private struct UndoDepthSettingsRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @State private var mode = UndoDepthMode(depth: AppPrefs.shared.getUndoDepth())
    @State private var input: String
    @State private var committedDepth: Int
    @State private var inputInvalid = false
    @FocusState private var undoFieldFocused: Bool

    init() {
        let depth = AppPrefs.shared.getUndoDepth()
        _mode = State(initialValue: UndoDepthMode(depth: depth))
        let positive = depth > 0 ? depth : AppPrefs.DEFAULT_UNDO_DEPTH
        _committedDepth = State(initialValue: positive)
        _input = State(initialValue: String(positive))
    }

    // Temporary fallbacks remain local until the shared strings gain these keys.
    private func localized(_ key: String, defaultValue: String) -> String {
        NSLocalizedString(key, bundle: LocaleHelper.currentBundle(), value: defaultValue, comment: "")
    }

    private func apply(_ depth: Int) {
        if depth > 0 { committedDepth = depth }
        AppPrefs.shared.setUndoDepth(depth)
        UndoManager.shared.applyMaxDepth(depth)
    }

    private func commitOrRestoreDraft() {
        if let value = UndoDepthInput.value(input) {
            input = String(value)
            inputInvalid = false
            apply(value)
        } else {
            let fallback = max(1, committedDepth)
            input = String(fallback)
            inputInvalid = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.controlGap) {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(localized("settings_undo_depth", defaultValue: "Undo history depth"))
                    .font(SettingsLayout.headingStyle)
                    .foregroundColor(colors.onSurface)
                Text(localized("settings_undo_experiment", defaultValue: "Experimental. History is stored in memory and clears when the app process ends."))
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(localized("settings_undo_mode", defaultValue: "History limit"))
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.onSurface)
            SegmentedSwitcher(
                options: [
                    (UndoDepthMode.off, localized("settings_undo_off", defaultValue: "Off")),
                    (.limited, localized("settings_undo_limited", defaultValue: "Limited")),
                    (.unlimited, localized("settings_undo_unlimited", defaultValue: "Unlimited"))
                ],
                selected: mode,
                onSelect: { selected in
                    mode = selected
                    inputInvalid = false
                    undoFieldFocused = false
                    let depth: Int
                    switch selected {
                    case .off: depth = 0
                    case .unlimited: depth = -1
                    case .limited:
                        depth = UndoDepthInput.value(input) ?? AppPrefs.DEFAULT_UNDO_DEPTH
                        input = String(depth)
                    }
                    apply(depth)
                },
                containerColor: colors.surfaceContainerHighest,
                accessibilityTitle: localized("settings_undo_mode", defaultValue: "History limit")
            )

            if mode == .limited {
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(localized("settings_undo_depth_label", defaultValue: "Undo history depth input"))
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(inputInvalid ? colors.error : colors.onSurfaceVariant)
                    TextField("", text: Binding(
                        get: { input },
                        set: { text in
                            guard UndoDepthInput.accepts(text) else { return }
                            input = text
                            inputInvalid = UndoDepthInput.value(text) == nil
                        }
                    ))
                    .keyboardType(.numberPad)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .submitLabel(.done)
                    .focused($undoFieldFocused)
                    .onChange(of: undoFieldFocused) { focused in
                        if !focused {
                            DispatchQueue.main.async { commitOrRestoreDraft() }
                        }
                    }
                    .onSubmit {
                        undoFieldFocused = false
                        DispatchQueue.main.async { commitOrRestoreDraft() }
                    }
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button(localized("done", defaultValue: "Done")) {
                                undoFieldFocused = false
                                commitOrRestoreDraft()
                            }
                            .accessibilityIdentifier("general_undo_depth_done")
                        }
                    }
                    .onDisappear {
                        if mode == .limited { commitOrRestoreDraft() }
                    }
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(localized("settings_undo_depth_label", defaultValue: "Undo history depth input"))
                    .accessibilityIdentifier("general_undo_depth_field")
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(colors.surfaceContainerHigh)
                    .cornerRadius(SleepyShapes.large)
                    .overlay(alignment: .trailing) {
                        if inputInvalid {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundColor(colors.error)
                                .padding(.trailing, 12)
                                .accessibilityIdentifier("general_undo_depth_invalid")
                        }
                    }
                    Text(localized("settings_undo_count_hint", defaultValue: "Enter a positive number of steps."))
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(inputInvalid ? colors.error : colors.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("general_undo_depth_hint")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// ← 分组⑥ 数据迁移 (.sleepybackup 全量迁移): 导出行 / 导入行
//   busy 时两行内容半透明(alpha 0.5), 重复点击由回调自身的 busy 守卫挡掉(同 原版本)。
private struct MigrationSection: View {
    @Environment(\.localWakeUpColors) private var colors
    let busy: Bool
    let onExport: () -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: L10n.format("settings_migration"))
            // ← 原版本 labelSmall(11sp) + bottom padding 8
            Text(L10n.format("settings_migration_sub"))
                .font(.system(size: 11))
                .foregroundColor(colors.onSurfaceVariant)
                .padding(.bottom, 8)
            VStack(spacing: 0) {
                Button(action: onExport) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.format("settings_migration_export"))
                                .font(.system(size: 16, weight: .semibold)) // ← titleMedium(16) SemiBold
                                .foregroundColor(colors.onSurface)
                            Text(L10n.format("settings_migration_export_sub"))
                                .font(.system(size: 12)) // ← bodySmall 12sp
                                .foregroundColor(colors.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        AndroidMaterialIcon(name: .chevronRight, size: 20) // ← 全 app chevron 惯例 20pt(本页节假日/管理入口同值)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    .padding(16)
                    // ← 原版本 Row.modifier .alpha(if (migrationBusy) 0.5f else 1f) 挂在**每行**
                    //   的 modifier 链上(812), 不在外层 Column(807 只有 clip+background)——
                    //   因此 busy 时卡底色与行分隔线保持全不透明, 只有行内容半透明。
                    //   早先实现把 opacity 加在整卡上, 会让底色/分隔线一起变灰 = 视觉漂移。
                    .opacity(busy ? 0.5 : 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SleepyButtonStyle())
                .accessibilityIdentifier("settings_migration_export_row")
                SubDivider()
                Button(action: onImport) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.format("settings_migration_import"))
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(colors.onSurface)
                            Text(L10n.format("settings_migration_import_sub"))
                                .font(.system(size: 12))
                                .foregroundColor(colors.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        AndroidMaterialIcon(name: .chevronRight, size: 20) // ← 全 app chevron 惯例 20pt(本页节假日/管理入口同值)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                    .padding(16)
                    // ← 同上行: 原版本 840 也是每行 .alpha, 不加在卡容器上
                    .opacity(busy ? 0.5 : 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SleepyButtonStyle())
                .accessibilityIdentifier("settings_migration_import_row")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.large)
            // busy 时不挂 allowsHitTesting(false): 原版本 也没禁命中——
            // 两行的点击回调各自早退(onMigrationExportClick 的 if (migrationBusy) return /
            // 导入行 if (!migrationBusy) importLauncher.launch), iOS 同构由
            // onMigrationExportClick 的 guard 与 MigrationSection.onImport 的 if 守卫承担。
        }
    }
}

// fileExporter 载体: 字节已在临时目录落盘(导出编排里写完), 这里只做 URL 搬运 —
// ← 原 exportLauncher 写 contentResolver 输出流。fileExporter 会把该文件拷到
// 用户选定的目标 URL(等价 CreateDocument 保存)。
private struct ExportedBackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let url: URL?

    init(url: URL?) { self.url = url }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("sleepy-backup-reimport.sleepybackup")
        try data.write(to: tmp)
        url = tmp
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard let url else { return FileWrapper(regularFileWithContents: Data()) }
        return FileWrapper(regularFileWithContents: (try? Data(contentsOf: url)) ?? Data())
    }
}

// (2026-10-21) 本页原 LabPrefs 临时层已删 —— 实验室开关的正式归属地是 AppPrefs.swift:
//   isGridAdaptiveHeight / isGridPinchZoom / isGridAutoHideEmptyEvening / getGridEveningStart
//   ("18:00") / isGridShowSeparators / isGridLongBreakSpacing (均 default false) 与
//   isShowViewSwitcher (default true), 及各自 set —— key、默认值逐条对齐 AppPrefs.kt
//   KEY_GRID_* / KEY_SHOW_VIEW_SWITCHER。同一批 prefs key 在本 target 里留两套实现,
//   「设置页写的」与「渲染读的」就可能分叉;CourseTableView 的旧 GridLabPrefs 直读层
//   已按同一理由删除(AppPrefs.swift:700-703 注)。默认值契约由
//   SleepyTests/VersionAndUpdateTests.swift 锁住。行为等价: 原 shim 与正式 getter 读写
//   同一 UserDefaults suite(AppPrefs.shared.sharedBackedStore == 其默认 sp())。

// 分隔线(卡内细线 / 组间粗线 — ← HorizontalDivider outlineVariant@hairline)
private struct SubDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
            .frame(height: 1)
    }
}

private struct MajorDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
            .frame(height: 1)
    }
}
