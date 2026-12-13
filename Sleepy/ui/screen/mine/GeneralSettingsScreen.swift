// General settings and backup share their existing preference and migration actions.
// ← v1.1.0 #519: 显示设置内容体已迁至 ScheduleDisplayScreen(CommonDisplaySettings/
//   WeekDisplaySettings/GridDisplaySettings), 本页只余 通用(.general) 与 备份(.backup)。
import SwiftUI
import UIKit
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
    @State private var topScrolled = false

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
            SettingsTopBar(title: pageTitle, scrolled: topScrolled, onBack: onDismiss)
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
                .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            }
            .coordinateSpace(name: SettingsTopBarScrollProbe.space)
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
    /// ← v1.1.0 onValueChange digits-only 语义: 剔除非 ASCII 数字并截断 6 位。
    ///   按 Unicode 标量级 ASCII 0-9 过滤(与 accepts 的 utf8 48...57 判据一致),
    ///   不用 isNumber/decimalDigits(含 Unicode Nd/No, 会破坏 Int 解析), 也不用
    ///   Character 级 ("0"..."9").contains —— keycap "1️⃣"/组合符簇会整簇通过,
    ///   emoji 滞留且 value 返 nil。prefix(6) 作用于过滤后的纯数字串。
    static func filterDigits(_ text: String) -> String {
        String(String(text.unicodeScalars.filter { (48...57).contains($0.value) }).prefix(6))
    }

    static func accepts(_ text: String) -> Bool {
        text.count <= 6 && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func value(_ text: String) -> Int? {
        guard accepts(text), let value = Int(text), value > 0 else { return nil }
        return value
    }
}

/// UITextField 子类: 给 SwiftUI 一个内在高度, 否则 representable 会被压成 0 高。
private final class UndoDepthField: UITextField {
    override var intrinsicContentSize: CGSize {
        let h = (font?.lineHeight ?? UIFont.preferredFont(forTextStyle: .body).lineHeight)
        return CGSize(width: UIView.noIntrinsicMetric, height: ceil(h) + 4)
    }
}

