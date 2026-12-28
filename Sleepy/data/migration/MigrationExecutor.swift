// MigrationExecutor.swift — ← data/migration/MigrationExecutor.kt
// 全量迁移编排层: 把协议层 (ZIP) 与各模块 codec (prefs/database) 接起来。
//
// 约束 (设计文档 §导出/导入流程):
// - 导出选中 DATABASE 自动带上 PERSISTED_STATE 依赖闭包;
// - 导入先完整读包校验, 坏包在写任何本机数据前被拒绝;
// - 包内缺失的文件/模块不动本机 (设备自有设置优先于默认);
// - CREDENTIALS 枚举保留但当前两端均无内容, 暂不进包。

import Foundation
import GRDB

/// Logical backup files can map to defaults domains or shared widget JSON files.
protocol MigrationPrefsStoreProtocol {
    func open(fileName: String) -> UserDefaults
    func collect(fileName: String) throws -> MigrationPrefsCodec.PrefsFileSnapshot
    func validate(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String) throws
    func apply(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) throws
    func prepareApply(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) throws -> () throws -> Void
    func remove(key: String, fileName: String)
}

extension MigrationPrefsStoreProtocol {
    func remove(key: String, fileName: String) {
        open(fileName: fileName).removeObject(forKey: key)
    }

    func collect(fileName: String) throws -> MigrationPrefsCodec.PrefsFileSnapshot {
        MigrationPrefsCodec.collect(open(fileName: fileName))
    }

    func validate(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String) throws {}

    func apply(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) throws {
        MigrationPrefsCodec.apply(open(fileName: fileName), snapshot, merge: merge)
    }

    func prepareApply(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) throws -> () throws -> Void {
        try validate(snapshot, fileName: fileName)
        return { try self.apply(snapshot, fileName: fileName, merge: merge) }
    }

    /// Validate and capture local bindings before database writes; imported IDs are only
    /// known after the database merge. Keep local IDs outside that mapping unchanged.
    func prepareWidgetBindingMerge(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot) throws -> ([Int64: Int64]) throws -> Void {
        let fileName = "widget_bindings"
        try validate(snapshot, fileName: fileName)
        let local = try collect(fileName: fileName)
        try validate(local, fileName: fileName)
        return { tableIdMap in
            var entries = local.entries
            for (kind, value) in snapshot.entries {
                // A missing imported target must not accidentally bind to a same-ID local
                // table. Preserve an existing binding, or leave a new kind to normal fallback.
                guard let tableId = tableIdMap[value.number] else { continue }
                entries[kind] = .init(type: .LONG, number: tableId)
            }
            try self.apply(.init(entries: entries), fileName: fileName, merge: false)
        }
    }
}

/// The application's preference domains, shared by the backup screen and its production-storage tests.
struct RuntimeMigrationPrefsStore: MigrationPrefsStoreProtocol {
    func open(fileName: String) -> UserDefaults {
        if fileName == AppPrefs.FILE { return AppPrefs.shared.sharedBackedStore }
        return UserDefaults(suiteName: fileName) ?? .standard
    }

    func remove(key: String, fileName: String) {
        open(fileName: fileName).removeObject(forKey: key)
        if fileName == AppPrefs.FILE { AppPrefs.shared.syncWidgetPreferences(replacingMissing: true) }
    }

    func collect(fileName: String) throws -> MigrationPrefsCodec.PrefsFileSnapshot {
        if widgetFiles.contains(fileName) { return try collectWidget(fileName) }
        var snapshot = MigrationPrefsCodec.collect(open(fileName: fileName))
        if fileName == AppPrefs.FILE {
            // iOS stores themes with AppPrefs; the package retains Android's logical file boundary.
            snapshot.entries.removeValue(forKey: CustomThemeCore.KEY_THEMES)
        } else if fileName == CustomThemeCore.PREFS_NAME {
            snapshot.entries.removeValue(forKey: CustomThemeCore.KEY_THEMES)
            if let themes = CustomThemeStore.defaults.string(forKey: CustomThemeCore.KEY_THEMES) {
                snapshot.entries[CustomThemeCore.KEY_THEMES] = .init(type: .STRING, string: themes)
            }
        }
        return snapshot
    }

