// AppPrefs.swift — ← AppPrefs.kt
// 原版本: SharedPreferences + callbackFlow → iOS: UserDefaults + Combine CurrentValueSubject
// 进程内 @Published 同步给 UI,磁盘做持久化(与 Kotlin object 单例语义一致)。

import Foundation
import Combine
import WidgetKit

/// App 级别轻量设置 — 避免引入额外依赖。
final class AppPrefs {
    static let shared: AppPrefs = {
        let sharedDefaults = AppGroupResolver.resolve().flatMap { UserDefaults(suiteName: $0) }
        let role: ProcessRole = Bundle.main.bundleURL.pathExtension == "appex" ? .widgetExtension : .application
        return AppPrefs(widgetSharedDefaults: sharedDefaults, role: role)
    }()

    enum ProcessRole { case application, widgetExtension }

    static let FILE = "sleepy_prefs"
    static let KEY_UI_STYLE = "ui_style"
    static let KEY_DOCK_THEME = "dock_theme"
    static let KEY_RECENT_JW_SCHOOL_KEYS = "recent_jw_school_keys"
    static let KEY_DARK = "dark_mode"
    static let KEY_REMINDER = "reminder_master"      // master toggle (default false)
    static let KEY_DAILY_ENABLED = "daily_reminder"   // daily sub-toggle (default true)
    static let KEY_DAILY_TIME = "daily_reminder_time" // "HH:mm" default "07:00"
    static let KEY_BEFORE_CLASS_ENABLED = "before_class_enabled"       // bool default false
    static let KEY_BEFORE_CLASS_MINUTES = "before_class_minutes"       // int default 10
    static let KEY_BEFORE_CLASS_BANNER = "before_class_banner"         // bool default true
    static let KEY_BEFORE_CLASS_FLUID = "before_class_fluid"            // bool default false
    static let KEY_BEFORE_CLASS_LIVE_ACTIVITY = "before_class_live_activity"
    static let KEY_BEFORE_CLASS_MODE = "before_class_mode"
    static let BEFORE_CLASS_MODE_BANNER = "banner"
    static let BEFORE_CLASS_MODE_FLUID = "fluid"
    static let KEY_BEFORE_CLASS_FLUID_FIELDS = "before_class_fluid_fields" // legacy multi-select
    // ← v1.0.60 新增: 次日预告 + 当日提醒 + 上课自动勿扰
    static let KEY_TOMORROW_REMINDER_ENABLED = "tomorrow_reminder"             // bool default false
    static let KEY_TOMORROW_REMINDER_TIME = "tomorrow_reminder_time"           // "HH:mm" default "22:00"
    static let DEFAULT_TOMORROW_REMINDER_ENABLED = false
    static let DEFAULT_TOMORROW_REMINDER_TIME = "22:00"
    static let KEY_TODAY_REMINDER_ENABLED = "today_reminder"                   // bool default true ← KEY_TODAY_REMINDER_ENABLED
    static let DEFAULT_TODAY_REMINDER_ENABLED = true
    static let KEY_CLASS_DND_ENABLED = "class_dnd_enabled"                     // bool default false — 上课自动勿扰
    static let KEY_BEFORE_CLASS_FLUID_PRIMARY = "before_class_fluid_primary" // name/time/room
    static let KEY_THEME = "theme_key"
    static let KEY_LANG = "language"
    static let KEY_DISPLAY_MODE = "display_mode" // "node" or "time"
    static let KEY_START_VIEW = "start_view" // "full" / "cards" / "today" — ← 原 AppPrefs.KEY; 启动默认页（仅课表设置里设置；手动切换课表顶部视图不写入）
    static let KEY_GRID_SUB_INFO = "grid_sub_info" // "room" / "teacher" / "none" — 网格卡片副信息(周视图网格卡课程名下方那行;左栏已有节次,故此处不再显示节次/时间)
    static let KEY_CONFLICT_STYLE = "conflict_style" // "stack"/"fold"/"rail" — 冲突课程显示样式,默认 "rail"(← KEY_CONFLICT_STYLE v7.10.16s)
    static let KEY_CONFLICT_TOP_INSET = "conflict_top_inset" // Double dp — 旧共用收窄量 key: 仅作拆分迁移源,停写(用户 2026-09-04 拆分)
    static let KEY_CONFLICT_STACK_INSET = "conflict_stack_inset" // Double dp — 叠层偏移量(STACK 专有, 用户 2026-09-04 拆分: 两样式独立配置不共享)
    static let KEY_CONFLICT_RAIL_INSET = "conflict_rail_inset"   // Double dp — 右缘让宽(RAIL 专有, 同上)
    static let KEY_CONFLICT_FOLD_SIZE = "conflict_fold_size" // Double dp — 折角幅度(fold 样式): 折痕直角边长, 视觉符号与命中区共用; 默认 16dp
    static let KEY_CONFLICT_DEFAULT_TOP = "conflict_default_top" // JSON {"day:startNode:step": layerRepId} — 冲突簇默认置顶图层
    static let KEY_SHOW_DATE = "show_date"       // boolean
    static let KEY_VISIBLE_DAYS = "visible_days" // "1,2,3,4,5,6,7"
    static let KEY_VERT_PUNCT_REPLACE = "vert_punct_replace" // bool default false (方案B开关)
    static let KEY_PERIOD_HEADER_LAYOUT = "period_header_layout" // "legacy" / "three_line", default legacy
    static let KEY_PERIOD_HEADER_STYLE = "period_header_style" // arabic / chinese / financial / circled / roman, default arabic
    static let KEY_PERIOD_HEADER_HANGING = "period_header_hanging" // Float time-width units, -1..1, default 0
    static let KEY_PERIOD_HEADER_SHOW_X = "period_header_show_x" // boolean default false
    static let KEY_PERIOD_HEADER_HIDE_TIME = "period_header_hide_time" // boolean default false (legacy header only)
    static let KEY_PERIOD_HEADER_FONT_SCALE = "period_header_font_scale" // Float 0.7..1.5, default 1 — 左侧节次栏字号系数
    static let KEY_PERIOD_HEADER_WIDTH_SCALE = "period_header_width_scale" // Float 0.7..1.5, default 1 — 左侧节次栏宽度系数
    // 网格卡片文字(课程名 / 教室或教师)。位置为 0..1 的比例: 0 = 靠上或靠左, 0.5 = 居中, 1 = 靠下或靠右。
    static let KEY_GRID_NAME_TEXT_SCALE = "grid_name_text_scale" // Float 0.7..1.6, default 1
    static let KEY_GRID_NAME_MAX_LINES = "grid_name_max_lines" // Int 1..10, default 6
    static let KEY_GRID_NAME_POS_X = "grid_name_pos_x" // Float 0..1, default 0.5
    static let KEY_GRID_NAME_POS_Y = "grid_name_pos_y" // Float 0..1, default 0.5
    static let KEY_GRID_SUB_TEXT_SCALE = "grid_sub_text_scale" // Float 0.7..1.6, default 1
    static let KEY_GRID_SUB_MAX_LINES = "grid_sub_max_lines" // Int 1..6, default 2
    static let KEY_GRID_SUB_POS_X = "grid_sub_pos_x" // Float 0..1, default 0.5
    static let KEY_GRID_SUB_POS_Y = "grid_sub_pos_y" // Float 0..1, default 1
    static let KEY_WIDGET_COLORLESS = "widget_colorless" // bool default false
    static let KEY_COURSE_COLORLESS = "course_colorless" // bool default false (App 课程胶囊专用)