// Undo-depth draft field backed by UITextField so equal-value drafts resync too.
/// 等值草稿重同步是本组件存在的理由: SwiftUI TextField 的 Binding set 在过滤值与
/// 旧 @State 相等时不重建视图, UITextField 里 typeText 追加的字母会滞留显示
/// (CI run 48992590842: "12"+typeText("abc") 实得 "12abc")。这里把过滤后的文本
/// 直接写回 UITextField(绕过 SwiftUI diff), updateUIView 再兜外部状态变更。
private struct UndoDepthTextField: UIViewRepresentable {
    @Binding var text: String
    /// 外部焦点位(模式切换置 false 时等价旧 @FocusState 收键盘)。
    var focused: Bool
    var onTextChange: (String) -> Void
    var onCommit: () -> Void
    var onFocusChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UndoDepthField(frame: .zero)
        field.delegate = context.coordinator
        context.coordinator.textField = field
        field.keyboardType = .numberPad
        field.returnKeyType = .done
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.textAlignment = .right
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.text = text
        field.borderStyle = .none
        field.backgroundColor = .clear
        // numberPad 无回车键, Done 只能由 inputAccessoryView 提供(锚点同旧 toolbar)。
        // 显式给足宽度, 否则 flexibleSpace 会把 Done 挤出可命中区。
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0,
                                          width: UIScreen.main.bounds.width, height: 44))
        let spacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(title: L10n.format("done"), style: .done,
                                   target: context.coordinator,
                                   action: #selector(Coordinator.doneTapped))
        done.accessibilityIdentifier = "general_undo_depth_done"
        bar.items = [spacer, done]
        field.inputAccessoryView = bar
        field.addTarget(context.coordinator,
                        action: #selector(Coordinator.editingChanged),
                        for: .editingChanged)
        // XCUITest 锚点: 与旧 SwiftUI TextField 相同的调用形, 真 UITextField 即 textFields 元素。
        field.accessibilityIdentifier = "general_undo_depth_field"
        field.accessibilityLabel = L10n.format("settings_undo_depth_label")
        field.accessibilityValue = text
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        // 外部状态变更(模式切换恢复最后有效值)不等即回写; 焦点不在时保持权威。
        if field.text != text { field.text = text }
        if field.accessibilityValue != text { field.accessibilityValue = text }
        field.accessibilityLabel = L10n.format("settings_undo_depth_label")
        // 外部收焦点(模式切换): resign 挪出视图更新事务 —— 同步 resign 会把
        // didEndEditing → @State 写入拉进更新期("Modifying state during view
        // update" 未定义行为), 且切 Off/Unlimited 的拆除路径会用旧草稿覆盖
        // onSelect 刚写的 0/-1。async 后与旧实现 DispatchQueue.main.async 同拍。
        if !focused, field.isFirstResponder {
            DispatchQueue.main.async {
                if field.isFirstResponder { field.resignFirstResponder() }
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: UndoDepthTextField
        weak var textField: UITextField?
        /// 过滤回写期间屏蔽 editingChanged 递归(set text 不触发, 但保险)。
        private var applyingFilter = false

        init(_ parent: UndoDepthTextField) { self.parent = parent }

        @objc func editingChanged() {
            guard !applyingFilter, let field = textField else { return }
            let raw = field.text ?? ""
            let digits = UndoDepthInput.filterDigits(raw)
            if digits != raw {
                // 不过 SwiftUI 更新循环, 直接重同步 UITextField —— 等值草稿也生效。
                applyingFilter = true
                field.text = digits
                applyingFilter = false
            }
            field.accessibilityValue = digits
            parent.onTextChange(digits)
        }

        @objc func doneTapped() {
            // 提交统一走 didEndEditing, 避免 resign+显式 commit 双跑。
            textField?.resignFirstResponder()
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.onFocusChange(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            // 焦点位即时同步(纯布尔, 不触发提交); commit 恢复 main.async 派发,
            // 保持 didEndEditing 单一提交路径, 不在 resign 调用栈内写 @State。
            let parent = self.parent
            parent.onFocusChange(false)
            DispatchQueue.main.async { parent.onCommit() }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            // 同样统一走 didEndEditing 提交。
            textField.resignFirstResponder()
            return false
        }
    }
}

private struct UndoDepthSettingsRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @State private var mode = UndoDepthMode(depth: AppPrefs.shared.getUndoDepth())
    @State private var input: String
    @State private var committedDepth: Int
    @State private var inputInvalid = false
    /// 撤销深度输入框现由 UITextField representable 承接, 焦点用普通状态位表达
    /// (SwiftUI @FocusState 管不到 representable 内部的首响应者)。
    @State private var undoFieldFocused = false

    init() {
        let depth = AppPrefs.shared.getUndoDepth()
        _mode = State(initialValue: UndoDepthMode(depth: depth))
        let positive = depth > 0 ? depth : AppPrefs.DEFAULT_UNDO_DEPTH
        _committedDepth = State(initialValue: positive)
        _input = State(initialValue: String(positive))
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
                Text(L10n.format("settings_undo_depth"))
                    .font(SettingsLayout.headingStyle)
                    .foregroundColor(colors.onSurface)
                Text(L10n.format("settings_undo_experiment"))
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(L10n.format("settings_undo_mode"))
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.onSurface)
            SegmentedSwitcher(
                options: [
                    (UndoDepthMode.off, L10n.format("settings_undo_off")),
                    (.limited, L10n.format("settings_undo_limited")),
                    (.unlimited, L10n.format("settings_undo_unlimited"))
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
                accessibilityTitle: L10n.format("settings_undo_mode")
            )

            if mode == .limited {
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(L10n.format("settings_undo_depth_label"))
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(inputInvalid ? colors.error : colors.onSurfaceVariant)
                    // 过滤/等值重同步在 UndoDepthTextField.Coordinator.editingChanged
                    // 内直写 UITextField(根因见组件头注释); 这里只承接状态与红显。
                    UndoDepthTextField(
                        text: Binding(get: { input }, set: { input = $0 }),
                        focused: undoFieldFocused,
                        onTextChange: { digits in
                            input = digits
                            inputInvalid = UndoDepthInput.value(digits) == nil
                        },
                        // mode 守卫: 聚焦中切 Off/Unlimited 时 representable 拆除,
                        // UITextField 离窗自动 resign 仍会派发 async commit; @State
                        // 活读此刻 mode 已是 off/unlimited, 跳过提交, 防有效草稿
                        // 把 onSelect 刚写的 0/-1 覆盖回正深度。
                        onCommit: { if mode == .limited { commitOrRestoreDraft() } },
                        onFocusChange: { focused in undoFieldFocused = focused }
                    )
                    .onDisappear {
                        if mode == .limited { commitOrRestoreDraft() }
                    }
                    .accessibilityLabel(L10n.format("settings_undo_depth_label"))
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
                    Text(L10n.format("settings_undo_count_hint"))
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

// ← v1.1.0 BackupScreen.kt: 备份两行(settings_backup_create/settings_backup_restore,
//   副题沿用 settings_migration_export_sub/import_sub)。页题由 SettingsTopBar(settings_backup)
//   承担, 原 settings_migration 节标题撤销; 说明行 descriptionStyle 置顶。
//   busy 时两行内容半透明(alpha 0.5), 重复点击由回调自身的 busy 守卫挡掉(行为不变)。
private struct MigrationSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let busy: Bool
    let onExport: () -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.cardGap) {
            Text(L10n.format("settings_migration_sub"))
                .font(SettingsLayout.descriptionStyle)
                .foregroundColor(colors.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
            if uiStyle == .liquidGlass {
                // ← glasmio: SettingsGroupedList 两 SettingsListRow(首行无线),
                //   enabled=!busy 语义以行内容 alpha+回调守卫等价
                SettingsGroupedList {
                    SettingsListRow(title: L10n.format("settings_backup_create"),
                                    detail: L10n.format("settings_migration_export_sub"),
                                    showTopSeparator: false, onClick: onExport)
                        .opacity(busy ? 0.5 : 1)
                        .accessibilityIdentifier("settings_migration_export_row")
                    SettingsListRow(title: L10n.format("settings_backup_restore"),
                                    detail: L10n.format("settings_migration_import_sub"),
                                    onClick: onImport)
                        .opacity(busy ? 0.5 : 1)
                        .accessibilityIdentifier("settings_migration_import_row")
                }
            } else {
                VStack(spacing: 0) {
                    backupRow(title: L10n.format("settings_backup_create"),
                              subtitle: L10n.format("settings_migration_export_sub"),
                              identifier: "settings_migration_export_row", action: onExport)
                    SubDivider()
                    backupRow(title: L10n.format("settings_backup_restore"),
                              subtitle: L10n.format("settings_migration_import_sub"),
                              identifier: "settings_migration_import_row", action: onImport)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceContainer)
                .cornerRadius(SleepyShapes.large)
            }
            // busy 时不禁命中: 安卓也没禁——两行点击回调各自早退
            // (onMigrationExportClick 的 guard 与 onImport 的 if 守卫承担)。
        }
    }

    // ← classic 行: headingStyle 标题 + bodySmall 副题 + chevron 20, padding 16,
    //   行内容 alpha(busy 0.5), 卡底色/分隔线保持全不透明(每行挂 opacity 不挂整卡)。
    private func backupRow(title: String, subtitle: String,
                           identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(title)
                        .font(SettingsLayout.headingStyle)
                        .foregroundColor(colors.onSurface)
                    Text(subtitle)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AndroidMaterialIcon(name: .chevronRight, size: 20)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            .padding(16)
            .opacity(busy ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier(identifier)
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

// (#531 对齐清理: MajorDivider 全仓零引用死代码已删; vertPunct 死状态已随
//  LabSection 迁移清除 — 开关正式归属 WidgetSettingsScreen, 偏好键保留。)