    func validate(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String) throws {
        if widgetFiles.contains(fileName) {
            for (key, value) in snapshot.entries {
                switch fileName {
                case "widget_bindings", "widget_today_nav":
                    guard value.type == .LONG || value.type == .INT else { throw invalid(fileName, key) }
                case "widget_scroll_prefs", "widget_compact_window_prefs":
                    guard value.type == .BOOL else { throw invalid(fileName, key) }
                case "widget_appearance", "widget_today_appearance":
                    // 逻辑键: opacity_<kind>/marker_<kind>/capsule_<kind> = INT,
                    // bg_<kind>/custom_colors = STRING (与安卓 prefs 键语义对应)。
                    // 安卓 widget_today_appearance 的真实键按小组件实例编号存(纯数字键/
                    // course_marker_<编号>/remaining_capsule_<编号>/bg_color_<编号>), 与
                    // iOS 按 kind 存的粒度不对应, 识别出来直接忽略, 不当非法值拒绝整包;
                    // custom_bg_colors(色板, 与设备无关)额外放行, 合并逻辑见 prepareApply。
                    if Self.isAndroidWidgetAppearanceInstanceKey(key) {
                        continue
                    } else if key == "custom_bg_colors" {
                        guard value.type == .STRING else { throw invalid(fileName, key) }
                    } else if key.hasPrefix("opacity_") || key.hasPrefix("marker_") || key.hasPrefix("capsule_") {
                        guard value.type == .INT || value.type == .LONG || value.type == .BOOL else {
                            throw invalid(fileName, key)
                        }
                    } else if key.hasPrefix("bg_") || key == "custom_colors" {
                        guard value.type == .STRING else { throw invalid(fileName, key) }
                    } else {
                        throw invalid(fileName, key)
                    }
                default:
                    // ← 用户令 2026-12-29: 安卓按小组件实例 id(纯数字 AppWidget id, 换设备
                    // 后没有意义)存 mode_<id>/side_<id>, 与 iOS 按 kind(固定的几个字符串)
                    // 存的粒度不对应; 值恰好是合法的 mode/side 字面量时校验也会通过, 不拒绝
                    // 整包, 真正的幻影条目在写入侧(prepareApply)处理。
                    if Self.isAndroidWideGridInstanceKey(key) { continue }
                    if key.hasPrefix("mode_") {
                        guard value.type == .STRING,
                              WeekGridWideMode(rawValue: value.string.lowercased()) != nil || value.string.lowercased() == "original" else {
                            throw invalid(fileName, key)
                        }
                    } else if key.hasPrefix("side_") {
                        guard value.type == .STRING, WeekGridWideLabelSide(rawValue: value.string.lowercased()) != nil else {
                            throw invalid(fileName, key)
                        }
                    }
                }
            }
        }
        if (fileName == CustomThemeCore.PREFS_NAME || fileName == AppPrefs.FILE),
           let themes = snapshot.entries[CustomThemeCore.KEY_THEMES], themes.type != .STRING {
            throw invalid(fileName, CustomThemeCore.KEY_THEMES)
        }
    }

    func apply(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) throws {
        try prepareApply(snapshot, fileName: fileName, merge: merge)()
    }