    // ===== v1.0.62 B1: 课程配色全局模式 =====
    // ← 原版本 AppPrefs.kt KEY_COURSE_COLOR_MODE / KEY_COURSE_COLOR_SEED_HUE
    static let KEY_COURSE_COLOR_MODE = "course_color_mode"           // int: 0 classic / 1 followTheme / 2 customSeed
    static let KEY_COURSE_COLOR_SEED_HUE = "course_color_seed_hue"   // float 0..360; -1 = 未初始化(CUSTOM 回退主题色)
    static let COURSE_COLOR_MODE_CLASSIC = 0
    static let COURSE_COLOR_MODE_FOLLOW_THEME = 1
    static let COURSE_COLOR_MODE_CUSTOM = 2
    static let COURSE_COLOR_SEED_UNSET: Float = -1
    static let KEY_WIDGET_SEPARATOR = "widget_separator" // bool default true (WeekView 纯文字课程间分隔线)
    static let KEY_HOLIDAY_GREY_HOLIDAY = "holiday_grey_holiday" // bool default true
    static let KEY_HOLIDAY_GREY_WEEKEND = "holiday_grey_weekend" // bool default true
    static let KEY_HOLIDAY_STYLE = "holiday_style"          // "grey" / "strikethrough" default "grey"
    static let KEY_HOLIDAY_IGNORE_WORKDAY = "holiday_ignore_workday" // bool default true
    static let KEY_HOLIDAY_OVERRIDES = "holiday_overrides"  // JSON, HolidayRangeOps 编解码
    static let KEY_THEME_MODE = "theme_mode"  // light/dark/system
    static let THEME_MODE_LIGHT = "light"
    static let THEME_MODE_DARK = "dark"
    static let THEME_MODE_SYSTEM = "system"
    // ★ v1.0.45 画面分组: 底栏样式(未写入按悬浮处理, 见 NavStyleResolver.isFloatingRequested)
    // (KEY_HIGH_REFRESH 已随 no-op 桩删除 — iOS 无公开刷率 API,2026-09-10 原生化审计)
    static let KEY_NAV_DOCK = "nav_dock"              // bool (false=贴底, true=悬浮药丸), 未写入按悬浮
    // ★ issue#8 主页显示 pill 组: 网格/周视图缩放 + 圆角比例 + 周视图两栏 (AppPrefs.kt 65-72)
    static let KEY_GRID_SCALE = "grid_scale"          // Float 0.7~1.3 default 1.0 — 网格整体缩放(字号/行高/间距/圆角联动)
    static let KEY_WEEK_SCALE = "week_scale"          // Float 0.7~1.3 default 1.0 — 周视图整体缩放
    static let KEY_GRID_CORNER_RATIO = "grid_corner_ratio" // Float 0.0~2.0 default 1.0 — 圆角比例(乘基准圆角)
    static let KEY_WEEK_TWO_COLUMN = "week_two_column" // bool default false — 周视图两栏
    static let KEY_WEEK_TWO_COLUMN_MODE = "week_two_column_mode" // "days"/"balance" default "days"
    static let KEY_WEEK_HIDE_EMPTY_DAYS = "week_hide_empty_days" // bool default false — 隐藏无课日
    static let KEY_WEEK_USE_ALIAS = "week_use_alias"  // bool default false — 周视图显示别名 (issue#26)
    static let KEY_GRID_USE_ALIAS = "grid_use_alias"  // bool default false — 网格视图显示别名 (issue#26)
    static let KEY_WIDGET_USE_ALIAS = "widget_use_alias"  // bool default false — widget 场景显示别名 (issue#26, 全局一档)
    // ★ 实验室开关组(← AppPrefs.kt KEY_GRID_* v1.0.56): CourseTableView.GridLabPrefs 直读
    //   的正式归属地; UserDefaults.standard 与 AppPrefs.shared 默认 suite 同源, 行为等价。
    static let KEY_GRID_AUTO_HIDE_EMPTY_EVENING = "grid_auto_hide_empty_evening" // bool default false — 自动收起无课晚间节次
    static let KEY_GRID_ADAPTIVE_HEIGHT = "grid_adaptive_height" // bool default false — 自适应行高(默认固定 52dp 基座)
    static let KEY_GRID_EVENING_START = "grid_evening_start"     // "HH:mm" default 18:00 — 晚间起始时间(用户自定义)
    static let KEY_GRID_ROW_SCALE = "grid_row_scale"             // Float default 1.0 — 双指行高缩放确认值(相对基座; 原实现读侧不钳制)
    static let KEY_GRID_PINCH_ZOOM = "grid_pinch_zoom"           // bool default true — 双指捏放行高(1.0.64 转正: 默认开, 关=手势不挂; 存量缩放值不清)
    static let DEFAULT_GRID_PINCH_ZOOM = true
    static let KEY_GRID_SHOW_SEPARATORS = "grid_show_separators" // bool default false — 网格额外分隔线
    static let DEFAULT_GRID_SHOW_SEPARATORS = false
    static let KEY_GRID_LONG_BREAK_SPACING = "grid_long_break_spacing" // bool default false — 长课间额外留白
    static let DEFAULT_GRID_LONG_BREAK_SPACING = false
    static let KEY_UNDO_DEPTH = "undo_depth" // 0 禁用, 负数无限, 正数保留最近 N 步
    static let DEFAULT_UNDO_DEPTH = 5
    static let KEY_WATCH_ACK_SENT_AT = "watch_ack_sent_at" // Int64 epoch ms default 0 — 手表回执「已同步」时刻 (Coordinator 落, capture 读回镜像下发)
    static let KEY_CURRENT_TABLE_ID = "current_selected_table_id" // Int64, default -1 (未指定) ← AppPrefs.kt KEY_CURRENT_TABLE_ID
    static let KEY_SHOW_VIEW_SWITCHER = "show_view_switcher"     // bool default true — 首页周/网格视图切换栏显隐(GeneralSettingsScreen.LabPrefs 正式归属地)
    // ★ widget v1.0.60 对齐键 (← AppPrefs.kt)
    static let KEY_NEAREST_BUSY_DAY = "nearest_busy_day" // bool default false — 今天没课时自动显示最近一个有课的日子（总开关）
    static let KEY_NEAREST_BUSY_DAY_TRIGGER = "nearest_busy_day_trigger" // "after_classes" | "empty_day"
    static let NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES = "after_classes"
    static let NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY = "empty_day"
    static let KEY_NEAREST_BUSY_DAY_SCHEDULE = "nearest_busy_day_schedule" // bool default true
    static let KEY_NEAREST_BUSY_DAY_TODAY = "nearest_busy_day_today" // bool default true
    static let KEY_NEAREST_BUSY_DAY_WIDGET_TODAY = "nearest_busy_day_widget_today" // bool default true
    static let KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY = "nearest_busy_day_widget_twoday" // bool default true
    static let KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID = "nearest_busy_day_widget_weekgrid" // bool default true
    static let KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST = "nearest_busy_day_widget_weeklist" // bool default true
    static let KEY_WATCH_TIME_STRIP_TOMORROW = "watch_time_strip_tomorrow" // bool default false — 仅 Watch 课程时间带的次日预览
    static let KEY_COMPACT_WINDOW_TODAY_FIRST = "compact_window_today_first" // bool default true — 最小档三天窗口锚点(2026-09-15 用户令)
    static let KEY_WIDGET_SCROLL_ENABLED = "widget_scroll_enabled" // bool default false — 强制滚动(实验), 默认 FIXED 固定窗口
    static let GRID_SCALE_RANGE: ClosedRange<Double> = 0.7...1.3
    static let CORNER_RATIO_RANGE: ClosedRange<Double> = 0.0...2.0

    /// 主题色 key 的进程内 Flow — ← themeKeyFlow(callbackFlow+distinctUntilChanged)
    /// 订阅即收当前值,变更推送新值,去重。
    private let themeKeySubject = CurrentValueSubject<String, Never>(ThemePresets.KEY_DEFAULT)
    lazy private(set) var themeKeyPublisher: AnyPublisher<String, Never> = themeKeySubject.removeDuplicates().eraseToAnyPublisher()

    private let uiStyleSubject = CurrentValueSubject<String, Never>("classic")
    lazy private(set) var uiStylePublisher: AnyPublisher<String, Never> = uiStyleSubject.removeDuplicates().eraseToAnyPublisher()

    func getUiStyle() -> String {
        let stored = sp().string(forKey: Self.KEY_UI_STYLE) ?? sp().string(forKey: Self.KEY_DOCK_THEME) ?? "classic"
        return stored == "liquid_glass" ? "liquid_glass" : "classic"
    }
    func setUiStyle(_ style: String) {
        let value = style == "liquid_glass" ? "liquid_glass" : "classic"
        cachedDefaults.set(value, forKey: Self.KEY_UI_STYLE)
        uiStyleSubject.send(value)
    }

    var recentJwSchoolKeys: [String] {
        guard let raw = sp().string(forKey: Self.KEY_RECENT_JW_SCHOOL_KEYS) else { return [] }
        parsedCacheLock.lock()
        if let hit = cachedRecentJwSchoolKeys, hit.raw == raw {
            parsedCacheLock.unlock()
            return hit.value
        }
        parsedCacheLock.unlock()
        guard let bytes = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([String].self, from: bytes) else { return [] }
        let result = Array(list.filter { !$0.isEmpty }.prefix(3))
        parsedCacheLock.lock()
        cachedRecentJwSchoolKeys = (raw, result)
        parsedCacheLock.unlock()
        return result
    }
    func recordRecentJwSchool(key: String) {
        guard !key.isEmpty else { return }
        let keys = Array(([key] + recentJwSchoolKeys.filter { $0 != key }).prefix(3))
        if let data = try? JSONEncoder().encode(keys), let value = String(data: data, encoding: .utf8) {
            cachedDefaults.set(value, forKey: Self.KEY_RECENT_JW_SCHOOL_KEYS)
        }
    }

    private final class CachedDefaultsProxy {
        private let defaults: UserDefaults
        private let cacheEnabled: Bool
        private let lock = NSLock()
        private var objectCache: [String: Any?] = [:]
        private var boolCache: [String: Bool] = [:]
        private var intCache: [String: Int] = [:]
        private var doubleCache: [String: Double] = [:]
        private var floatCache: [String: Float] = [:]
        private var stringCache: [String: String?] = [:]
        private var stringArrayCache: [String: [String]?] = [:]
        private var writeDepth = 0
        var onExternalInvalidation: (() -> Void)?
        var onKeyWritten: ((String) -> Void)?

        init(defaults: UserDefaults, cacheEnabled: Bool = true) {
            self.defaults = defaults
            self.cacheEnabled = cacheEnabled
        }

        func invalidateAll(fromNotificationObject noteObject: AnyObject? = nil) {
            lock.lock()
            if let noteObject, noteObject === defaults && writeDepth > 0 {
                lock.unlock()
                return
            }
            objectCache.removeAll(keepingCapacity: true)
            boolCache.removeAll(keepingCapacity: true)
            intCache.removeAll(keepingCapacity: true)
            doubleCache.removeAll(keepingCapacity: true)
            floatCache.removeAll(keepingCapacity: true)
            stringCache.removeAll(keepingCapacity: true)
            stringArrayCache.removeAll(keepingCapacity: true)
            lock.unlock()
            onExternalInvalidation?()
        }

        func object(forKey key: String) -> Any? {
            guard cacheEnabled else { return defaults.object(forKey: key) }
            lock.lock()
            if let hit = objectCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.object(forKey: key)
            lock.lock()
            objectCache[key] = v
            lock.unlock()
            return v
        }

        func data(forKey key: String) -> Data? {
            object(forKey: key) as? Data
        }

        func string(forKey key: String) -> String? {
            guard cacheEnabled else { return defaults.string(forKey: key) }
            lock.lock()
            if let hit = stringCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.string(forKey: key)
            lock.lock()
            stringCache[key] = v
            lock.unlock()
            return v
        }

        func bool(forKey key: String) -> Bool {
            guard cacheEnabled else { return defaults.bool(forKey: key) }
            lock.lock()
            if let hit = boolCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.bool(forKey: key)
            lock.lock()
            boolCache[key] = v
            lock.unlock()
            return v
        }

        func integer(forKey key: String) -> Int {
            guard cacheEnabled else { return defaults.integer(forKey: key) }
            lock.lock()
            if let hit = intCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.integer(forKey: key)
            lock.lock()
            intCache[key] = v
            lock.unlock()
            return v
        }

        func double(forKey key: String) -> Double {
            guard cacheEnabled else { return defaults.double(forKey: key) }
            lock.lock()
            if let hit = doubleCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.double(forKey: key)
            lock.lock()
            doubleCache[key] = v
            lock.unlock()
            return v
        }

        func float(forKey key: String) -> Float {
            guard cacheEnabled else { return defaults.float(forKey: key) }
            lock.lock()
            if let hit = floatCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.float(forKey: key)
            lock.lock()
            floatCache[key] = v
            lock.unlock()
            return v
        }

        func stringArray(forKey key: String) -> [String]? {
            guard cacheEnabled else { return defaults.stringArray(forKey: key) }
            lock.lock()
            if let hit = stringArrayCache[key] {
                lock.unlock()
                return hit
            }
            lock.unlock()
            let v = defaults.stringArray(forKey: key)
            lock.lock()
            stringArrayCache[key] = v
            lock.unlock()
            return v
        }

        func set(_ value: Any?, forKey key: String) {
            lock.lock()
            objectCache.removeValue(forKey: key)
            boolCache.removeValue(forKey: key)
            intCache.removeValue(forKey: key)
            doubleCache.removeValue(forKey: key)
            floatCache.removeValue(forKey: key)
            stringCache.removeValue(forKey: key)
            stringArrayCache.removeValue(forKey: key)
            writeDepth += 1
            lock.unlock()
            defaults.set(value, forKey: key)
            lock.lock()
            writeDepth -= 1
            lock.unlock()
            onKeyWritten?(key)
        }

        func removeObject(forKey key: String) {
            lock.lock()
            objectCache.removeValue(forKey: key)
            boolCache.removeValue(forKey: key)
            intCache.removeValue(forKey: key)
            doubleCache.removeValue(forKey: key)
            floatCache.removeValue(forKey: key)
            stringCache.removeValue(forKey: key)
            stringArrayCache.removeValue(forKey: key)
            writeDepth += 1
            lock.unlock()
            defaults.removeObject(forKey: key)
            lock.lock()
            writeDepth -= 1
            lock.unlock()
            onKeyWritten?(key)
        }
    }