    func prepareApply(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) throws -> () throws -> Void {
        try validate(snapshot, fileName: fileName)
        if widgetFiles.contains(fileName) {
            var incoming = snapshot.entries
            var androidCustomColors: [String] = []
            if fileName == "widget_appearance" || fileName == "widget_today_appearance" {
                // 安卓按小组件实例编号存的键(纯数字/course_marker_<编号>/
                // remaining_capsule_<编号>/bg_color_<编号>)与 iOS 按 kind 存的粒度不
                // 对应, 过滤掉不让它们混进下面的 appearanceFile(from:) 前缀匹配
                // (尤其 bg_color_<编号> 本身就会命中 "bg_" 前缀, 必须先摘出去)。
                for key in incoming.keys where Self.isAndroidWidgetAppearanceInstanceKey(key) {
                    incoming.removeValue(forKey: key)
                }
                if let raw = incoming.removeValue(forKey: "custom_bg_colors")?.string {
                    androidCustomColors = WidgetAppearanceCore.parseCustomColors(raw)
                }
            }
            var entries: [String: MigrationPrefsCodec.PrefValue]
            if fileName == "widget_today_appearance" {
                // 这份文件永远不携带 iOS 的逐 kind 外观信息(过滤后通常为空), 不能因为
                // 它"在包里"就按整体导入模式清空本机已有的逐 kind 设置 —— 不论覆盖
                // 还是合并, 都以本机现状为基线, 只做合并式补充。
                entries = try collectWidget(fileName).entries
            } else {
                entries = merge ? try collectWidget(fileName).entries : [:]
            }
            entries.merge(incoming, uniquingKeysWith: { _, incoming in incoming })
            let data: Data
            switch fileName {
            case "widget_bindings", "widget_today_nav":
                data = try JSONEncoder().encode(entries.mapValues(\.number))
            case "widget_scroll_prefs", "widget_compact_window_prefs":
                data = try JSONEncoder().encode(entries.mapValues(\.bool))
            case "widget_appearance", "widget_today_appearance":
                var file = RuntimeMigrationPrefsStore.appearanceFile(from: entries)
                if !androidCustomColors.isEmpty {
                    // custom_bg_colors 与设备无关, 并入本机自选色列表(去重, 遵守数量上限),
                    // 不因为这是安卓来源就整份替换掉本机已有的色板。
                    file.customColors = WidgetAppearanceCore.parseCustomColors(
                        WidgetAppearanceCore.serializeCustomColors(file.customColors + androidCustomColors))
                }
                data = try JSONEncoder().encode(file)
            default:
                var root: [String: [String: String]] = [:]
                for (key, value) in entries {
                    // ← 用户令 2026-12-29: 跳过安卓按小组件实例 id 存的 mode_<id>/side_<id>,
                    // 不然会把数字 id 当成 kind 写出一条本机从不读取的幻影外观记录
                    // (widget_today_appearance 的 bg_color_<编号> 已经这样处理过, 见 83509ee)。
                    if Self.isAndroidWideGridInstanceKey(key) { continue }
                    if key.hasPrefix("mode_") { root[String(key.dropFirst(5)), default: [:]]["mode"] = value.string.lowercased() }
                    else if key.hasPrefix("side_") { root[String(key.dropFirst(5)), default: [:]]["labelSide"] = value.string.lowercased() }
                }
                data = try JSONEncoder().encode(root)
            }
            let url = widgetURL(fileName)
            return { try data.write(to: url, options: .atomic) }
        }
        return { self.applyDefaults(snapshot, fileName: fileName, merge: merge) }
    }

    private func applyDefaults(_ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, fileName: String, merge: Bool) {
        if fileName == AppPrefs.FILE {
            let previousTheme = CustomThemeStore.defaults.object(forKey: CustomThemeCore.KEY_THEMES)
            MigrationPrefsCodec.apply(open(fileName: fileName), snapshot, merge: merge)
            // An absent logical custom_themes file must not be erased by replacing sleepy_prefs.
            if snapshot.entries[CustomThemeCore.KEY_THEMES] == nil, let previousTheme {
                CustomThemeStore.defaults.set(previousTheme, forKey: CustomThemeCore.KEY_THEMES)
            }
            AppPrefs.shared.syncWidgetPreferences(replacingMissing: true)
        } else {
            MigrationPrefsCodec.apply(open(fileName: fileName), snapshot, merge: merge)
            if fileName == CustomThemeCore.PREFS_NAME {
                if let theme = snapshot.entries[CustomThemeCore.KEY_THEMES] {
                    CustomThemeStore.defaults.set(theme.string, forKey: CustomThemeCore.KEY_THEMES)
                } else if !merge {
                    CustomThemeStore.defaults.removeObject(forKey: CustomThemeCore.KEY_THEMES)
                }
                AppPrefs.shared.syncWidgetPreferences(replacingMissing: true)
            }
        }
    }

    private var widgetFiles: Set<String> {
        ["widget_bindings", "widget_scroll_prefs", "widget_compact_window_prefs", "widget_today_nav",
         "widget_wide_grid", "widget_appearance", "widget_today_appearance"]
    }

    private func widgetURL(_ name: String) -> URL {
        // widget_today_appearance 只是导入时认得的安卓协议文件名; 本地物理存储
        // 不分叉, 两个逻辑名字共用同一份 widget_appearance.json(老用户已有数据
        // 不受影响, 也不会多出一份本地文件)。
        let fileName = (name == "widget_today_appearance") ? "widget_appearance" : name
        return AppGroupResolver.sharedDirectory().appendingPathComponent(fileName + ".json")
    }

    private func invalid(_ file: String, _ key: String) -> MigrationPackageException {
        MigrationPackageException(message: "invalid \(file) backup value: \(key)")
    }

    private func collectWidget(_ name: String) throws -> MigrationPrefsCodec.PrefsFileSnapshot {
        let url = widgetURL(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return .init() }
        let data = try Data(contentsOf: url)
        let entries: [String: MigrationPrefsCodec.PrefValue]
        switch name {
        case "widget_bindings", "widget_today_nav":
            entries = try JSONDecoder().decode([String: Int64].self, from: data)
                .mapValues { .init(type: .LONG, number: $0) }
        case "widget_scroll_prefs", "widget_compact_window_prefs":
            entries = try JSONDecoder().decode([String: Bool].self, from: data)
                .mapValues { .init(type: .BOOL, bool: $0) }
        case "widget_appearance", "widget_today_appearance":
            // v1.1.0 #510: 逐 kind 外观 JSON → 逻辑键 (与安卓 prefs 键语义对应):
            // opacity_<kind>/marker_<kind>/capsule_<kind>/bg_<kind> + custom_colors。
            let file = try JSONDecoder().decode(WidgetAppearanceFile.self, from: data)
            var values: [String: MigrationPrefsCodec.PrefValue] = [:]
            for (kind, record) in file.kinds {
                values["opacity_" + kind] = .init(type: .INT, number: Int64(record.opacity))
                values["marker_" + kind] = .init(type: .BOOL, bool: record.courseColorMarker)
                values["capsule_" + kind] = .init(type: .BOOL, bool: record.showRemainingCourseCapsule)
                if let hex = record.backgroundColorHex {
                    values["bg_" + kind] = .init(type: .STRING, string: hex)
                }
            }
            if !file.customColors.isEmpty {
                values["custom_colors"] = .init(type: .STRING,
                    string: WidgetAppearanceCore.serializeCustomColors(file.customColors))
            }
            entries = values
        default:
            let root = try JSONDecoder().decode([String: [String: String]].self, from: data)
            var values: [String: MigrationPrefsCodec.PrefValue] = [:]
            for (kind, settings) in root {
                if let mode = settings["mode"] { values["mode_" + kind] = .init(type: .STRING, string: mode.uppercased()) }
                if let side = settings["labelSide"] { values["side_" + kind] = .init(type: .STRING, string: side.uppercased()) }
            }
            entries = values
        }
        let snapshot = MigrationPrefsCodec.PrefsFileSnapshot(entries: entries)
        try validate(snapshot, fileName: name)
        return snapshot
    }

    /// 安卓 TodayWidgetAppearanceStore 按小组件实例编号存的键: 纯数字(opacity)、
    /// course_marker_<编号>、remaining_capsule_<编号>、bg_color_<编号>。编号换设备
    /// 后没有意义, 与 iOS 按 kind 存的粒度不对应, 统一识别出来直接忽略。
    /// ← TodayWidgetAppearanceStore.read/write/remove 的四个键形状(TodayWidgetAppearance.kt)。
    private static func isAndroidWidgetAppearanceInstanceKey(_ key: String) -> Bool {
        func isDigits<S: StringProtocol>(_ s: S) -> Bool { !s.isEmpty && s.allSatisfy(\.isNumber) }
        if isDigits(key) { return true }
        for prefix in ["course_marker_", "remaining_capsule_", "bg_color_"] {
            if key.hasPrefix(prefix), isDigits(key.dropFirst(prefix.count)) { return true }
        }
        return false
    }