    /// 单测注入用:默认 UserDefaults.standard。测试用 suiteName 隔离。
    private let d: UserDefaults
    private let cachedDefaults: CachedDefaultsProxy
    private let parsedCacheLock = NSLock()
    private let mutationLock = NSLock()
    private var _mutationRevision: UInt64 = 0
    private var cachedVisibleDays: (raw: String, value: Set<Int>)?
    private var cachedHolidayRanges: (raw: String, value: [HolidayRange])?
    private var cachedHolidayTransfers: [Int64: (raw: String, value: [HolidayTransferEntry])] = [:]
    private var cachedRecentJwSchoolKeys: (raw: String, value: [String])?
    private var notificationObservers: [NSObjectProtocol] = []

    var mutationRevision: UInt64 {
        mutationLock.lock()
        let rev = _mutationRevision
        mutationLock.unlock()
        return rev
    }

    private func bumpMutationRevision() {
        mutationLock.lock()
        _mutationRevision &+= 1
        mutationLock.unlock()
    }

    private let widgetSharedDefaults: UserDefaults?

    /// The app keeps its existing standard domain; the extension reads the App Group.
    /// Explicit stores and roles let tests model the two process domains independently.
    init(defaults: UserDefaults = .standard, widgetSharedDefaults: UserDefaults? = nil,
         role: ProcessRole = .application) {
        let backing = role == .widgetExtension ? widgetSharedDefaults ?? defaults : defaults
        self.d = backing
        self.cachedDefaults = CachedDefaultsProxy(defaults: backing, cacheEnabled: role == .application)
        self.widgetSharedDefaults = role == .application ? widgetSharedDefaults : nil
        self.cachedDefaults.onExternalInvalidation = { [weak self] in
            self?.clearParsedCaches()
        }
        self.cachedDefaults.onKeyWritten = { [weak self] key in
            self?.invalidateParsedCache(forKey: key)
        }
        let nc = NotificationCenter.default
        let observedDefaults: AnyObject? = (role == .application && backing === UserDefaults.standard) ? backing : nil
        notificationObservers.append(
            nc.addObserver(forName: UserDefaults.didChangeNotification, object: observedDefaults, queue: nil) { [weak self] note in
                guard let self else { return }
                let noteObj = note.object as AnyObject?
                if let shared = self.widgetSharedDefaults, noteObj === shared { return }
                self.cachedDefaults.invalidateAll(fromNotificationObject: noteObj)
            }
        )
        notificationObservers.append(
            nc.addObserver(forName: Notification.Name("UIApplicationWillEnterForegroundNotification"),
                           object: nil, queue: nil) { [weak self] _ in
                self?.cachedDefaults.invalidateAll()
            }
        )
        // 内存真相源启动时为空, 必须先装载磁盘值, 否则第一次写入会把旧记录整表覆盖掉。
        primeConflictDefaultTop()
        // Publish existing installations' saved settings without requiring another toggle.
        syncWidgetPreferences()
        themeKeySubject.send(getThemeKey())
        uiStyleSubject.send(getUiStyle())
    }

    deinit {
        let nc = NotificationCenter.default
        for token in notificationObservers { nc.removeObserver(token) }
    }

    private func clearParsedCaches() {
        parsedCacheLock.lock()
        cachedVisibleDays = nil
        cachedHolidayRanges = nil
        cachedHolidayTransfers.removeAll(keepingCapacity: true)
        cachedRecentJwSchoolKeys = nil
        parsedCacheLock.unlock()
        bumpMutationRevision()
    }

    private func invalidateParsedCache(forKey key: String) {
        parsedCacheLock.lock()
        switch key {
        case Self.KEY_VISIBLE_DAYS:
            cachedVisibleDays = nil
        case Self.KEY_HOLIDAY_OVERRIDES:
            cachedHolidayRanges = nil
        case Self.KEY_RECENT_JW_SCHOOL_KEYS:
            cachedRecentJwSchoolKeys = nil
        default:
            if key.hasPrefix("holiday_transfer_") {
                if let id = Int64(key.dropFirst("holiday_transfer_".count)) {
                    cachedHolidayTransfers.removeValue(forKey: id)
                } else {
                    cachedHolidayTransfers.removeAll(keepingCapacity: true)
                }
            }
        }
        parsedCacheLock.unlock()
        bumpMutationRevision()
    }

    private static let widgetPreferenceKeys: Set<String> = [
        KEY_CURRENT_TABLE_ID,
        KEY_WIDGET_COLORLESS, KEY_WIDGET_SEPARATOR, KEY_WIDGET_USE_ALIAS,
        KEY_THEME, KEY_THEME_MODE, KEY_DARK, KEY_LANG, KEY_DISPLAY_MODE,
        KEY_SHOW_DATE, KEY_VISIBLE_DAYS, KEY_VERT_PUNCT_REPLACE,
        KEY_PERIOD_HEADER_LAYOUT, KEY_PERIOD_HEADER_STYLE, KEY_PERIOD_HEADER_HANGING,
        KEY_PERIOD_HEADER_SHOW_X, KEY_PERIOD_HEADER_HIDE_TIME, KEY_PERIOD_HEADER_TIME_ALIGNMENT,
        KEY_GRID_SHOW_SEPARATORS, KEY_GRID_LONG_BREAK_SPACING, KEY_NEAREST_BUSY_DAY,
        KEY_NEAREST_BUSY_DAY_TRIGGER, KEY_NEAREST_BUSY_DAY_SCHEDULE, KEY_NEAREST_BUSY_DAY_TODAY,
        KEY_NEAREST_BUSY_DAY_WIDGET_TODAY, KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY,
        KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID, KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST,
        KEY_COMPACT_WINDOW_TODAY_FIRST, KEY_WIDGET_SCROLL_ENABLED,
        KEY_HOLIDAY_GREY_HOLIDAY, KEY_HOLIDAY_GREY_WEEKEND, KEY_HOLIDAY_STYLE,
        KEY_HOLIDAY_IGNORE_WORKDAY, KEY_HOLIDAY_OVERRIDES,
        KEY_COURSE_COLOR_MODE, KEY_COURSE_COLOR_SEED_HUE, CustomThemeCore.KEY_THEMES
    ]

    private static func isWidgetPreference(_ key: String) -> Bool {
        widgetPreferenceKeys.contains(key) || key.hasPrefix("holiday_transfer_")
    }

    private func setPreference(_ value: Any?, forKey key: String) {
        cachedDefaults.set(value, forKey: key)
        if Self.isWidgetPreference(key) { widgetSharedDefaults?.set(value, forKey: key) }
    }

    /// 节假日开关、区间、调休映射或年度数据变化; 主 App 据此刷新小组件、手表与提醒。
    static let holidayDataDidChange = Notification.Name("sleepy.holiday.dataDidChange")

    func notifyHolidayDataChanged() {
        NotificationCenter.default.post(name: Self.holidayDataDidChange, object: self)
    }

    private func setHolidayPreference(_ value: Any?, forKey key: String) {
        setPreference(value, forKey: key)
        notifyHolidayDataChanged()
    }

    /// Only the application publishes. An extension never overwrites valid shared
    /// settings with defaults from its separate standard domain. Missing App Group
    /// access retains the previous process-local fallback.
    func syncWidgetPreferences(replacingMissing: Bool = false) {
        guard let shared = widgetSharedDefaults else { return }
        let values = d.dictionaryRepresentation().filter { Self.isWidgetPreference($0.key) }
        if replacingMissing {
            for key in shared.dictionaryRepresentation().keys where Self.isWidgetPreference(key) && values[key] == nil {
                shared.removeObject(forKey: key)
            }
        }
        for (key, value) in values { shared.set(value, forKey: key) }
    }

    private func sp() -> CachedDefaultsProxy { cachedDefaults }

    /// HolidayManager 磁盘缓存与业务 prefs 共用同一存储(← PREFS_NAME 同文件语义)
    var sharedBackedStore: UserDefaults { d }

    /// 实际是否深色:dark→true, light→false, system→isSystemDark。isSystemDark 由调用方传入。 ← isDarkMode
    func isDarkMode(isSystemDark: Bool = false) -> Bool {
        // 向后兼容:旧 boolean KEY_DARK 在无新三态时生效
        if sp().object(forKey: Self.KEY_THEME_MODE) == nil {
            if let legacy = sp().object(forKey: Self.KEY_DARK) as? Bool {
                return legacy
            }
        }
        switch getThemeMode() {
        case Self.THEME_MODE_DARK: return true
        case Self.THEME_MODE_LIGHT: return false
        default: return isSystemDark
        }
    }

    /// 主题模式:light / dark / system。默认 system。 ← getThemeMode/setThemeMode
    func getThemeMode() -> String {
        sp().string(forKey: Self.KEY_THEME_MODE) ?? Self.THEME_MODE_SYSTEM
    }

    func setThemeMode(_ mode: String) {
        precondition(mode == Self.THEME_MODE_LIGHT || mode == Self.THEME_MODE_DARK || mode == Self.THEME_MODE_SYSTEM)
        setPreference(mode, forKey: Self.KEY_THEME_MODE)
    }

    // ===== 画面 =====

    /// 底栏样式的存储值 — false=贴底, true=悬浮药丸。
    /// 未写入时返回 false, 但界面按悬浮处理, 须配合 hasExplicitNavStyle() 判断。
    func isNavFloating() -> Bool {
        sp().bool(forKey: Self.KEY_NAV_DOCK)
    }

    /// 用户是否显式选过底栏样式(2026-10-26 两项制)。
    /// 未写入 = 从未设置 → NavStyleResolver.isFloatingRequested() 按缺省悬浮;
    /// 写入过(含 false=贴底)即用户意志, 直接生效。
    func hasExplicitNavStyle() -> Bool {
        sp().object(forKey: Self.KEY_NAV_DOCK) != nil
    }

    func setNavFloating(_ floating: Bool) {
        sp().set(floating, forKey: Self.KEY_NAV_DOCK)
    }

    // ===== 主题色 =====

    func getThemeKey() -> String {
        sp().string(forKey: Self.KEY_THEME) ?? ThemePresets.KEY_DEFAULT
    }

    func setThemeKey(_ key: String) {
        setPreference(key, forKey: Self.KEY_THEME)
        themeKeySubject.send(key)
    }

    // ===== 提醒 =====