    /// 安卓 widget_wide_grid 按小组件实例 id 存的 mode_<id>/side_<id>
    /// (TodayWidgetWideSettingsStore.kt: AppWidget id, 纯数字, 换设备/重装后没有意义) ——
    /// 与 iOS 按 kind(WeekGridWideMode.widgetKind, 固定的几个字符串, 从不是纯数字)存的
    /// 粒度不对应, 识别出来跳过, 不当成幻影 kind 写入本地 JSON。
    private static func isAndroidWideGridInstanceKey(_ key: String) -> Bool {
        func isDigits<S: StringProtocol>(_ s: S) -> Bool { !s.isEmpty && s.allSatisfy(\.isNumber) }
        for prefix in ["mode_", "side_"] {
            if key.hasPrefix(prefix), isDigits(key.dropFirst(prefix.count)) { return true }
        }
        return false
    }

    /// 逻辑键 → widget_appearance.json (导入侧; 缺字段用默认值补齐, 与 Store 读口径一致)。
    fileprivate static func appearanceFile(from entries: [String: MigrationPrefsCodec.PrefValue]) -> WidgetAppearanceFile {
        var file = WidgetAppearanceFile()
        if let raw = entries["custom_colors"]?.string {
            file.customColors = WidgetAppearanceCore.parseCustomColors(raw)
        }
        var kinds = Set<String>()
        for key in entries.keys {
            for prefix in ["opacity_", "marker_", "capsule_", "bg_"] where key.hasPrefix(prefix) {
                kinds.insert(String(key.dropFirst(prefix.count)))
            }
        }
        for kind in kinds {
            file.kinds[kind] = WidgetAppearanceFile.Record(
                opacity: entries["opacity_" + kind].map { Int($0.number) } ?? 100,
                courseColorMarker: entries["marker_" + kind].map { $0.bool || $0.number != 0 } ?? false,
                showRemainingCourseCapsule: entries["capsule_" + kind].map { $0.bool || $0.number != 0 } ?? true,
                backgroundColorHex: entries["bg_" + kind]?.string
            )
        }
        return file
    }
}

/// 全量迁移编排 — 与 原版本 MigrationExecutor.kt 1:1。
enum MigrationExecutor {

    enum ImportMode: String {
        case OVERWRITE
        case MERGE
    }

    struct ExportResult {
        let bytes: Data
        let modules: [MigrationModule]
        let manifest: MigrationBackup.Manifest
    }

    struct ImportCounts {
        var periodTables: Int = 0
        var timeTables: Int = 0
        var courses: Int = 0
        var importDrafts: Int = 0
        var prefFiles: Int = 0
        var prefKeys: Int = 0
    }

    struct ImportReport {
        let mode: ImportMode
        let appliedModules: [MigrationModule]
        let unknownModules: [String]
        let counts: ImportCounts
    }

    // MARK: - 导出

    /// 导出选中的模块为 .sleepybackup 字节。
    /// CREDENTIALS 当前无内容, 不进包(与原实现一致)。
    /// iOS 同步 throws(GRDB DAO throws 而非 suspend)。
    static func export(
        selected: Set<MigrationModule>,
        prefsStore: MigrationPrefsStoreProtocol,
        courseDao: CourseDao,
        timeTableDao: TimeTableDao,
        periodTableDao: PeriodTableDao,
        importDraftDao: ImportDraftDao,
        dbQueue: DatabaseQueue,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws -> ExportResult {
        let resolved = MigrationModuleDeps.resolve(selected)
            .filter { $0 != .CREDENTIALS }
            .sorted()

        var payloads: [MigrationModule: String] = [:]
        for module in resolved {
            switch module {
            case .DATABASE:
                let snapshot = try MigrationDatabaseCodec.collect(
                    courseDao: courseDao, timeTableDao: timeTableDao,
                    periodTableDao: periodTableDao, importDraftDao: importDraftDao
                )
                payloads[module] = try MigrationDatabaseCodec.encode(snapshot)
            case .PREFERENCES, .WIDGETS, .PERSISTED_STATE:
                payloads[module] = try MigrationPrefsCodec.encode(collectPrefs(prefsStore, module: module))
            case .CREDENTIALS:
                continue
            }
        }
        let manifest = MigrationBackup.Manifest(
            createdAt: createdAt,
            // MigrationModule 的 Comparable 按 原 ordinal 排序 (DATABASE,PREFERENCES,
            // WIDGETS,PERSISTED_STATE);Dictionary.keys 无序,必须显式 .sorted() 才与
            // 原版本 LinkedHashMap 插入序 (=ordinal 序) 一致, manifest.modules 确定性输出。
            modules: payloads.keys.sorted().map { $0.entryName }
        )
        let bytes = try MigrationPackageCodec.write(modules: payloads, createdAt: createdAt)
        return ExportResult(
            bytes: bytes,
            modules: Array(payloads.keys).sorted(),
            manifest: manifest
        )
        // dbQueue 参数保留以对齐 原版本 出口签名;iOS 端 collect() 全 read,
        // 不需 dbQueue.write — 参数忽略即可。
    }

    private static func collectPrefs(_ store: MigrationPrefsStoreProtocol, module: MigrationModule) throws -> MigrationPrefsCodec.PrefsSnapshot {
        var files: [String: MigrationPrefsCodec.PrefsFileSnapshot] = [:]
        for fileName in MigrationPrefsFileMap.files(of: module) {
            // Empty logical files stay absent so older backups preserve receiver-owned settings.
            // The store resolves the actual domain/file; the executor never guesses a defaults suite.
            let snapshot = try store.collect(fileName: fileName)
            if !snapshot.entries.isEmpty {
                files[fileName] = snapshot
            }
        }
        return MigrationPrefsCodec.PrefsSnapshot(files: files)
    }

    // MARK: - 导入

    /// 导入 .sleepybackup 字节。
    /// 先完整校验并解码, 任何坏包在触碰本机数据之前失败。
    static func `import`(
        bytes: Data,
        mode: ImportMode,
        prefsStore: MigrationPrefsStoreProtocol,
        courseDao: CourseDao,
        timeTableDao: TimeTableDao,
        periodTableDao: PeriodTableDao,
        importDraftDao: ImportDraftDao,
        dbQueue: DatabaseQueue
    ) throws -> ImportReport {
        let prepared = try MigrationPreparedArchive.decode(bytes)
        return try apply(prepared, mode: mode, prefsStore: prefsStore, courseDao: courseDao,
                         timeTableDao: timeTableDao, periodTableDao: periodTableDao,
                         importDraftDao: importDraftDao, dbQueue: dbQueue)
    }

    /// The selected timetable is a row ID, so it is only valid together with the database it
    /// came from. Unless this import replaces the database with the package's own rows, keep
    /// the receiver's selection instead of pointing at an unrelated local table.
    private static func keepingValidSelection(
        _ snapshot: MigrationPrefsCodec.PrefsFileSnapshot, mode: ImportMode, replacesDatabase: Bool,
        prefsStore: MigrationPrefsStoreProtocol
    ) throws -> MigrationPrefsCodec.PrefsFileSnapshot {
        if replacesDatabase { return snapshot }
        let key = AppPrefs.KEY_CURRENT_TABLE_ID
        var result = snapshot
        result.entries.removeValue(forKey: key)
        if mode == .OVERWRITE, let local = try prefsStore.collect(fileName: AppPrefs.FILE).entries[key] {
            result.entries[key] = local
        }
        return result
    }

    static func apply(
        _ prepared: MigrationPreparedArchive,
        mode: ImportMode,
        prefsStore: MigrationPrefsStoreProtocol,
        courseDao: CourseDao,
        timeTableDao: TimeTableDao,
        periodTableDao: PeriodTableDao,
        importDraftDao: ImportDraftDao,
        dbQueue: DatabaseQueue
    ) throws -> ImportReport {
        // Prepare and validate every preference write before touching any live state.
        var preferenceWrites: [MigrationModule: [([Int64: Int64]) throws -> Void]] = [:]
        let remapWidgetBindings = mode == .MERGE && prepared.database != nil
        let replacesDatabase = mode == .OVERWRITE && prepared.database != nil
        for (module, snapshot) in prepared.preferences {
            // Main-domain themes came from older iOS packages. The dedicated logical file
            // takes precedence if a package contains both locations.
            let names = snapshot.files.keys.sorted { left, right in
                if left == AppPrefs.FILE { return right != AppPrefs.FILE }
                if right == AppPrefs.FILE { return false }
                if left == CustomThemeCore.PREFS_NAME { return false }
                if right == CustomThemeCore.PREFS_NAME { return true }
                return left < right
            }
            preferenceWrites[module] = try names.map { name in
                if remapWidgetBindings, module == .WIDGETS, name == "widget_bindings" {
                    return try prefsStore.prepareWidgetBindingMerge(snapshot.files[name]!)
                }
                var file = snapshot.files[name]!
                if name == AppPrefs.FILE {
                    file = try keepingValidSelection(file, mode: mode, replacesDatabase: replacesDatabase,
                                                     prefsStore: prefsStore)
                }
                let write = try prefsStore.prepareApply(file, fileName: name, merge: mode == .MERGE)
                return { _ in try write() }
            }
        }
        var counts = ImportCounts()
        var applied: [MigrationModule] = []
        var tableIdMap: [Int64: Int64] = [:]

        for module in prepared.modules {
            switch module {
            case .DATABASE:
                guard let snapshot = prepared.database else { continue }
                switch mode {
                case .OVERWRITE:
                    try MigrationDatabaseCodec.applyOverwrite(
                        snapshot, courseDao: courseDao, timeTableDao: timeTableDao,
                        periodTableDao: periodTableDao, importDraftDao: importDraftDao,
                        dbQueue: dbQueue
                    )
                    // Without the package's own settings, the old selection names a replaced row.
                    if !prepared.preferences.values.contains(where: { $0.files[AppPrefs.FILE] != nil }) {
                        prefsStore.remove(key: AppPrefs.KEY_CURRENT_TABLE_ID, fileName: AppPrefs.FILE)
                    }
                case .MERGE:
                    tableIdMap = try MigrationDatabaseCodec.applyMerge(
                        snapshot, courseDao: courseDao, timeTableDao: timeTableDao,
                        periodTableDao: periodTableDao, importDraftDao: importDraftDao,
                        dbQueue: dbQueue
                    )
                }
                counts = ImportCounts(
                    periodTables: snapshot.periodTables.count,
                    timeTables: snapshot.timeTables.count,
                    courses: snapshot.courses.count,
                    importDrafts: snapshot.importDrafts.count,
                    prefFiles: counts.prefFiles,
                    prefKeys: counts.prefKeys
                )
                applied.append(module)

            case .PREFERENCES, .WIDGETS, .PERSISTED_STATE:
                guard let snapshot = prepared.preferences[module] else { continue }
                // Missing files stay untouched. Each prepared write already validated both
                // the incoming snapshot and any local file needed for a merge.
                for write in preferenceWrites[module] ?? [] { try write(tableIdMap) }
                let newPrefFiles = counts.prefFiles + snapshot.files.count
                let newPrefKeys = counts.prefKeys + snapshot.files.values.reduce(0) { $0 + $1.entries.count }
                counts = ImportCounts(
                    periodTables: counts.periodTables,
                    timeTables: counts.timeTables,
                    courses: counts.courses,
                    importDrafts: counts.importDrafts,
                    prefFiles: newPrefFiles,
                    prefKeys: newPrefKeys
                )
                applied.append(module)

            case .CREDENTIALS:
                continue   // 未知历史内容, 忽略
            }
        }
        return ImportReport(
            mode: mode,
            appliedModules: applied.sorted(),
            unknownModules: prepared.unknownModules,
            counts: counts
        )
    }
}