    /// Master toggle — default false
    func isReminderEnabled() -> Bool { sp().bool(forKey: Self.KEY_REMINDER) }
    func setReminderEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_REMINDER) }

    /// Daily reminder sub-toggle — default true (only active when master on)
    func isDailyReminderEnabled() -> Bool {
        sp().object(forKey: Self.KEY_DAILY_ENABLED) as? Bool ?? true
    }
    func setDailyReminderEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_DAILY_ENABLED) }

    /// Daily reminder time "HH:mm" — default "07:00"
    func getDailyReminderTime() -> String { sp().string(forKey: Self.KEY_DAILY_TIME) ?? "07:00" }
    func setDailyReminderTime(_ time: String) { sp().set(time, forKey: Self.KEY_DAILY_TIME) }

    /// Before-class reminder sub-toggle — default false
    func isBeforeClassEnabled() -> Bool { sp().bool(forKey: Self.KEY_BEFORE_CLASS_ENABLED) }
    func setBeforeClassEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_BEFORE_CLASS_ENABLED) }

    /// Minutes before class to notify — default 10
    func getBeforeClassMinutes() -> Int {
        sp().object(forKey: Self.KEY_BEFORE_CLASS_MINUTES) as? Int ?? 10
    }
    func setBeforeClassMinutes(_ minutes: Int) { sp().set(minutes, forKey: Self.KEY_BEFORE_CLASS_MINUTES) }

    // MARK: - v1.0.60 次日预告提醒

    /// 当日提醒子闸 — default true (isTodayReminderEnabled getBoolean(key, DEFAULT_TODAY_REMINDER_ENABLED=true))
    func isTodayReminderEnabled() -> Bool {
        sp().object(forKey: Self.KEY_TODAY_REMINDER_ENABLED) as? Bool ?? Self.DEFAULT_TODAY_REMINDER_ENABLED
    }
    func setTodayReminderEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_TODAY_REMINDER_ENABLED) }

    func isTomorrowReminderEnabled() -> Bool {
        sp().object(forKey: Self.KEY_TOMORROW_REMINDER_ENABLED) as? Bool ?? Self.DEFAULT_TOMORROW_REMINDER_ENABLED
    }
    func setTomorrowReminderEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_TOMORROW_REMINDER_ENABLED) }

    func getTomorrowReminderTime() -> String {
        sp().string(forKey: Self.KEY_TOMORROW_REMINDER_TIME) ?? Self.DEFAULT_TOMORROW_REMINDER_TIME
    }
    func setTomorrowReminderTime(_ s: String) { sp().set(s, forKey: Self.KEY_TOMORROW_REMINDER_TIME) }

    // MARK: - v1.0.60 上课自动勿扰

    func isClassDndEnabled() -> Bool {
        sp().bool(forKey: Self.KEY_CLASS_DND_ENABLED)
    }
    func setClassDndEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_CLASS_DND_ENABLED) }

    // MARK: - v1.0.61 系统日历导入 (对齐)

    func isBeforeClassBannerEnabled() -> Bool {
        // 保留独立投递闸，兼容旧版显式关闭及手表快照。
        // Selecting fluid in an older version did not explicitly disable this
        // preference. Keep the safe default, but honor an explicit false.
        sp().object(forKey: Self.KEY_BEFORE_CLASS_BANNER) as? Bool ?? true
    }
    func setBeforeClassBannerEnabled(_ v: Bool) {
        sp().set(v, forKey: Self.KEY_BEFORE_CLASS_BANNER)
    }

    // fluid 是历史存储值，iOS 使用它选择 ActivityKit 实况活动。
    func isBeforeClassFluidEnabled() -> Bool {
        if let value = sp().object(forKey: Self.KEY_BEFORE_CLASS_LIVE_ACTIVITY) as? Bool { return value }
        if let mode = sp().string(forKey: Self.KEY_BEFORE_CLASS_MODE) { return mode == Self.BEFORE_CLASS_MODE_FLUID }
        return sp().bool(forKey: Self.KEY_BEFORE_CLASS_FLUID)
    }
    func setBeforeClassFluidEnabled(_ v: Bool) {
        sp().set(v, forKey: Self.KEY_BEFORE_CLASS_LIVE_ACTIVITY)
    }

    // ===== 语言 =====

    /// 首启无保存值 → 从 AppleLanguages 推断(等价 原版本 首启跟随系统;
    /// 用户在 App 内切过语言后 KEY_LANG 固定, AppPrefs 为唯一事实来源 ← wrapDefault)。
    /// 读 UserDefaults "AppleLanguages"(launch args/系统设置同源), 非 Locale.preferredLanguages。
    func getLanguage() -> String {
        if let saved = sp().string(forKey: Self.KEY_LANG) { return saved }
        let preferred = sp().stringArray(forKey: "AppleLanguages")?.first
            ?? Locale.preferredLanguages.first ?? "zh-CN"
        if preferred.hasPrefix("zh") {
            return preferred.contains("Hant") || preferred.contains("TW")
                || preferred.contains("HK") || preferred.contains("MO") ? "zh-TW" : "zh-CN"
        }
        if preferred.hasPrefix("en") { return "en" }
        if preferred.hasPrefix("ja") { return "ja" }
        if preferred.hasPrefix("es") { return "es" }
        return "zh-CN"
    }
    func setLanguage(_ lang: String) { setPreference(lang, forKey: Self.KEY_LANG) }

    // ===== 显示模式:节次 / 时间 =====

    /// 显示模式出厂默认 "time"(时间段) — 用户 2026-09-14 指令, ← 原版本 getString(KEY_DISPLAY_MODE, "time")
    func getDisplayMode() -> String { sp().string(forKey: Self.KEY_DISPLAY_MODE) ?? "time" }
    func setDisplayMode(_ mode: String) { setPreference(mode, forKey: Self.KEY_DISPLAY_MODE) }

    /// 启动默认视图 — ← AppPrefs.getStartView 原版本 (出厂默认 "cards": 用户反馈网格更好用)。
    /// 仅通用设置里设置, 手动切换课表顶部视图不写入(原版本 注释硬规则, iOS 一致遵循)。
    func getStartView() -> String { sp().string(forKey: Self.KEY_START_VIEW) ?? "cards" }
    func setStartView(_ mode: String) {
        precondition(mode == "full" || mode == "cards" || mode == "today")
        sp().set(mode, forKey: Self.KEY_START_VIEW)
    }

    // ===== 网格卡片副信息:教室 / 教师 / 无 =====

    func getGridSubInfo() -> String { sp().string(forKey: Self.KEY_GRID_SUB_INFO) ?? "room" }

    func setGridSubInfo(_ value: String) {
        precondition(value == "room" || value == "teacher" || value == "none")
        sp().set(value, forKey: Self.KEY_GRID_SUB_INFO)
    }

    // ===== 冲突课程显示样式：叠层 / 折角 / 竖轨(← v7.10.16s) =====

    /// 滑杆量程/默认值(← CONFLICT_TOP_INSET_RANGE / CONFLICT_FOLD_SIZE_RANGE)
    static let CONFLICT_TOP_INSET_RANGE: ClosedRange<Double> = 4...20
    static let CONFLICT_TOP_INSET_DEFAULT: Double = 7
    static let CONFLICT_FOLD_SIZE_RANGE: ClosedRange<Double> = 8...28
    static let CONFLICT_FOLD_SIZE_DEFAULT: Double = 16

    func getConflictStyle() -> String { sp().string(forKey: Self.KEY_CONFLICT_STYLE) ?? "rail" }

    func setConflictStyle(_ value: String) {
        precondition(value == "stack" || value == "fold" || value == "rail")
        sp().set(value, forKey: Self.KEY_CONFLICT_STYLE)
    }

    // ===== 冲突顶卡收窄量(用户 2026-09-04 拆分: 叠层/竖轨独立配置不共享) =====
    // 首次读取时从旧共用 key 迁移一次(旧值复制到两新 key), 旧 key 停写保留仅作迁移源。

    func getConflictStackInset() -> Double {
        if sp().object(forKey: Self.KEY_CONFLICT_STACK_INSET) == nil {
            sp().set(sp().double(forKey: Self.KEY_CONFLICT_TOP_INSET) == 0
                ? Self.CONFLICT_TOP_INSET_DEFAULT
                : sp().double(forKey: Self.KEY_CONFLICT_TOP_INSET),
                forKey: Self.KEY_CONFLICT_STACK_INSET)
        }
        let v = sp().double(forKey: Self.KEY_CONFLICT_STACK_INSET)
        return v == 0 ? Self.CONFLICT_TOP_INSET_DEFAULT : v
    }

    func setConflictStackInset(_ value: Double) {
        precondition(Self.CONFLICT_TOP_INSET_RANGE.contains(value))
        sp().set(value, forKey: Self.KEY_CONFLICT_STACK_INSET)
    }

    func getConflictRailInset() -> Double {
        if sp().object(forKey: Self.KEY_CONFLICT_RAIL_INSET) == nil {
            sp().set(sp().double(forKey: Self.KEY_CONFLICT_TOP_INSET) == 0
                ? Self.CONFLICT_TOP_INSET_DEFAULT
                : sp().double(forKey: Self.KEY_CONFLICT_TOP_INSET),
                forKey: Self.KEY_CONFLICT_RAIL_INSET)
        }
        let v = sp().double(forKey: Self.KEY_CONFLICT_RAIL_INSET)
        return v == 0 ? Self.CONFLICT_TOP_INSET_DEFAULT : v
    }

    func setConflictRailInset(_ value: Double) {
        precondition(Self.CONFLICT_TOP_INSET_RANGE.contains(value))
        sp().set(value, forKey: Self.KEY_CONFLICT_RAIL_INSET)
    }

    // ===== 冲突折角幅度(fold 样式专有) — 折痕直角边长,视觉/命中区同一真值 =====

    func getConflictFoldSize() -> Double {
        let v = sp().double(forKey: Self.KEY_CONFLICT_FOLD_SIZE)
        return v == 0 ? Self.CONFLICT_FOLD_SIZE_DEFAULT : v
    }

    func setConflictFoldSize(_ value: Double) {
        precondition(Self.CONFLICT_FOLD_SIZE_RANGE.contains(value))
        sp().set(value, forKey: Self.KEY_CONFLICT_FOLD_SIZE)
    }

    // ===== issue#8 主页显示 pill 组(AppPrefs.kt get/set + changeBus) =====
    // iOS 无 changeBus:渲染层在 body 内直读(靠设置页关闭触发父级重建重算),与冲突滑杆同模式。

    func getGridScale() -> Double {
        // ← 原版本 getFloat(key, 1.0f).coerceIn(0.7f, 1.3f): 读侧钳制(存量越界值安全落地)
        let v = sp().object(forKey: Self.KEY_GRID_SCALE) as? Double ?? 1.0
        return min(max(v, Self.GRID_SCALE_RANGE.lowerBound), Self.GRID_SCALE_RANGE.upperBound)
    }

    func setGridScale(_ value: Double) {
        // ← 原 setter 静默 coerceIn(0.7f, 1.3f), 不抛
        setPreference(min(max(value, Self.GRID_SCALE_RANGE.lowerBound), Self.GRID_SCALE_RANGE.upperBound),
                 forKey: Self.KEY_GRID_SCALE)
    }

    func getWeekScale() -> Double {
        // ← 原版本 getFloat(key, 1.0f).coerceIn(0.7f, 1.3f)
        let v = sp().object(forKey: Self.KEY_WEEK_SCALE) as? Double ?? 1.0
        return min(max(v, Self.GRID_SCALE_RANGE.lowerBound), Self.GRID_SCALE_RANGE.upperBound)
    }

    func setWeekScale(_ value: Double) {
        // ← 原 setter 静默 coerceIn(0.7f, 1.3f)
        setPreference(min(max(value, Self.GRID_SCALE_RANGE.lowerBound), Self.GRID_SCALE_RANGE.upperBound),
                 forKey: Self.KEY_WEEK_SCALE)
    }

    func getGridCornerRatio() -> Double {
        // ← 原版本 getFloat(key, 1.0f).coerceIn(0f, 2f)
        let v = sp().object(forKey: Self.KEY_GRID_CORNER_RATIO) as? Double ?? 1.0
        return min(max(v, Self.CORNER_RATIO_RANGE.lowerBound), Self.CORNER_RATIO_RANGE.upperBound)
    }

    func setGridCornerRatio(_ value: Double) {
        // ← 原 setter 静默 coerceIn(0f, 2f)
        setPreference(min(max(value, Self.CORNER_RATIO_RANGE.lowerBound), Self.CORNER_RATIO_RANGE.upperBound),
                 forKey: Self.KEY_GRID_CORNER_RATIO)
    }

    func isWeekTwoColumn() -> Bool { sp().bool(forKey: Self.KEY_WEEK_TWO_COLUMN) }
    func setWeekTwoColumn(_ v: Bool) { sp().set(v, forKey: Self.KEY_WEEK_TWO_COLUMN) }

    func getWeekTwoColumnMode() -> String {
        sp().string(forKey: Self.KEY_WEEK_TWO_COLUMN_MODE) ?? "days"
    }
    func setWeekTwoColumnMode(_ v: String) {
        // ← 原版本: if (v == "balance") "balance" else "days" — 任意其它值静默归一为 "days"
        sp().set(v == "balance" ? "balance" : "days", forKey: Self.KEY_WEEK_TWO_COLUMN_MODE)
    }

    func isWeekHideEmptyDays() -> Bool { sp().bool(forKey: Self.KEY_WEEK_HIDE_EMPTY_DAYS) }
    func setWeekHideEmptyDays(_ v: Bool) { sp().set(v, forKey: Self.KEY_WEEK_HIDE_EMPTY_DAYS) }

    func isWeekUseAlias() -> Bool { sp().bool(forKey: Self.KEY_WEEK_USE_ALIAS) }
    func setWeekUseAlias(_ v: Bool) { sp().set(v, forKey: Self.KEY_WEEK_USE_ALIAS) }

    func isGridUseAlias() -> Bool { sp().bool(forKey: Self.KEY_GRID_USE_ALIAS) }
    func setGridUseAlias(_ v: Bool) { sp().set(v, forKey: Self.KEY_GRID_USE_ALIAS) }

    // issue#26: widget 场景 课程名显示 原名/别名 — 全局一档(所有小组件共享, 渲染器无
    // widgetId, 与 colorless/separator 同先例)。写入后全量刷 timeline
    // (WidgetUpdater.notifyDataChanged, 桌面即时重绘)。
    func isWidgetUseAlias() -> Bool { sp().bool(forKey: Self.KEY_WIDGET_USE_ALIAS) }
    func setWidgetUseAlias(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_WIDGET_USE_ALIAS)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // ===== 冲突簇默认置顶图层 =====
    // JSON Map<clusterKey, layerRepId>;内存真相源(@Published)保瞬时更新 —
    // 点击 → set 同帧刷 UI(用户 2026-09-02:「勾选的那一瞬间课表就应该完成置顶更新」),
    // UserDefaults 落盘异步不驱动 UI(← StateFlow 瞬时通道, v7.10.2)。

    /// 冲突默认置顶内存真相源(实例级 — AppPrefs 单例,与 Kotlin object 对齐)
    private let conflictDefaultTopSubject = ConflictDefaultTopStore.shared

    func getConflictDefaultTop() -> [String: Int64] {
        conflictDefaultTopSubject.map
    }

    func setConflictDefaultTop(_ map: [String: Int64]) {
        conflictDefaultTopSubject.map = map
        // ← encodeDefaultTopMap: JSONEncoder 过 Dictionary[String: Int64]
        if let data = try? JSONEncoder().encode(map) {
            sp().set(data, forKey: Self.KEY_CONFLICT_DEFAULT_TOP)
        } else {
            sp().removeObject(forKey: Self.KEY_CONFLICT_DEFAULT_TOP)
        }
    }

    /// 修改单个 clusterKey;传 nil = 删除该键(回退系统默认)。
    func putConflictDefaultTop(_ clusterKey: String, _ layerRepId: Int64?) {
        var current = getConflictDefaultTop()
        if let id = layerRepId { current[clusterKey] = id } else { current.removeValue(forKey: clusterKey) }
        setConflictDefaultTop(current)
    }

    /// 冷启动加载磁盘值进内存真相源 — 幂等(磁盘值与内存一致时不发射)。
    func primeConflictDefaultTop() {
        guard let data = sp().data(forKey: Self.KEY_CONFLICT_DEFAULT_TOP),
              let disk = try? JSONDecoder().decode([String: Int64].self, from: data) else { return }
        conflictDefaultTopSubject.prime(disk)
    }

    /// SwiftUI 订阅入口(GridConflictLayer @ObservedObject 用)
    static var sharedConflictDefaultTopStore: ConflictDefaultTopStore { ConflictDefaultTopStore.shared }

    // ===== 网格显示日期 =====

    /// 出厂默认 true ← 原版本 getBoolean(KEY_SHOW_DATE, true) (用户反馈找不到开关, 直接默认开)
    func isShowDate() -> Bool {
        sp().object(forKey: Self.KEY_SHOW_DATE) as? Bool ?? true
    }
    func setShowDate(_ v: Bool) { setPreference(v, forKey: Self.KEY_SHOW_DATE) }

    // ===== 可见天 =====

    func getVisibleDays() -> Set<Int> {
        let raw = sp().string(forKey: Self.KEY_VISIBLE_DAYS) ?? "1,2,3,4,5,6,7"
        parsedCacheLock.lock()
        if let hit = cachedVisibleDays, hit.raw == raw {
            parsedCacheLock.unlock()
            return hit.value
        }
        parsedCacheLock.unlock()
        // ← mapNotNull { it.trim().toIntOrNull() }:非数字段丢弃
        let parsed = Set(raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
        parsedCacheLock.lock()
        cachedVisibleDays = (raw, parsed)
        parsedCacheLock.unlock()
        return parsed
    }

    func setVisibleDays(_ days: Set<Int>) {
        let joined = days.sorted().map(String.init).joined(separator: ",")
        setPreference(joined, forKey: Self.KEY_VISIBLE_DAYS)
    }

    // ===== 竖排标点优化(方案B: 标点替换为 Unicode Vertical Forms) — 默认 false =====

    func isVertPunctReplace() -> Bool { sp().bool(forKey: Self.KEY_VERT_PUNCT_REPLACE) }
    func setVertPunctReplace(_ v: Bool) { setPreference(v, forKey: Self.KEY_VERT_PUNCT_REPLACE) }

    // ===== 小组件无色模式 — 默认 false =====

    func isWidgetColorless() -> Bool { sp().bool(forKey: Self.KEY_WIDGET_COLORLESS) }
    func setWidgetColorless(_ v: Bool) { setPreference(v, forKey: Self.KEY_WIDGET_COLORLESS) }

    // ===== App 课程胶囊无色模式 — 默认 false =====

    func isCourseColorless() -> Bool { sp().bool(forKey: Self.KEY_COURSE_COLORLESS) }
    func setCourseColorless(_ v: Bool) { sp().set(v, forKey: Self.KEY_COURSE_COLORLESS) }

    // ===== v1.0.62 B1: 课程配色全局模式 + 种子色相 =====
    // CLASSIC(0)=不用 anchor,走 stableHue 老路径; FOLLOW_THEME(1)=anchor=主题primary hue;
    // CUSTOM(2)=anchor=种子色 hue,未初始化(-1)回退主题 hue。
    func getCourseColorMode() -> Int {
        sp().object(forKey: Self.KEY_COURSE_COLOR_MODE) != nil
            ? sp().integer(forKey: Self.KEY_COURSE_COLOR_MODE)
            : Self.COURSE_COLOR_MODE_CLASSIC
    }
    func setCourseColorMode(_ v: Int) { setPreference(v, forKey: Self.KEY_COURSE_COLOR_MODE) }

    func getCourseColorSeedHue() -> Float {
        guard sp().object(forKey: Self.KEY_COURSE_COLOR_SEED_HUE) != nil else { return Self.COURSE_COLOR_SEED_UNSET }
        return sp().float(forKey: Self.KEY_COURSE_COLOR_SEED_HUE)
    }
    func setCourseColorSeedHue(_ hue: Float) { setPreference(hue, forKey: Self.KEY_COURSE_COLOR_SEED_HUE) }

    // ===== widget v1.0.60 对齐键 (← AppPrefs.kt 同名键) =====

    /// 今天没课时自动显示最近一个有课的日子 — 默认 false
    /// (← KEY_NEAREST_BUSY_DAY; WidgetWeekDataLoader.resolve enabled 入参)
    func isNearestBusyDay() -> Bool { sp().bool(forKey: Self.KEY_NEAREST_BUSY_DAY) }
    func setNearestBusyDay(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func boolDefaultTrue(_ key: String) -> Bool {
        sp().object(forKey: key) == nil ? true : sp().bool(forKey: key)
    }

    func getNearestBusyDayTrigger() -> NearestBusyDayTrigger {
        let raw = sp().string(forKey: Self.KEY_NEAREST_BUSY_DAY_TRIGGER)
        return raw == Self.NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY ? .emptyDay : .afterClasses
    }

    func setNearestBusyDayTrigger(_ trigger: NearestBusyDayTrigger) {
        let raw = trigger == .emptyDay ? Self.NEAREST_BUSY_DAY_TRIGGER_EMPTY_DAY : Self.NEAREST_BUSY_DAY_TRIGGER_AFTER_CLASSES
        setPreference(raw, forKey: Self.KEY_NEAREST_BUSY_DAY_TRIGGER)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func isNearestBusyDaySchedule() -> Bool { boolDefaultTrue(Self.KEY_NEAREST_BUSY_DAY_SCHEDULE) }
    func setNearestBusyDaySchedule(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY_SCHEDULE)
    }

    func isNearestBusyDayToday() -> Bool { boolDefaultTrue(Self.KEY_NEAREST_BUSY_DAY_TODAY) }
    func setNearestBusyDayToday(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY_TODAY)
    }

    func isNearestBusyDayWidgetToday() -> Bool { boolDefaultTrue(Self.KEY_NEAREST_BUSY_DAY_WIDGET_TODAY) }
    func setNearestBusyDayWidgetToday(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY_WIDGET_TODAY)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func isNearestBusyDayWidgetTwoDay() -> Bool { boolDefaultTrue(Self.KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY) }
    func setNearestBusyDayWidgetTwoDay(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY_WIDGET_TWODAY)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func isNearestBusyDayWidgetWeekGrid() -> Bool { boolDefaultTrue(Self.KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID) }
    func setNearestBusyDayWidgetWeekGrid(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY_WIDGET_WEEKGRID)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func isNearestBusyDayWidgetWeekList() -> Bool { boolDefaultTrue(Self.KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST) }
    func setNearestBusyDayWidgetWeekList(_ v: Bool) {
        setPreference(v, forKey: Self.KEY_NEAREST_BUSY_DAY_WIDGET_WEEKLIST)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func isNearestBusyDayEnabledForSchedule() -> Bool { isNearestBusyDay() && isNearestBusyDaySchedule() }
    func isNearestBusyDayEnabledForToday() -> Bool { isNearestBusyDay() && isNearestBusyDayToday() }
    func isNearestBusyDayEnabledForWidgetToday() -> Bool { isNearestBusyDay() && isNearestBusyDayWidgetToday() }
    func isNearestBusyDayEnabledForWidgetTwoDay() -> Bool { isNearestBusyDay() && isNearestBusyDayWidgetTwoDay() }
    func isNearestBusyDayEnabledForWidgetWeekGrid() -> Bool { isNearestBusyDay() && isNearestBusyDayWidgetWeekGrid() }
    func isNearestBusyDayEnabledForWidgetWeekList() -> Bool { isNearestBusyDay() && isNearestBusyDayWidgetWeekList() }

    /// 仅 Watch 课程时间带: 今日结束后预览下一个自然日, 默认关闭。
    /// 与最近有课日及明日提醒独立; 手机设置页负责请求 Watch 同步。
    func isWatchTimeStripTomorrow() -> Bool { sp().bool(forKey: Self.KEY_WATCH_TIME_STRIP_TOMORROW) }
    func setWatchTimeStripTomorrow(_ v: Bool) { sp().set(v, forKey: Self.KEY_WATCH_TIME_STRIP_TOMORROW) }

    /// 最小档三天窗口锚点全局旧值 — 默认 true (getBoolean(KEY_COMPACT_WINDOW_TODAY_FIRST, true);
    /// 2026-09-15 用户令: 未写入过时今日居第一位)
    /// 仅作 per-kind 显式值未设置时的迁移默认 (WidgetCompactWindowStore.resolve)
    func isCompactWindowTodayFirst() -> Bool {
        sp().object(forKey: Self.KEY_COMPACT_WINDOW_TODAY_FIRST) as? Bool ?? true
    }

    // ===== WeekView 纯文字组件:课程间分隔线 — 默认 true =====

    func isWidgetSeparator() -> Bool {
        sp().object(forKey: Self.KEY_WIDGET_SEPARATOR) as? Bool ?? true
    }
    func setWidgetSeparator(_ v: Bool) { setPreference(v, forKey: Self.KEY_WIDGET_SEPARATOR) }

    // ===== 节假日灰显 =====

    /// 法定节假日灰显开关 — 默认 true ← isHolidayGreyHoliday
    func isHolidayGreyHoliday() -> Bool {
        sp().object(forKey: Self.KEY_HOLIDAY_GREY_HOLIDAY) as? Bool ?? true
    }
    func setHolidayGreyHoliday(_ v: Bool) { setHolidayPreference(v, forKey: Self.KEY_HOLIDAY_GREY_HOLIDAY) }

    /// 周末灰显开关 — 默认 true ← isHolidayGreyWeekend
    func isHolidayGreyWeekend() -> Bool {
        sp().object(forKey: Self.KEY_HOLIDAY_GREY_WEEKEND) as? Bool ?? true
    }
    func setHolidayGreyWeekend(_ v: Bool) { setHolidayPreference(v, forKey: Self.KEY_HOLIDAY_GREY_WEEKEND) }

    /// 灰显样式 — 默认 "grey" ← getHolidayStyle/setHolidayStyle
    func getHolidayStyle() -> String {
        sp().string(forKey: Self.KEY_HOLIDAY_STYLE) ?? "grey"
    }
    func setHolidayStyle(_ style: String) {
        precondition(style == "grey" || style == "strikethrough")
        setHolidayPreference(style, forKey: Self.KEY_HOLIDAY_STYLE)
    }

    /// 忽略补班日 — 默认 true ← isHolidayIgnoreWorkday
    func isHolidayIgnoreWorkday() -> Bool {
        sp().object(forKey: Self.KEY_HOLIDAY_IGNORE_WORKDAY) as? Bool ?? true
    }
    func setHolidayIgnoreWorkday(_ v: Bool) { setHolidayPreference(v, forKey: Self.KEY_HOLIDAY_IGNORE_WORKDAY) }

    /// 用户范围化覆盖段: 编辑/新增/删除节日段 ← getHolidayRanges/setHolidayRanges
    func getHolidayRanges() -> [HolidayRange] {
        let raw = sp().string(forKey: Self.KEY_HOLIDAY_OVERRIDES) ?? "[]"
        parsedCacheLock.lock()
        if let hit = cachedHolidayRanges, hit.raw == raw {
            parsedCacheLock.unlock()
            return hit.value
        }
        parsedCacheLock.unlock()
        let decoded = HolidayRangeOps.decodeOverrides(raw)
        parsedCacheLock.lock()
        cachedHolidayRanges = (raw, decoded)
        parsedCacheLock.unlock()
        return decoded
    }
    func setHolidayRanges(_ ranges: [HolidayRange]) {
        setHolidayPreference(HolidayRangeOps.encodeOverrides(ranges), forKey: Self.KEY_HOLIDAY_OVERRIDES)
    }

    // ===== 节假日提醒规则开关 (v1.0.60 对齐) =====
    // 总开关默认 false(getBoolean(KEY_HOLIDAY_REMINDER_RULES_ENABLED, false) —
    // 出厂不自动开启规则, 用户显式打开), 四类规则子开关默认 true(← getBoolean(KEY, true))。
    static let KEY_HOLIDAY_REMINDER_RULES_ENABLED = "holiday_reminder_rules_enabled"
    static let KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY = "holiday_reminder_public_holiday"
    static let KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY = "holiday_reminder_transfer_holiday"
    static let KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY = "holiday_reminder_makeup_workday"
    static let KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND = "holiday_reminder_ordinary_weekend"

    private func reminderFlag(_ key: String) -> Bool {
        sp().object(forKey: key) as? Bool ?? true
    }

    func isHolidayReminderRulesEnabled() -> Bool {
        sp().object(forKey: Self.KEY_HOLIDAY_REMINDER_RULES_ENABLED) as? Bool ?? false
    }
    func setHolidayReminderRulesEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_HOLIDAY_REMINDER_RULES_ENABLED) }
    func isHolidayReminderPublicHolidayEnabled() -> Bool { reminderFlag(Self.KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY) }
    func setHolidayReminderPublicHolidayEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_HOLIDAY_REMINDER_PUBLIC_HOLIDAY) }
    func isHolidayReminderTransferHolidayEnabled() -> Bool { reminderFlag(Self.KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY) }
    func setHolidayReminderTransferHolidayEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_HOLIDAY_REMINDER_TRANSFER_HOLIDAY) }
    func isHolidayReminderMakeupWorkdayEnabled() -> Bool { reminderFlag(Self.KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY) }
    func setHolidayReminderMakeupWorkdayEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_HOLIDAY_REMINDER_MAKEUP_WORKDAY) }
    func isHolidayReminderOrdinaryWeekendEnabled() -> Bool { reminderFlag(Self.KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND) }
    func setHolidayReminderOrdinaryWeekendEnabled(_ v: Bool) { sp().set(v, forKey: Self.KEY_HOLIDAY_REMINDER_ORDINARY_WEEKEND) }

    // ===== 系统日历导入 (v1.0.61 对齐, ← 原版本 同名 KEY, 默认值 1:1) =====
    // iOS 平台映射: 原 calendarId 是 Long(内容库 _ID) → iOS 用 EKCalendar.calendarIdentifier(String)。
    //   "未选"(原版本 Long -1) 等价 = key 不存在(d.object(forKey:)==nil)。
    static let KEY_CALENDAR_TARGET_ID = "calendar_import_target_id"       // String?(EKCalendar identifier) 默认 unset
    static let KEY_CALENDAR_IMPORT_RANGE = "calendar_import_range"        // String "NEXT_WEEK"/"NEXT_MONTH"/"SEMESTER" 默认 NEXT_WEEK
    static let KEY_CALENDAR_APPLY_TRANSFERS = "calendar_import_apply_transfers" // bool 默认 true
    static let KEY_CALENDAR_REMINDER_MINUTES = "calendar_import_reminder_minutes" // int 默认 15, -1 = 无普通提醒
    static let KEY_CALENDAR_FIRST_ALARM = "calendar_import_first_alarm"   // bool 默认 false
    static let KEY_CALENDAR_FIRST_ALARM_MINUTES = "calendar_import_first_alarm_minutes" // int 默认 60

    /// 目标日历 EKCalendar.calendarIdentifier; 未设置 = nil(getLong 默认 -1)
    func getCalendarTargetId() -> String? { sp().string(forKey: Self.KEY_CALENDAR_TARGET_ID) }
    func setCalendarTargetId(_ id: String) { sp().set(id, forKey: Self.KEY_CALENDAR_TARGET_ID) }

    func getCalendarImportRange() -> String {
        sp().string(forKey: Self.KEY_CALENDAR_IMPORT_RANGE) ?? "NEXT_WEEK"
    }
    func setCalendarImportRange(_ range: String) {
        precondition((["NEXT_WEEK", "NEXT_MONTH", "SEMESTER"] as Set).contains(range))
        sp().set(range, forKey: Self.KEY_CALENDAR_IMPORT_RANGE)
    }

    // ← 原版本 同名 KEY 默认值 1:1 (apply_transfers=true, first_alarm=false)
    func isCalendarApplyTransfers() -> Bool {
        sp().object(forKey: Self.KEY_CALENDAR_APPLY_TRANSFERS) as? Bool ?? true
    }
    func setCalendarApplyTransfers(_ enabled: Bool) { sp().set(enabled, forKey: Self.KEY_CALENDAR_APPLY_TRANSFERS) }

    /// nil = 日历事件不加普通提醒(sp.getInt(KEY, 15).takeIf { it >= 0 }; -1 = 关)
    func getCalendarReminderMinutes() -> Int? {
        let v = sp().object(forKey: Self.KEY_CALENDAR_REMINDER_MINUTES) as? Int ?? 15
        return v >= 0 ? v : nil
    }
    /// 传 nil 存 -1(关提醒); 数值钳制 0...999(coerceIn)
    func setCalendarReminderMinutes(_ minutes: Int?) {
        sp().set(minutes.map { min(max($0, 0), 999) } ?? -1, forKey: Self.KEY_CALENDAR_REMINDER_MINUTES)
    }
    func isCalendarFirstAlarmEnabled() -> Bool { sp().bool(forKey: Self.KEY_CALENDAR_FIRST_ALARM) }
    func setCalendarFirstAlarmEnabled(_ enabled: Bool) { sp().set(enabled, forKey: Self.KEY_CALENDAR_FIRST_ALARM) }
    func getCalendarFirstAlarmMinutes() -> Int {
        min(max(sp().object(forKey: Self.KEY_CALENDAR_FIRST_ALARM_MINUTES) as? Int ?? 60, 0), 999)
    }
    func setCalendarFirstAlarmMinutes(_ minutes: Int) {
        sp().set(min(max(minutes, 0), 999), forKey: Self.KEY_CALENDAR_FIRST_ALARM_MINUTES)
    }

    // ===== issue#44 调休映射(按课表隔离, 放假日→补班日) =====

    /// 调休映射按课表 ID 单独存 key — 各校补法不同(同一天 A 校补周四、B 校补周一),
    /// 全局一份会跨表套错。删表时可整键删除。
    private static func transferKey(_ tableId: Int64) -> String { "holiday_transfer_\(tableId)" }

    /// 某课表的调休映射; 无表/未设置 = 空(全部按自然星期取课)
    func getHolidayTransfers(_ tableId: Int64) -> [HolidayTransferEntry] {
        let raw = sp().string(forKey: Self.transferKey(tableId)) ?? "[]"
        parsedCacheLock.lock()
        if let hit = cachedHolidayTransfers[tableId], hit.raw == raw {
            parsedCacheLock.unlock()
            return hit.value
        }
        parsedCacheLock.unlock()
        let decoded = HolidayTransferOps.decodeTransfers(raw)
        parsedCacheLock.lock()
        if cachedHolidayTransfers.count >= 32 { cachedHolidayTransfers.removeAll(keepingCapacity: true) }
        cachedHolidayTransfers[tableId] = (raw, decoded)
        parsedCacheLock.unlock()
        return decoded
    }

    func setHolidayTransfers(_ tableId: Int64, _ transfers: [HolidayTransferEntry]) {
        setHolidayPreference(HolidayTransferOps.encodeTransfers(transfers), forKey: Self.transferKey(tableId))
    }

    /// 设/改某放假日的映射; targetDate = nil → 清除该放假日(回到自然星期)。
    /// 互斥(后选覆盖前选): 写入前移除同 targetDate 的既有条目 — 一天只能上一次课。
    func updateHolidayTransfer(_ tableId: Int64, sourceDate: Date, targetDate: Date?, segmentId: String) {
        let existing = getHolidayTransfers(tableId)
        let next: [HolidayTransferEntry]
        if let td = targetDate {
            next = HolidayTransferOps.withTargetExclusivity(
                existing, HolidayTransferEntry(sourceDate: sourceDate, targetDate: td, segmentId: segmentId))
        } else {
            next = existing.filter { $0.sourceDate != sourceDate }
        }
        setHolidayTransfers(tableId, next)
    }

    // MARK: - 节次表头设置(← AppPrefs.kt getPeriodHeaderLayout/Style/Hanging + isPeriodHeaderShowX, v1.0.60)
    // iOS 渲染层在 body 内直读(设置页切换触发父级重建),与冲突滑杆/网格缩放同模式 —
    // 无 changeBus,无 @Published 注入。

    /// Header layout 有两个持久态; 旧值 "vertical" 映射到 "three_line" — 升级时 UI 始终有选项。
    func getPeriodHeaderLayout() -> String {
        switch sp().string(forKey: Self.KEY_PERIOD_HEADER_LAYOUT) ?? "legacy" {
        case "three_line", "vertical": return "three_line"
        default: return "legacy"
        }
    }
    func setPeriodHeaderLayout(_ value: String) {
        precondition(value == "legacy" || value == "three_line")
        setPreference(value, forKey: Self.KEY_PERIOD_HEADER_LAYOUT)
    }
    func getPeriodHeaderStyle() -> String {
        sp().string(forKey: Self.KEY_PERIOD_HEADER_STYLE) ?? "arabic"
    }
    func setPeriodHeaderStyle(_ value: String) {
        let allowed: Set<String> = ["arabic", "chinese", "financial", "circled", "roman"]
        precondition(allowed.contains(value))
        setPreference(value, forKey: Self.KEY_PERIOD_HEADER_STYLE)
    }
    func getPeriodHeaderHanging() -> Float {
        let raw = sp().float(forKey: Self.KEY_PERIOD_HEADER_HANGING)
        return max(-1.0, min(1.0, raw))
    }
    func setPeriodHeaderHanging(_ value: Float) {
        setPreference(max(-1.0, min(1.0, value)), forKey: Self.KEY_PERIOD_HEADER_HANGING)
    }
    func isPeriodHeaderShowX() -> Bool {
        sp().bool(forKey: Self.KEY_PERIOD_HEADER_SHOW_X)
    }
    func setPeriodHeaderShowX(_ value: Bool) {
        setPreference(value, forKey: Self.KEY_PERIOD_HEADER_SHOW_X)
    }
    func isPeriodHeaderHideTime() -> Bool {
        sp().bool(forKey: Self.KEY_PERIOD_HEADER_HIDE_TIME)
    }
    func setPeriodHeaderHideTime(_ value: Bool) {
        setPreference(value, forKey: Self.KEY_PERIOD_HEADER_HIDE_TIME)
    }

    // ← Android AppPrefs.getPeriodHeaderTimeAlignment / setPeriodHeaderTimeAlignment (v1.0.63 #259)
    static let KEY_PERIOD_HEADER_TIME_ALIGNMENT = "period_header_time_alignment" // "dash" / "center", default "dash"

    func getPeriodHeaderTimeAlignment() -> String {
        let v = sp().string(forKey: Self.KEY_PERIOD_HEADER_TIME_ALIGNMENT) ?? "dash"
        return v == "center" ? "center" : "dash"
    }
    func setPeriodHeaderTimeAlignment(_ value: String) {
        precondition(value == "dash" || value == "center")
        setPreference(value, forKey: Self.KEY_PERIOD_HEADER_TIME_ALIGNMENT)
    }

    // ===== v1.1.3 #576: 左侧节次栏字号/栏宽, 网格卡片文字(课程名/副信息)字号、行数、位置 =====
    // 下列两条偏好经 periodHeaderColumnSize/gridHeaderColumn(PeriodHeaderColumnSizing.swift)
    // 统一求解列宽与整列字号, 真实周视图网格(CardsGridView)与设置页预览(GridPreviewMetrics)
    // 共用同一入口, 读写/迁移/两处渲染均已接入。

    static let PERIOD_HEADER_SIZE_RANGE: ClosedRange<Float> = 0.7...1.5
    static let GRID_CARD_TEXT_SCALE_RANGE: ClosedRange<CGFloat> = 0.7...1.6
    static let GRID_NAME_LINES_RANGE: ClosedRange<Int> = 1...10
    static let GRID_SUB_LINES_RANGE: ClosedRange<Int> = 1...6

    func getPeriodHeaderFontScale() -> Float {
        let raw = sp().object(forKey: Self.KEY_PERIOD_HEADER_FONT_SCALE) != nil
            ? sp().float(forKey: Self.KEY_PERIOD_HEADER_FONT_SCALE) : 1
        return min(max(raw, Self.PERIOD_HEADER_SIZE_RANGE.lowerBound), Self.PERIOD_HEADER_SIZE_RANGE.upperBound)
    }
    func setPeriodHeaderFontScale(_ value: Float) {
        setPreference(min(max(value, Self.PERIOD_HEADER_SIZE_RANGE.lowerBound), Self.PERIOD_HEADER_SIZE_RANGE.upperBound),
                      forKey: Self.KEY_PERIOD_HEADER_FONT_SCALE)
    }
    func getPeriodHeaderWidthScale() -> Float {
        let raw = sp().object(forKey: Self.KEY_PERIOD_HEADER_WIDTH_SCALE) != nil
            ? sp().float(forKey: Self.KEY_PERIOD_HEADER_WIDTH_SCALE) : 1
        return min(max(raw, Self.PERIOD_HEADER_SIZE_RANGE.lowerBound), Self.PERIOD_HEADER_SIZE_RANGE.upperBound)
    }
    func setPeriodHeaderWidthScale(_ value: Float) {
        setPreference(min(max(value, Self.PERIOD_HEADER_SIZE_RANGE.lowerBound), Self.PERIOD_HEADER_SIZE_RANGE.upperBound),
                      forKey: Self.KEY_PERIOD_HEADER_WIDTH_SCALE)
    }

    /// 课程名与副信息的全部文字设置; 未设置的项取默认值, 与引入该设置前的外观一致。
    func getGridCardText() -> GridCardTextSpec {
        let d = GridCardTextSpec()
        let prefs = sp()
        func clampedLines(_ raw: Int, _ range: ClosedRange<Int>) -> Int { min(max(raw, range.lowerBound), range.upperBound) }
        func clampedScale(_ raw: Float) -> CGFloat {
            CGFloat(min(max(raw, Self.GRID_CARD_TEXT_SCALE_RANGE.lowerBound), Self.GRID_CARD_TEXT_SCALE_RANGE.upperBound))
        }
        func clampedPos(_ raw: Float) -> CGFloat { CGFloat(min(max(raw, 0), 1)) }
        let hasName = prefs.object(forKey: Self.KEY_GRID_NAME_TEXT_SCALE) != nil
        let hasSub = prefs.object(forKey: Self.KEY_GRID_SUB_TEXT_SCALE) != nil
        let name = GridTextSpec(
            scale: hasName ? clampedScale(prefs.float(forKey: Self.KEY_GRID_NAME_TEXT_SCALE)) : d.name.scale,
            maxLines: clampedLines(prefs.object(forKey: Self.KEY_GRID_NAME_MAX_LINES) as? Int ?? Int(d.name.maxLines), Self.GRID_NAME_LINES_RANGE),
            x: prefs.object(forKey: Self.KEY_GRID_NAME_POS_X) != nil ? clampedPos(prefs.float(forKey: Self.KEY_GRID_NAME_POS_X)) : d.name.x,
            y: prefs.object(forKey: Self.KEY_GRID_NAME_POS_Y) != nil ? clampedPos(prefs.float(forKey: Self.KEY_GRID_NAME_POS_Y)) : d.name.y)
        let sub = GridTextSpec(
            scale: hasSub ? clampedScale(prefs.float(forKey: Self.KEY_GRID_SUB_TEXT_SCALE)) : d.sub.scale,
            maxLines: clampedLines(prefs.object(forKey: Self.KEY_GRID_SUB_MAX_LINES) as? Int ?? Int(d.sub.maxLines), Self.GRID_SUB_LINES_RANGE),
            x: prefs.object(forKey: Self.KEY_GRID_SUB_POS_X) != nil ? clampedPos(prefs.float(forKey: Self.KEY_GRID_SUB_POS_X)) : d.sub.x,
            y: prefs.object(forKey: Self.KEY_GRID_SUB_POS_Y) != nil ? clampedPos(prefs.float(forKey: Self.KEY_GRID_SUB_POS_Y)) : d.sub.y)
        return GridCardTextSpec(name: name, sub: sub)
    }

    func setGridCardText(_ value: GridCardTextSpec) {
        let name = GridTextSpec(scale: min(max(value.name.scale, Self.GRID_CARD_TEXT_SCALE_RANGE.lowerBound), Self.GRID_CARD_TEXT_SCALE_RANGE.upperBound),
                                maxLines: min(max(value.name.maxLines, Self.GRID_NAME_LINES_RANGE.lowerBound), Self.GRID_NAME_LINES_RANGE.upperBound),
                                x: min(max(value.name.x, 0), 1), y: min(max(value.name.y, 0), 1))
        let sub = GridTextSpec(scale: min(max(value.sub.scale, Self.GRID_CARD_TEXT_SCALE_RANGE.lowerBound), Self.GRID_CARD_TEXT_SCALE_RANGE.upperBound),
                               maxLines: min(max(value.sub.maxLines, Self.GRID_SUB_LINES_RANGE.lowerBound), Self.GRID_SUB_LINES_RANGE.upperBound),
                               x: min(max(value.sub.x, 0), 1), y: min(max(value.sub.y, 0), 1))
        setPreference(Float(name.scale), forKey: Self.KEY_GRID_NAME_TEXT_SCALE)
        setPreference(name.maxLines, forKey: Self.KEY_GRID_NAME_MAX_LINES)
        setPreference(Float(name.x), forKey: Self.KEY_GRID_NAME_POS_X)
        setPreference(Float(name.y), forKey: Self.KEY_GRID_NAME_POS_Y)
        setPreference(Float(sub.scale), forKey: Self.KEY_GRID_SUB_TEXT_SCALE)
        setPreference(sub.maxLines, forKey: Self.KEY_GRID_SUB_MAX_LINES)
        setPreference(Float(sub.x), forKey: Self.KEY_GRID_SUB_POS_X)
        setPreference(Float(sub.y), forKey: Self.KEY_GRID_SUB_POS_Y)
        // ← 原版本 八个键一次写入, 只通知一次(_changeBus.tryEmit); iOS 本文件惯例是
        // setPreference 逐键落盘(含小组件同步), 设置页自身持有 @State 立即刷新, 不另设变更总线。
    }

    // MARK: - 实验室开关组 getter(← AppPrefs.kt KEY_GRID_* / KEY_SHOW_VIEW_SWITCHER, v1.0.56)
    // GeneralSettingsScreen.LabPrefs / CourseTableView.GridLabPrefs 此前经 UserDefaults.standard
    // 同源直读(AppPrefs.shared 默认 suite 即 standard), 行为等价; 本组为正式归属地。
    // iOS 无 changeBus: 渲染层 body 内直读, 写入无需广播。

    /// ← Android getUndoDepth/setUndoDepth。缺省 5; 保留 0 与负值, 不做正数钳制。
    func getUndoDepth() -> Int {
        sp().object(forKey: Self.KEY_UNDO_DEPTH) as? Int ?? Self.DEFAULT_UNDO_DEPTH
    }
    func setUndoDepth(_ value: Int) { sp().set(value, forKey: Self.KEY_UNDO_DEPTH) }

    /// 自动收起无课晚间节次 — default false ← isGridAutoHideEmptyEvening
    func isGridAutoHideEmptyEvening() -> Bool {
        sp().object(forKey: Self.KEY_GRID_AUTO_HIDE_EMPTY_EVENING) as? Bool ?? false
    }
    func setGridAutoHideEmptyEvening(_ v: Bool) { sp().set(v, forKey: Self.KEY_GRID_AUTO_HIDE_EMPTY_EVENING) }

    /// 自适应行高(默认固定 52dp 基座) — default false ← isGridAdaptiveHeight
    func isGridAdaptiveHeight() -> Bool {
        sp().object(forKey: Self.KEY_GRID_ADAPTIVE_HEIGHT) as? Bool ?? false
    }
    func setGridAdaptiveHeight(_ v: Bool) { sp().set(v, forKey: Self.KEY_GRID_ADAPTIVE_HEIGHT) }

    /// 晚间起始时间 "HH:mm" — default "18:00" ← getGridEveningStart
    func getGridEveningStart() -> String {
        sp().string(forKey: Self.KEY_GRID_EVENING_START) ?? "18:00"
    }
    func setGridEveningStart(_ v: String) { sp().set(v, forKey: Self.KEY_GRID_EVENING_START) }

    /// 手表回执「已同步」时刻 (epoch ms, 0=从未) — WatchSyncCoordinator 收
    /// context[watchAck] 落此键; capture 读回镜像下发手表 (显示单源)。
    func getWatchAckSentAt() -> Int64 { sp().object(forKey: Self.KEY_WATCH_ACK_SENT_AT) as? Int64 ?? 0 }
    func setWatchAckSentAt(_ ms: Int64) { sp().set(ms, forKey: Self.KEY_WATCH_ACK_SENT_AT) }

    // ===== 当前选中课表 (首页呈现与通知对齐) ← AppPrefs.kt getCurrentTableId/setCurrentTableId/clearCurrentTableId =====

    func getCurrentTableId() -> Int64? {
        let id = sp().object(forKey: Self.KEY_CURRENT_TABLE_ID) as? Int64 ?? -1
        return id > 0 ? id : nil
    }

    func setCurrentTableId(_ tableId: Int64) {
        setPreference(tableId, forKey: Self.KEY_CURRENT_TABLE_ID)
    }

    func clearCurrentTableId() {
        setPreference(nil, forKey: Self.KEY_CURRENT_TABLE_ID)
    }

    /// 双指行高缩放确认值 — default 1.0 ← getGridRowScale(原版本 读侧不钳制, iOS 一致)
    func getGridRowScale() -> Double {
        sp().object(forKey: Self.KEY_GRID_ROW_SCALE) as? Double ?? 1.0
    }
    func setGridRowScale(_ v: Double) { sp().set(v, forKey: Self.KEY_GRID_ROW_SCALE) }

    /// 双指捏放行高 — default true(1.0.64 转正; 关=手势不挂) ← isGridPinchZoom
    func isGridPinchZoom() -> Bool {
        sp().object(forKey: Self.KEY_GRID_PINCH_ZOOM) as? Bool ?? Self.DEFAULT_GRID_PINCH_ZOOM
    }
    func setGridPinchZoom(_ v: Bool) { sp().set(v, forKey: Self.KEY_GRID_PINCH_ZOOM) }

    /// 网格额外分隔线 — default false ← isGridShowSeparators
    func isGridShowSeparators() -> Bool {
        sp().object(forKey: Self.KEY_GRID_SHOW_SEPARATORS) as? Bool ?? Self.DEFAULT_GRID_SHOW_SEPARATORS
    }
    func setGridShowSeparators(_ v: Bool) { setPreference(v, forKey: Self.KEY_GRID_SHOW_SEPARATORS) }

    /// 长课间额外留白 — default false ← isGridLongBreakSpacing
    func isGridLongBreakSpacing() -> Bool {
        sp().object(forKey: Self.KEY_GRID_LONG_BREAK_SPACING) as? Bool ?? Self.DEFAULT_GRID_LONG_BREAK_SPACING
    }
    func setGridLongBreakSpacing(_ v: Bool) { setPreference(v, forKey: Self.KEY_GRID_LONG_BREAK_SPACING) }

    /// 首页周/网格视图切换栏显隐 — default true ← isShowViewSwitcher getBoolean(key, true)
    func isShowViewSwitcher() -> Bool {
        sp().object(forKey: Self.KEY_SHOW_VIEW_SWITCHER) as? Bool ?? true
    }
    func setShowViewSwitcher(_ v: Bool) { sp().set(v, forKey: Self.KEY_SHOW_VIEW_SWITCHER) }

    /// 删表时清掉该表映射
    func clearHolidayTransfers(_ tableId: Int64) {
        sp().removeObject(forKey: Self.transferKey(tableId))
    }

    // MARK: - Game Center 成就

    private static let KEY_ACHIEVEMENT_IMPORT_SUCCESS  = "achievement_import_success"
    private static let KEY_ACHIEVEMENT_NOTIFICATION_ON = "achievement_notification_on"
    private static let KEY_ACHIEVEMENT_WIDGET_ADD      = "achievement_widget_add"
    private static let KEY_ACHIEVEMENT_SHARE_SUCCESS   = "achievement_share_success"
    private static let KEY_ACHIEVEMENT_EXPORT_BACKUP   = "achievement_export_backup"
    private static let KEY_ACHIEVEMENT_IMPORT_TWICE    = "achievement_import_twice"
    private static let KEY_ACHIEVEMENT_DELETE_ONCE     = "achievement_delete_once"
    private static let KEY_ACHIEVEMENT_IMPORT_BACKUP   = "achievement_import_backup"
    private static let KEY_ACHIEVEMENT_IMPORT_COUNT    = "achievement_import_count"

    func isAchievementImportSuccessUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_IMPORT_SUCCESS) }
    func setAchievementImportSuccessUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_IMPORT_SUCCESS) }

    func isAchievementNotificationOnUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_NOTIFICATION_ON) }
    func setAchievementNotificationOnUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_NOTIFICATION_ON) }

    func isAchievementWidgetAddUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_WIDGET_ADD) }
    func setAchievementWidgetAddUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_WIDGET_ADD) }

    func isAchievementShareSuccessUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_SHARE_SUCCESS) }
    func setAchievementShareSuccessUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_SHARE_SUCCESS) }

    func isAchievementExportBackupUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_EXPORT_BACKUP) }
    func setAchievementExportBackupUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_EXPORT_BACKUP) }

    func isAchievementImportTwiceUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_IMPORT_TWICE) }
    func setAchievementImportTwiceUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_IMPORT_TWICE) }

    func isAchievementDeleteOnceUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_DELETE_ONCE) }
    func setAchievementDeleteOnceUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_DELETE_ONCE) }

    func isAchievementImportBackupUnlocked() -> Bool  { sp().bool(forKey: Self.KEY_ACHIEVEMENT_IMPORT_BACKUP) }
    func setAchievementImportBackupUnlocked(_ v: Bool) { sp().set(v, forKey: Self.KEY_ACHIEVEMENT_IMPORT_BACKUP) }

    func getAchievementImportCount() -> Int { sp().integer(forKey: Self.KEY_ACHIEVEMENT_IMPORT_COUNT) }

    @discardableResult
    func incrementAchievementImportCount() -> Int {
        let n = getAchievementImportCount() + 1
        sp().set(n, forKey: Self.KEY_ACHIEVEMENT_IMPORT_COUNT)
        return n
    }
}

/// 冲突默认置顶内存真相源(← MutableStateFlow) — @Published 供 SwiftUI 同帧刷 UI
final class ConflictDefaultTopStore: ObservableObject {
    static let shared = ConflictDefaultTopStore()
    @Published var map: [String: Int64] = [:]

    /// 幂等加载: 磁盘值与内存一致时不发射
    func prime(_ disk: [String: Int64]) {
        if map != disk { map = disk }
    }
}
