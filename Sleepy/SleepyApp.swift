// SleepyApp.swift — ← SleepyApp.kt + MainActivity.kt
// iOS App 壳: 全局依赖初始化 + 主题 Provider + 4 Tab 底栏 + overlay 导航 + 深链。
//
// 平台映射:
//   - SleepyApp.onCreate(通知调度/小组件刷新) → AppDelegate.init + didFinishLaunching
//   - MainActivity.setContent + AppRoot → WindowGroup { AppRoot }
//   - 深链 EXTRA_COURSE_ID → URL scheme sleepy://course/<id>(平台差异表#4)
//   - pendingImportText(外部 json 打开) → onOpenURL sleepy://import?text=
//
// MainActivity 职责 → iOS 承接表 (app-shell slice, 2026-10):
//   - 深链 EXTRA_COURSE_ID / onNewIntent    → onOpenURL (sleepy://course, sleepy://import)
//   - autoShowImportOnceState (一键导入引导) → 管理页 sheet 通道 (无跨进程一次性标记缺口)
//   - pendingImportText → EXTRA_DRAFT_ID 打开 import   → 外部打开走 URL; 草稿恢复待 data-migrations
//   - uiMode 监听 (dark 实时重算, configChanges 不重建) → iOS 系统 dark 自动驱动颜色资源, 无需信号
//   - splash 替换 (installSplashScreen)               → iOS 无公开 splash API, 记录 no-analog
//   - HighRefreshRate 120Hz 请求                        → 不移植 Android 窗口固定高刷开关；iOS 按需调度，不保证 120Hz
//   - 权限请求序 (runtime permission)                   → 通知权限在 NotificationScheduler 首次调度时按需请求, 无独立序

import Combine
import SwiftUI
import UIKit
import UserNotifications
import GRDB
import WidgetKit

@main
struct SleepyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environmentObject(appDelegate.rootViewModel)
        }
    }
}

// ← SleepyApp(Application): 全局依赖 + 通知调度 + 小组件刷新
class AppDelegate: NSObject, UIApplicationDelegate {
    let database: AppDatabase
    let repository: ScheduleRepository
    let notificationScheduler: NotificationScheduler
    let rootViewModel: AppRootViewModel
    // 节假日开关、区间、调休映射变化 → 刷小组件、手表快照与提醒
    private let holidayChangeRefresher = HolidayChangeRefresher()

    override init() {
        database = AppDatabase.getShared()
        // UI 测试种子钩子: -SLEEPY_UI_TEST_SEED 1 → 清库+注入确定性测试数据
        // (XCUITest 无法直接触 DB;真实建表/导课走 UI 流程另有专项测试)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SLEEPY_UI_TEST_SEED") {
            SleepyUITestSeeder.seed(database: AppDatabase.getShared())
        }
        #endif
        repository = ScheduleRepository(database)
        notificationScheduler = NotificationScheduler.shared
        rootViewModel = AppRootViewModel(repository: repository)
        // 2026-10-29 App Store 截图自动化钩子(headless 模拟器, simctl launch 传参):
        //   -SLEEPY_SHOT_TAB=today|manage|mine 切初始 tab;-SLEEPY_SHOT_VIEW_GRID 切网格视图。
        //   只影响启动初始屏, 不改变任何交互逻辑; 与 -SLEEPY_UI_TEST_SEED 同性质。
        let shotArgs = ProcessInfo.processInfo.arguments
        if let t = shotArgs.first(where: { $0.hasPrefix("-SLEEPY_SHOT_TAB=") }) {
            switch String(t.dropFirst("-SLEEPY_SHOT_TAB=".count)) {
            case "today": rootViewModel.currentTab = .today
            case "manage": rootViewModel.currentTab = .manage
            case "mine": rootViewModel.currentTab = .mine
            default: break
            }
        }
        if let v = shotArgs.first(where: { $0.hasPrefix("-SLEEPY_SHOT_VIEW=") }) {
            rootViewModel.scheduleViewMode = String(v.dropFirst("-SLEEPY_SHOT_VIEW=".count)) == "cards" ? .cards : .full
        }
        super.init()
        // ← onCreate: 通知调度器接 repo;数据变更 → 刷 widget + 重排通知
        notificationScheduler.repositoryProvider = { [weak self] in self?.repository }
        notificationScheduler.foregroundActivityIDs = {
            await MainActor.run {
                if #available(iOS 16.1, *) { return ClassDayActivityManager.notificationReplacements() }
                return []
            }
        }
        repository.onDataChangedHook = { [weak self] in
            guard let self = self else { return }
            WidgetCenter.shared.reloadAllTimelines()
            self.notificationScheduler.scheduleAll()
            Task { @MainActor in
                if #available(iOS 16.1, *) { ClassDayActivityManager.refresh() }
            }
            // ← 2026-10 watch 伴侶 App: 同一条 refresh 总线挂手表全量快照推送
            // (scheduleSync 只持 Coordinator 单例, [weak self] 模式與本 hook 其余行一致)
            WatchSyncCoordinator.shared.scheduleSync()
            // v1.0.62 B1: 資料變更 → 刷 course_colors 快照
            Task {
                await CourseHueStore.shared.refresh(
                    mode: AppPrefs.shared.getCourseColorMode(), dao: self.database.courseColorDao
                )
            }
        }
        WatchSyncCoordinator.shared.start()
        // ← 原版本 SleepyApp.onCreate: classDndScheduler 注入 (F128 issue#2)
        ClassDndScheduler.shared.configure(repositoryProvider: { [weak self] in self?.repository })
        ReminderRescheduler.shared.init_(debounceMs: 300) {
            NotificationScheduler.shared.scheduleAll()
            ClassDndScheduler.shared.reconcileReminderRules()
            await MainActor.run {
                if #available(iOS 16.1, *) { ClassDayActivityManager.refresh() }
            }
        }
        // ← 原版本 BootReceiver kt:808 冷启动无条件校准 (pref 关时 rebuildState 守卫 = 安全 no-op):
        ClassDndScheduler.shared.syncFromPrefs()
        // v1.0.62 B1: 冷启动刷 course_colors 快照
        Task {
            await CourseHueStore.shared.refresh(
                mode: AppPrefs.shared.getCourseColorMode(), dao: database.courseColorDao
            )
        }
        // ← 原版本 ProcessLifecycleOwner onStart observer (SleepyApp.kt:63-72; iOS app-wide
        //   此前没有 didBecomeActive 调度观察者 — 只有 ReminderScreen 的局部快照刷新):
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard self != nil else { return }
            // 原版本 侧此处 reconcileActiveFluidCloud(厂商 SDK 不可移植);
            // iOS 对应物 = ActivityKit 实况活动/灵动岛(v1.0.64 已实现, 能力上限见 SPEC 差异表#3)
            ReminderRescheduler.shared.request()
            ClassDndScheduler.shared.syncFromPrefs()
            // watch 伴侣 App: 回前台兜底重推 (离线期间 onDataChanged 攒的改动追平)
            WatchSyncCoordinator.shared.syncNow()
        }
        // Keep local triggers, widgets, and Live Activities aligned after device zone/clock changes.
        for name in [NSNotification.Name.NSSystemTimeZoneDidChange, UIApplication.significantTimeChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard self != nil else { return }
                WidgetCenter.shared.reloadAllTimelines()
                ReminderRescheduler.shared.request()
                ClassDndScheduler.shared.syncFromPrefs()
                if #available(iOS 16.1, *) { ClassDayActivityManager.refresh() }
                WatchSyncCoordinator.shared.syncNow()
            }
        }
    }

    // ← BGTaskScheduler 注册窗口在启动完成前 (F129 issue: 注册调用此前零调用方,
    //   submit 因未注册静默失败)。willFinishLaunching 早于 didFinishLaunching。
    func application(_ application: UIApplication,
                     willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationScheduler.registerDailyResyncTask()
        return true
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // ← onCreate: 首启刷新小组件(WidgetUpdater.notifyDataChanged)
        WidgetCenter.shared.reloadAllTimelines()
        // 到货重查/00:05 载体/摘要刷新的 delegate 此前从未注册 = 死接线 (F128/F129 issue6)。
        UNUserNotificationCenter.current().delegate = SleepyNotificationDelegate.shared
        // iOS 公开 CADisplayLink.preferredFrameRateRange，但 SwiftUI/CoreAnimation
        // 由系统按需调度，不保证 120Hz；本 App 不移植 Android 窗口固定高刷开关。
        return true
    }
}

/// A presentation belongs to the window, so replacing tab/rail layouts cannot dismiss it.
struct ScheduleShareRequest: Identifiable {
    let id = UUID()
    let table: TimeTableEntity
    let courses: [CourseEntity]
    let periodTable: PeriodTableEntity?
}

// ← AppRoot 状态机(overlay 导航 + 深链)
@MainActor
final class AppRootViewModel: ObservableObject {
    enum Tab: Hashable { case schedule, today, manage, mine }
    // Full pages use a native UINavigationController; route state owns each entry.
    enum OverlayScreen: String, Identifiable {
        case addCourse, allTables, editTable, theme, general, export, reminder, about, license
        // ← v1.0.60 新屏(原版本 SleepyNavHost push 路由的 overlay 等价物)
        case courseList              // CourseListScreen(我的页课程数卡入口)
        case periodTables            // PeriodTablesScreen(作息表管理, issue#40 §4.1)
        case periodEdit              // PeriodTableEditScreen(pendingNew 丢弃链见 handleBack)
        case periodHeaderSettings    // PeriodHeaderSettingsScreen(外观页 Section④ 节次表头入口)
        case scheduleDisplay         // ScheduleDisplayScreen(课表显示设置)
        // ← v1.0.62 B5: 每日议程页(通知点击/深链 sleepy://daily-agenda/<date> 落地;
        //   日期参数走 dailyAgendaDate, 不进 rawValue)
        case dailyAgenda             // DailyAgendaScreen(每日议程)
        // holiday 由 GeneralSettings 内部 sheet 呈现,不再出现在根 enum
        var id: String { rawValue }
    }

    /// Snapshot route arguments so a child page cannot overwrite its parent's editor.
    struct OverlayEntry: Identifiable {
        let id: UUID
        let screen: OverlayScreen
        let editingCourse: CourseEntity?
        let initialCourseSlot: CourseAddSlot?
        let addCourseTargetTableId: Int64?
        let editTableId: Int64?
        let pendingNewTableId: Int64?
        let previousDefaultTableId: Int64?
        let periodEditId: Int64?
        let pendingNewPeriodTableId: Int64?
        let dailyAgendaDate: Date?
    }

    @Published var currentTab: Tab = AppPrefs.shared.getStartView() == "today" ? .today : .schedule
    @Published var isTodayHome: Bool = AppPrefs.shared.getStartView() == "today"
    var homeTab: Tab { isTodayHome ? .today : .schedule }
    @Published var importRequested = false
    @Published private(set) var requestedImportTargetTableId: Int64? = nil

    /// Import is a presentation request, independent of whether Manage is already visible.
    func requestImport() {
        currentTab = .manage
        requestedImportTargetTableId = nil
        importRequested = true
    }

    func requestAddCourses(targetTableId: Int64) {
        guard targetTableId > 0 else { return }
        currentTab = .manage
        requestedImportTargetTableId = targetTableId
        importRequested = true
    }

    func openManualAddCourse(targetTableId: Int64) {
        guard targetTableId > 0 else { return }
        navigator.openAddCourse()
        addCourseTargetTableId = targetTableId
    }
    @Published var shareRequest: ScheduleShareRequest? = nil
    @Published var courseDetailRequest: ScheduleCourseDetailRequest? = nil
    @Published var floatingOccurrenceRequest: ScheduleFloatingOccurrenceRequest? = nil
    @Published var addCourseTargetTableId: Int64? = nil
    @Published private(set) var overlayNavigationRevision: UInt64 = 0
    private let overlayDismissalState = OverlayDismissalState()
    @Published var overlayScreen: OverlayScreen? = nil {
        didSet {
            recordOverlayNavigation()
            if overlayScreen != oldValue { overlayEntryID = UUID() }
            if overlayScreen == nil { overlayParents.removeAll() }
            if overlayScreen != .addCourse {
                initialCourseSlot = nil
                addCourseTargetTableId = nil
            }
        }
    }
    /// 根浮层里课程编辑页的未保存状态。
    let courseEditorLeaveGuard = CourseEditorLeaveGuard()
    private var overlayEntryID = UUID()
    private var overlayParents: [OverlayEntry] = []

    var overlayNavigationEntries: [OverlayEntry] {
        guard let screen = overlayScreen ?? (editingCourse == nil ? nil : .addCourse) else { return [] }
        return overlayParents + [overlayEntry(screen)]
    }

    private func overlayEntry(_ screen: OverlayScreen) -> OverlayEntry {
        OverlayEntry(id: overlayEntryID, screen: screen,
                     editingCourse: editingCourse, initialCourseSlot: initialCourseSlot,
                     addCourseTargetTableId: addCourseTargetTableId,
                     editTableId: editTableId, pendingNewTableId: pendingNewTableId,
                     previousDefaultTableId: previousDefaultTableId,
                     periodEditId: periodEditId, pendingNewPeriodTableId: pendingNewPeriodTableId,
                     dailyAgendaDate: dailyAgendaDate)
    }
    @Published var editingCourse: CourseEntity? = nil {
        didSet {
            recordOverlayNavigation()
            addCourseTargetTableId = nil
            if editingCourse != nil { initialCourseSlot = nil }
        }
    }
    @Published var initialCourseSlot: CourseAddSlot? = nil
    // ← 原版本 b96c865b: 课表视图模式(周/网格)会话级真值, 与 currentTab 同级 —
    // tab 切换/overlay 都会整页移除 ScheduleScreen, 状态必须提层才存活; 初始化读启动默认
    @Published var scheduleViewMode: ViewMode = AppPrefs.shared.getStartView() == "full" ? .full : .cards
    // ← rememberSaveable 导航参数(旋转恢复语义 — iOS 状态默认保留)
    @Published var editTableId: Int64? = nil
    // ← v1.0.60 作息表编辑路由参数(镜像 EditTable 的 pendingNew 丢弃链)
    @Published var periodEditId: Int64? = nil
    @Published var pendingNewPeriodTableId: Int64? = nil
    @Published var pendingNewTableId: Int64? = nil
    @Published var previousDefaultTableId: Int64? = nil
    // ← v1.0.62 B5: 议程页路由参数(通知点击/深链共用; openDailyAgenda 单一入口)
    @Published var dailyAgendaDate: Date? = nil
    // 语言切换重建 token(← Activity.recreate): L10n.didChange → 递增 → AppRoot 全树重建
    @Published var languageReload = 0
    // ★ v1.0.45 底栏 dock 样式: false=贴底, true=悬浮药丸
    //   ← 原版本 v1.0.45 b0f8280;状态由 AppPrefs 持有, 监听 .didChange 自动反向同步
    // ★ 2026-10-26 两项制(Kerry 定): 初值走 NavStyleResolver(未写入=缺省悬浮)
    @Published var navFloating: Bool = NavStyleResolver.effectiveFloating()
    // ★ 渲染模式快照(native/floating/docked 三态) — tabs 分流真源;
    //   navFloating 仅表达"悬浮语义"(原生=内容直通屏底+底部余量), 形态分流看这里。
    @Published var navMode: NavBarRenderMode = NavStyleResolver.effectiveMode()
    // ← 原版本 MainActivity.kt:342-351 RightHalfContent: importDraftRepository.observeAll()
    //   经 JwImportDraftCodec 映射成 UI 行模型; iOS getAll() 是同步等价(无 Flow)
    @Published var importDrafts: [ImportDraftRowModel] = []
    // ← 原版本 JwImportActivity.EXTRA_DRAFT_ID: 管理页「恢复草稿」置位,
    //   AppRoot 消费后带进 JwImportFlow(incomingDraftId:) 并清零
    @Published var pendingDraftId: String? = nil

    private var langObserver: NSObjectProtocol?
    private var prefsObserver: NSObjectProtocol?

    let scheduleViewModel: ScheduleViewModel
    private let repository: ScheduleRepository
    private let draftRepository = ImportDraftRepository(AppDatabase.getShared())
    // ← 原版本 MainActivity.kt:261 `rememberSleepyNavigator()`: 门面唯一实例。
    //   iOS 无 composition 生命周期, 挂在 VM 上 = 与 AppRoot 同寿(VM 由 AppDelegate
    //   永久持有, 与本懒加载实例互为 app-scoped 常驻对象, 不构成新增泄漏)。
    //   AppRoot 全部导航意图经它下发(push → vm.navigate 单一真源), 否则门面零消费方
    //   = F071 审计项 1 未闭环。
    lazy var navigator: SleepyNavigator = SleepyNavigator(viewModel: self)

    init(repository: ScheduleRepository) {
        self.repository = repository
        scheduleViewModel = ScheduleViewModel(
            repo: repository,
            onWidgetsNeedReload: { WidgetCenter.shared.reloadAllTimelines() })
        langObserver = NotificationCenter.default.addObserver(
            forName: L10n.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.languageReload += 1
        }
        // ★ v1.0.45: 用户在设置页改 nav dock 偏好 → AppPrefs 写盘 → UserDefaults 发 .didChange →
        //   这里刷新 navFloating → PillNavigationBar 下一帧切 dockStyle 重建。
        prefsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main
        ) { [weak self] _ in
            // 2026-10-26 两项制: 生效值统一经 NavStyleResolver — 设置页写 prefs
            // (贴底/悬浮)后这里即重判; 悬浮档内部自动适配(原生可用→native,
            // 否则→自绘 floating 兜底)。
            self?.refreshNavMode()
        }
    }

    deinit {
        if let langObserver { NotificationCenter.default.removeObserver(langObserver) }
        if let prefsObserver { NotificationCenter.default.removeObserver(prefsObserver) }
    }

    /// 实时窗口尺寸上报(AppRoot background GeometryReader → preference)。
    /// rail 双栏判定首选此值(宽≥600pt 且 宽≥高): 旋转/Split View/Stage Manager
    /// 缩放皆即时覆盖; keyWindow 兜底只在冷启早期(回调未达)时保守按手机形态。
    /// ← 原版本 PR#235 口径: 横屏判定用逐帧真实几何, 不用 orientation 枚举。
    private(set) var windowSize: CGSize? = nil

    func updateWindowSize(_ size: CGSize) {
        // 0 = PreferenceKey 初值/零 frame(极早期布局), 不参与判定(回退 keyWindow 兜底)
        guard size.width > 0, size.height > 0, windowSize != size else { return }
        windowSize = size
        refreshNavMode()
    }

    /// 底栏形态重判单一入口 — prefs 变更(设置页/清盘)、scenePhase.active
    /// (冷启兜底)与窗口尺寸变更都汇到这里;navMode 与 navFloating 同步,永不各说各话。
    /// floating 语义统一走 NavStyleResolver.floating(for:) — rail 水平占位、
    /// 底部零遮挡归 false(不能用 mode != .docked, 会把 rail 误判成悬浮)。
    func refreshNavMode() {
        let mode = NavStyleResolver.effectiveMode(windowSize: windowSize)
        let floating = NavStyleResolver.floating(for: mode)
        if navMode != mode { navMode = mode }
        if navFloating != floating { navFloating = floating }
        let todayHome = AppPrefs.shared.getStartView() == "today"
        if isTodayHome != todayHome { isTodayHome = todayHome }
    }

    private func recordOverlayNavigation() {
        // Invalidate synchronously, before SwiftUI observes the new route.
        overlayDismissalState.navigationChanged()
        overlayNavigationRevision &+= 1
    }

    func beginOverlayDismissal() -> OverlayDismissalState.Ticket {
        overlayDismissalState.beginDismissal()
    }

    func completeOverlayDismissal(_ ticket: OverlayDismissalState.Ticket, then: () -> Void) {
        overlayDismissalState.completeDismissal(ticket, then: then)
    }

    /// Keep the source page for child routes, matching Android's push/pop.
    func pushOverlay(_ screen: OverlayScreen) {
        guard overlayScreen != screen else { return }
        if let parent = overlayScreen { overlayParents.append(overlayEntry(parent)) }
        overlayScreen = screen
    }

    private func popOverlay() {
        let parent = overlayParents.popLast()
        overlayScreen = parent?.screen
        guard let parent else { return }
        overlayEntryID = parent.id
        switch parent.screen {
        case .addCourse:
            editingCourse = parent.editingCourse
            initialCourseSlot = parent.initialCourseSlot
            addCourseTargetTableId = parent.addCourseTargetTableId
        case .editTable:
            editTableId = parent.editTableId
            pendingNewTableId = parent.pendingNewTableId
            previousDefaultTableId = parent.previousDefaultTableId
        case .periodEdit:
            periodEditId = parent.periodEditId
            pendingNewPeriodTableId = parent.pendingNewPeriodTableId
        case .dailyAgenda:
            dailyAgendaDate = parent.dailyAgendaDate
        default:
            break
        }
    }

    // ← BackHandler: overlay 返回(pendingNewTable 丢弃链)
    func handleBack() {
        let screen = overlayScreen ?? (editingCourse == nil ? nil : .addCourse)
        switch screen {
        case .editTable:
            if let discardId = pendingNewTableId {
                scheduleViewModel.discardNewTable(discardId, fallbackId: previousDefaultTableId)
            }
            pendingNewTableId = nil
            previousDefaultTableId = nil
            editTableId = nil
        case .periodEdit:
            if let discardId = pendingNewPeriodTableId {
                scheduleViewModel.discardNewPeriodTable(id: discardId)
            }
            pendingNewPeriodTableId = nil
            periodEditId = nil
        case .addCourse:
            courseEditorLeaveGuard.reset()
            editingCourse = nil
            initialCourseSlot = nil
            addCourseTargetTableId = nil
        default:
            break
        }
        popOverlay()
    }

    // ← v1.0.60: 新建作息表 → 立即进编辑(编辑页按"未保存新表"处理,
    //   返回时 handleBack 丢弃残留行) ← 原版本 createPeriodTableAndEdit
    func createPeriodTableThenEdit() {
        let newId = scheduleViewModel.insertPeriodTable(name: L10n.t("period_table_new"))
        if newId > 0 {
            pendingNewPeriodTableId = newId
            periodEditId = newId
            pushOverlay(.periodEdit)
        }
    }

    func finishPeriodTableSave() {
        pendingNewPeriodTableId = nil
        periodEditId = nil
        popOverlay()
    }

    func finishTableSave() {
        editTableId = nil
        pendingNewTableId = nil
        previousDefaultTableId = nil
        popOverlay()
    }

    // ← 新建空表(AllTables / Management 共用)
    func createNewTableThenEdit() {
        let previousId = scheduleViewModel.state.currentTable?.id
        // The editor resolves the explicit new ID from the synchronously inserted
        // table list. Creating a draft must preserve the current schedule.
        let newId = scheduleViewModel.createEmptyTable(commitSelection: false)
        guard newId > 0 else { return }
        previousDefaultTableId = previousId
        pendingNewTableId = newId
        editTableId = newId

        pushOverlay(.editTable)
    }

    // ← 深链: sleepy://course/<id>
    @discardableResult
    func handleDeepLinkCourse(_ id: Int64) -> Bool {
        guard let course = try? repository.getCourse(id) else { return false }
        leaveCourseEditor { [weak self] in
            guard let self else { return }
            // Use the existing discard path before replacing the route. Otherwise
            // Back from this course could discard a previous unsaved table instead.
            while self.overlayScreen != nil || self.editingCourse != nil { self.handleBack() }
            self.navigator.session.beginEditCourse(course)
            self.navigator.openAddCourse(courseId: course.id, editing: true)
        }
        return true
    }

    // ← v1.0.62 B5: 议程页单一打开入口 (通知点击 + 深链共用)。
    //   日期经 DailyAgendaRoute 严格解析后在此落位; 重复打开同日不重触发转场。
    func openDailyAgenda(_ date: Date) {
        if overlayScreen == .dailyAgenda && dailyAgendaDate == date { return }
        leaveCourseEditor { [weak self] in
            guard let self else { return }
            while self.overlayScreen != nil || self.editingCourse != nil { self.handleBack() }
            self.dailyAgendaDate = date
            self.overlayScreen = .dailyAgenda
        }
    }

    /// 深链要关掉课程编辑页时, 有未保存内容先交给编辑页确认, 确认后再跳转。
    private func leaveCourseEditor(then action: @escaping () -> Void) {
        guard courseEditorLeaveGuard.isDirty,
              overlayNavigationEntries.contains(where: { $0.screen == .addCourse }) else {
            action()
            return
        }
        // 编辑页上面盖着别的页面时先退回到编辑页, 确认框才看得见。
        while overlayNavigationEntries.last?.screen != .addCourse { handleBack() }
        courseEditorLeaveGuard.pendingLeave = action
    }

    // ← 原版本 MainActivity.kt:342-351 (observeAll + JwImportDraftCodec 映射)。
    //   getAll() = observeAll() 的同步等价; 解码失败的行直接跳过(原 mapNotNull 同义)。
    func refreshDrafts() {
        let entities = (try? draftRepository.getAll()) ?? []
        importDrafts = entities.compactMap { entity in
            guard let snapshot = JwImportDraftCodec.fromJson(entity.payloadJson) else { return nil }
            return ImportDraftRowModel(
                id: entity.id,
                name: snapshot.tableName.isEmpty ? snapshot.school.name : snapshot.tableName,
                details: L10n.format("export_course_count", snapshot.courses.count))
        }
    }

    // ← 原 onRestoreDraft = startActivity(JwImportActivity + EXTRA_DRAFT_ID) (MainActivity.kt:359)
    func restoreImportDraft(_ id: String) {
        pendingDraftId = id
    }

    // ← 原 onDeleteDraft = importDraftRepository.delete(id) (MainActivity.kt:362)
    func deleteDraft(_ id: String) {
        try? draftRepository.delete(id)
        refreshDrafts()
    }
}

// ← AppRoot composable
struct AppRoot: View {
    @EnvironmentObject var root: AppRootViewModel
    @Environment(\.colorScheme) private var systemScheme
    // ← themeMode/手动切主题联动
    @State private var themeMode: String = AppPrefs.shared.getThemeMode()
    @State private var themeKey: String = AppPrefs.shared.getThemeKey()
    // ← MainActivity.kt:171 CustomThemeStore.changes() 订阅: 同 id 就地改自定义主题时
    //   themeKey 不变, 只有这份文档串变化能让 SleepyThemeProvider 重跑并回读 getById。
    @State private var customThemesJson: String = ""
    // 每个窗口独立采样；冷启不借用其他窗口的缓存冒充当前信号。
    @State private var systemColorSnapshot: SystemColorSnapshot = .fallback(.noWindow)
    // ★ 底栏形态冷启兜底刷新: 自适应只在"未显式设置"路径生效, 而该判定依赖
    //   keyWindow.safeAreaInsets — 冷启极早窗口未就绪时 resolver 保守按悬浮。
    //   回前台(active)必然有窗口 → 重判一次纠偏(悬浮↔贴底切换仅非全面屏设备可见)。
    @Environment(\.scenePhase) private var scenePhase
    @State private var importPresentation = ImportPresentationState()
    @State private var requestedExternalImportDeliveryID: UUID?
    @SleepyNavigationState private var showImportSheet = false
    @State private var importTargetTableId: Int64? = nil
    @State private var importInitialText: String?
    @State private var externalImportError: String?
    @State private var writeFailureMessage: String?
    @State private var jwImportActive = false
    // 直接/外部草稿入口独立呈现，不伪造导入方式页作为返回目标。
    @State private var jwReturn = JwImportReturnState(origin: .direct)
    // ← 原版本 EXTRA_DRAFT_ID 入参: 恢复草稿时带进 JwImportFlow(普通导入为 nil)
    @State private var jwIncomingDraftId: String? = nil
    // ← issue#39: 流程内 activeImport 为真时封掉 sheet 下滑关闭, 否则绕过退出确认静默丢进度
    @State private var jwActiveImport = false

    var body: some View {
        // The native navigation host retains the tab root and each pushed page.
        mainContent
        .background(WindowGeometryProbe(onChange: { root.updateWindowSize($0) }))
        .sleepySnackbar($writeFailureMessage, identifier: "write_failure_snackbar", bottomPadding: 80)
        .onReceive(root.scheduleViewModel.writeFailures) { writeFailureMessage = $0 }
        // 挂在主题 modifier 内侧, 弹窗才能拿到当前配色与界面风格。
        .centeredDialog(isPresented: Binding(
            get: { externalImportError != nil },
            set: { if !$0 { externalImportError = nil } }
        )) {
            ImportErrorDialog(message: externalImportError ?? "", onDismiss: { externalImportError = nil })
        }
        // ← Activity.recreate(): 语言切换 → L10n.didChange → languageReload+1 → 全树重建
        .id(root.languageReload)
        .modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                      customThemeVersion: customThemesJson))
        .environment(\.systemColorSnapshot, systemColorSnapshot)
        // 此 background 在主题 tint 外，probe 只读所属 window。
        .background(SystemColorProbe(snapshot: $systemColorSnapshot).frame(width: 0, height: 0))
        .preferredColorScheme(schemeOverride)
        // ← MainActivity.kt:171: 自定义主题文档变更 = 独立失效信号(同 id 就地编辑时
        //   themeKey 不变), 订阅后回写 token → provider 重跑 → 重读 CustomThemeStore.getById
        .onReceive(CustomThemeStore.changes()) { customThemesJson = $0 }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        // ★ Xcode14/iOS16.4 模拟器: XCUIApplication.open(_:) 丢 URL(只 launch 不投递,
        //   SpringBoard 收不到 with-url 请求)→ UI 测试改由 app 内自触发
        //   UIApplication.open 走真实系统路由。真实用户路径 onOpenURL 不变。
        .onAppear {
            if let raw = ProcessInfo.processInfo.environment["SLEEPY_UI_TEST_OPENURL"],
               let url = URL(string: raw) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    UIApplication.shared.open(url)
                }
            }
            // ← SleepyApp.onCreate: 预加载当年+明年节假日数据(磁盘/网络)
            Task { await HolidayManager.preload() }
            // ← 原版本 observeAll() 常驻订阅的等价: 进入即读一次草稿列表
            root.refreshDrafts()
            requestPendingExternalImport()
            drainExternalImportFailure()
            presentRequestedDraft()
            presentRequestedImport()
            // 冷启兜底: onAppear 时窗口已就位, 重判一次(inset 判定不再可能 nil)
            root.refreshNavMode()
            // ← v1.0.62 B5: 冷启兜底 — 通知点击拉起 app 时 delegate 先落 pending,
            //   热路径广播可能早于 AppRoot 挂载而无人订阅, onAppear 在此统一消费。
            drainPendingAgendaDate(PendingAgendaDate.value)
        }
        // ★ 回前台重判底栏形态(仅"未显式设置"自适应路径有意义; 显式选择时
        //   resolver 设置优先, 重判结果不变)。
        .onChange(of: scenePhase) { phase in
            if #available(iOS 16.1, *), phase != .active { ClassDayActivityManager.suspend() }
            if phase == .active {
                root.refreshNavMode()
                // Widget 检测：App 进入前台时检查是否有已添加的 Widget
                WidgetCenter.shared.getCurrentConfigurations { result in
                    if case .success(let widgets) = result, !widgets.isEmpty {
                        AchievementTracker.shared.checkWidgetAdd()
                    }
                }
            }
        }
        // ← v1.0.62 B5: 通知点击 → 议程页 (delegate didReceive 广播; 冷启竞态由
        //   pendingAgendaDateRaw 兜底, 下方 onAppear 消费)。日期经严格解析, 非法丢弃。
        .onReceive(NotificationCenter.default.publisher(
            for: SleepyNotificationDelegate.agendaOpenNotification)) { note in
            let raw = note.userInfo?[NotificationScheduler.KEY_USERINFO_AGENDA_DATE] as? String
            drainPendingAgendaDate(raw)
        }
        // pendingImportText → 自动切 Manage + 弹导入(← LaunchedEffect(pendingImportText))
        .onReceive(NotificationCenter.default.publisher(for: PendingImportText.changedNotification)
            .receive(on: RunLoop.main)) { _ in
            requestPendingExternalImport()
        }
        .onReceive(NotificationCenter.default.publisher(for: ImportReceiverActivity.failureNotification)
            .receive(on: RunLoop.main)) { _ in
            drainExternalImportFailure()
        }
        .onChange(of: root.importRequested) { requested in
            if requested { presentRequestedImport() }
        }
        .sheet(item: $root.shareRequest) { request in
            ShareScheduleSheet(table: request.table, courses: request.courses, periodTable: request.periodTable,
                               onDismiss: { root.shareRequest = nil })
                .modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                              customThemeVersion: customThemesJson))
                .environment(\.systemColorSnapshot, systemColorSnapshot)
                .preferredColorScheme(schemeOverride)
        }
        .sheet(item: $root.courseDetailRequest) { request in
            CourseDetailSheet(
                course: request.course,
                timeString: request.course.nodeString(),
                allCourses: request.allCourses,
                onEdit: { course in
                    root.courseDetailRequest = nil
                    let stored = root.scheduleViewModel.state.courses.first { $0.id == course.id } ?? course
                    root.navigator.session.beginEditCourse(stored)
                    root.navigator.openAddCourse(courseId: stored.id, editing: true)
                },
                timeJson: request.table?.timeJson,
                displayDate: request.displayDate,
                occurrenceTable: request.table,
                occurrenceRepository: root.scheduleViewModel.occurrenceRepository,
                onOccurrenceSaved: {
                    root.courseDetailRequest = nil
                    root.scheduleViewModel.occurrenceSaved()
                })
                .modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                              customThemeVersion: customThemesJson))
                .environment(\.systemColorSnapshot, systemColorSnapshot)
                .preferredColorScheme(schemeOverride)
        }
        .sheet(item: $root.floatingOccurrenceRequest) { request in
            CourseOccurrenceEditor(
                occurrence: request.occurrence,
                table: request.table,
                repository: root.scheduleViewModel.occurrenceRepository,
                onSaved: {
                    root.floatingOccurrenceRequest = nil
                    root.scheduleViewModel.occurrenceSaved()
                },
                onDismiss: { root.floatingOccurrenceRequest = nil },
                startInEdit: request.startInEdit,
                startWithDelete: request.startWithDelete)
                .modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                              customThemeVersion: customThemesJson))
                .environment(\.systemColorSnapshot, systemColorSnapshot)
                .preferredColorScheme(schemeOverride)
        }
        // 待恢复草稿 → 带进 JwImportFlow 入参并消费清零(← EXTRA_DRAFT_ID 一次性语义)
        .onChange(of: root.pendingDraftId) { _ in presentRequestedDraft() }
        .sheet(isPresented: $jwImportActive, onDismiss: {
            // 下滑关闭与流程内关闭两条路径都收敛到这里: 选校状态重置、入参带完即清、草稿列表随流程结束刷新
            SchoolSelectStateStore.shared.resetForNewEntry()
            jwIncomingDraftId = nil
            jwActiveImport = false
            _ = jwReturn.didDismiss()
            root.refreshDrafts()
            importPresentation.didDismiss(.jw)
            drainRequestedImportsAfterDismissal()
        }) {
            JwImportFlow(onFinish: { outcome in
                jwReturn.record(outcome)
                jwImportActive = false
            }, incomingDraftId: jwIncomingDraftId,
               onActiveImportChanged: { jwActiveImport = $0 })
            // Sheet 是独立 presentation tree；显式注入主题，避免自定义颜色环境回落到 lightScheme。
            .modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                          customThemeVersion: customThemesJson))
            .environment(\.systemColorSnapshot, systemColorSnapshot)
            .preferredColorScheme(schemeOverride)
            // ← issue#39: 教务流程进行中禁止下滑关闭(绕过退出确认 = 静默丢进度)
            .interactiveDismissDisabled(jwActiveImport)
            .sheetDragIndicator(.visible)
        }
    }

    private func drainExternalImportFailure() {
        if let message = ImportReceiverActivity.takeFailure() { externalImportError = message }
    }

    private func requestPendingExternalImport() {
        guard let text = PendingImportText.value,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let deliveryID = PendingImportText.deliveryID,
              requestedExternalImportDeliveryID != deliveryID else { return }
        requestedExternalImportDeliveryID = deliveryID
        root.requestImport()
    }

    private func presentRequestedImport() {
        guard root.importRequested, importPresentation.begin(.methods) else { return }
        importTargetTableId = root.requestedImportTargetTableId
        importInitialText = importTargetTableId == nil ? PendingImportText.take() : nil
        showImportSheet = true
        root.importRequested = false
    }

    private func presentRequestedDraft() {
        guard let id = root.pendingDraftId, importPresentation.begin(.jw) else { return }
        jwIncomingDraftId = id
        root.pendingDraftId = nil
        jwImportActive = true
    }

    private func drainRequestedImportsAfterDismissal() {
        // Keep the current identity through UIKit's dismissal animation; a queued
        // document or draft starts only after its previous sheet has gone away.
        DispatchQueue.main.async {
            presentRequestedDraft()
            presentRequestedImport()
        }
    }

    private func importDidFinish() {
        // The active sheet consumes its payload on appearance. A remaining value
        // belongs to a later delivery and must survive this import's completion.
        WidgetCenter.shared.reloadAllTimelines()
        ReminderRescheduler.shared.request()
        WatchSyncCoordinator.shared.scheduleSync()
    }

    // ← AppPrefs.isDarkMode(context, systemDark)
    private var isDark: Bool {
        AppPrefs.shared.isDarkMode(isSystemDark: systemScheme == .dark)
    }

    // ← 原版本 isSystemInDarkTheme() 真跟随: system 模式传 nil(不强制覆盖)。
    //   preferredColorScheme 非 nil 会把 @Environment(\.colorScheme) 锁成被覆盖的值,
    //   导致控制中心切换深浅色时 app 永远不跟 → "跟随系统"是假的。nil = 原生跟随。
    private var schemeOverride: ColorScheme? {
        themeMode == AppPrefs.THEME_MODE_SYSTEM ? nil : (isDark ? .dark : .light)
    }

    private var importableTabs: some View {
        tabs
        .sleepyNavigationPage(isPresented: $showImportSheet, changes: _showImportSheet.changes, onDismiss: {
            importTargetTableId = nil
            importInitialText = nil
            importPresentation.didDismiss(.methods)
            drainRequestedImportsAfterDismissal()
        }, canvas: {
            OverlayCanvasBackground().ignoresSafeArea()
                .themedOverlay(isDark: isDark, themeKey: themeKey,
                               schemeOverride: schemeOverride, customThemeVersion: customThemesJson)
        }) {
            let targetTableId = importTargetTableId
            ImportSheet(viewModel: root.scheduleViewModel,
                        onDismiss: { showImportSheet = false },
                        onImported: importDidFinish,
                        drafts: root.importDrafts,
                        onDeleteDraft: { root.deleteDraft($0) },
                        onJwDismissed: { root.refreshDrafts() },
                        canCreateNewTable: true,
                        targetTableId: targetTableId,
                        initialImportText: importInitialText,
                        onManualCourseSaved: { root.currentTab = root.homeTab })
                .id(targetTableId)
                .modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                              customThemeVersion: customThemesJson))
                .environment(\.systemColorSnapshot, systemColorSnapshot)
                .preferredColorScheme(schemeOverride)
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        importableTabs
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .modifier(PresentOverlay(
                isDark: isDark,
                themeKey: themeKey,
                customThemeVersion: customThemesJson,
                entries: root.overlayNavigationEntries,
                onPopEntry: { id in
                    guard root.overlayNavigationEntries.last?.id == id else { return }
                    root.handleBack()
                },
                onSavedPeriod: { root.finishPeriodTableSave() },
                onOpenPeriodEdit: { periodId, isNew in
                    root.navigator.openPeriodEdit(periodId: periodId, isNew: isNew)
                },
                scheduleViewModel: root.scheduleViewModel,
                courseEditorLeaveGuard: root.courseEditorLeaveGuard,
                themeMode: themeMode,
                onDismiss: { root.handleBack() },
                onBack: { root.handleBack() },
                onSavedAdd: {
                    root.handleBack()
                    root.currentTab = root.homeTab
                },
                onSavedTable: {
                    root.finishTableSave()
                },
                onDeletedTable: {
                    root.finishTableSave()
                    root.currentTab = root.homeTab
                },
                onCreateNewTable: { root.createNewTableThenEdit() },
                onOpenEditTable: { tableId in
                    root.navigator.openEditTable(tableId: tableId)
                },
                onThemeModeChange: { mode in
                    themeMode = mode
                    themeKey = AppPrefs.shared.getThemeKey()
                },
                // ← 原版本 themeKeyFlow.collectAsState: 选主题色即时下发全树,
                //   不再等重进页面/重启(AppRoot.themeKey 是一次性 @State,必须回写)
                onThemeKeyChange: {
                    themeKey = AppPrefs.shared.getThemeKey()
                },
                onOpenLicense: { root.navigator.openLicense() },
                onOpenPeriodHeaderSettings: { root.navigator.openPeriodHeaderSettings() }))
    }

    // ← Scaffold + PillNavigationBar + 4 Tab
    // ★ 2026-10-26 两项制三态分流(NavStyleResolver 单一真源):
    //   - native:   悬浮档 + iOS 26+ 原生可用 → 系统 TabView(Liquid Glass 原生悬浮玻璃)
    //   - floating: ZStack(alignment: .bottom) + content fillMaxSize 直通屏底 +
    //              bar 作为 overlay 浮在底部 12pt 上(背景延续,无空缺)。
    //              ← 原版本 ff66ddd "dock 模式弃 Scaffold bottomBar 占位, Box overlay
    //                Align.BottomCenter 叠加; 内容 fillMaxSize 直通屏幕底" 1:1。
    //   - docked:  VStack(content + bar) → bar 贴底 76pt 占用下方(非全面屏/Home 键设备)
    //   floating/docked = 自绘二态(用户显式选择或 iOS<26); scroll padding 补偿
    //   floatingScrollBottomPadding(FAB 式滚动余量, 原版本 LocalNavExtraBottomPadding 同位)。
    private var tabs: some View {
        Group {
            switch root.navMode {
            case .native:
                nativeTabs
            case .floating:
                floatingTabs
            case .docked:
                dockedTabs
            case .rail:
                railTabs
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TabsCanvasBackground().ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    // ★ rail 模式(iPad 横屏/分屏宽侧 ≥600pt 且横屏几何): Row{侧栏, 双栏内容} —
    //   ← 原版本 SleepyNavHost issue#45 ③ PR#114 master-detail 终态:
    //   Row{ NavigationRail(3 槽跑道胶囊), Row(padding h16/v12, spacedBy 16){
    //     左 50% ScheduleScreen 永久固定(surfaceContainerLow 16 圆角卡),
    //     12dp 暗色沟槽(background 色),
    //     右 50% AnimatedContent(200ms 淡切) Today/Manage/Mine(同款卡) } }
    //   导航仍是 root.currentTab 单点真值(切 tab 不换容器, 与 原版本 同);
    //   宽屏下 currentTab=.schedule(Compact 缺省)派生右半=.today(← 原实现
    //   effectiveRightTab 同款), rail 点击只设 today/manage/mine。
    //   宽度通道: background GeometryReader 零布局侵入, .global 系分屏/Stage
    //   Manager 缩放后的实际窗口尺寸; 变更即回灌 refreshNavMode 重判。
    private var railTabs: some View {
        GeometryReader { geometry in
            railContent(sideBySide: NavStyleResolver.usesSideBySidePanes(windowSize: geometry.size))
        }
    }

    private func railContent(sideBySide: Bool) -> some View {
        HStack(spacing: 0) {
            NavigationRailBar(rightTabs: sideBySide ? tabletRailItems : navItems,
                              selectedTab: sideBySide ? tabletRightTab : root.currentTab,
                              motionSelectedTab: root.currentTab,
                              scheduleIcon: "calendar", scheduleIsPinned: sideBySide)
                .ignoresSafeArea(edges: .bottom)
            // ← 原版本 内容 Row: padding(horizontal=16, vertical=12) +
            //   spacedBy(16){ 左卡; Box(width=12, background 沟槽); 右卡 }
            //   → 两卡之间总间隔 = 16 + 12(沟槽盒) + 16 = 44dp, 沟槽盒 background
            //   色整高(卡片同高, 含卡上下缘)。iOS HStack(spacing:16) + 12pt 盒逐字复刻。
            HStack(spacing: 16) {
                if sideBySide {
                    tabletPaneCard(content: tabletSchedulePane)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ThemeRoleFill(role: \.background)
                        .frame(width: 12)
                    tabletPaneCard(content: tabletRightPane)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    tabletPaneCard(content: tabContent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    /// 双栏派生右半 tab(effectiveRightTab: currentTab==Schedule → Today)。
    private var tabletRightTab: AppRootViewModel.Tab {
        root.currentTab == .schedule ? .today : root.currentTab
    }

    /// rail 三项数据(today/manage/mine 固定槽位, ← 原 rail 无 Schedule 独立项)。
    private var tabletRailItems: [PillNavItemData] {
        [
            PillNavItemData(id: "today", icon: "doc.on.doc",
                            label: L10n.format("tab_today"),
                            selected: tabletRightTab == .today) { root.currentTab = .today },
            PillNavItemData(id: "manage", icon: "gearshape",
                            label: L10n.format("tab_manage"),
                            selected: tabletRightTab == .manage) { root.currentTab = .manage },
            PillNavItemData(id: "mine", icon: "person",
                            label: L10n.format("tab_mine"),
                            selected: tabletRightTab == .mine) { root.currentTab = .mine },
        ]
    }

    /// 左半课表 pane — ← 原 tablet 分支 ScheduleScreen 直构(非 MainTabs 的
    /// Tab.Schedule 包装): onGoImport = 切 Manage + 新建课表流(iOS 无 AddTable 路由,
    /// createNewTableThenEdit = MainActivity 等价封装, SleepyApp:690 同款映射)。
    private var tabletSchedulePane: some View {
        ScheduleScreen(
            viewModel: root.scheduleViewModel,
            viewMode: $root.scheduleViewMode,
            onGoImport: {
                root.requestImport()
            },
            onShareRequested: { table, courses, period in
                root.shareRequest = ScheduleShareRequest(table: table, courses: courses, periodTable: period)
            },
            onCourseDetailRequested: { root.courseDetailRequest = $0 },
            courseDetailPresented: root.courseDetailRequest != nil,
            onFloatingOccurrenceRequested: { root.floatingOccurrenceRequest = $0 },
            floatingOccurrencePresented: root.floatingOccurrenceRequest != nil,
            onManualAdd: { root.navigator.openAddCourse() },
            onCreateTable: { root.createNewTableThenEdit() },
            onEditCourse: { course in
                root.navigator.session.beginEditCourse(course)
                root.navigator.openAddCourse(courseId: course.id, editing: true)
            },
            onAddAt: { tableId, week, day, node, step in
                _ = root.navigator.openAddCourseAt(tableId: tableId, week: week, day: day, node: node, step: step)
            })
    }

    /// 右半 pane — ← 原版本 RightHalfContent(AnimatedContent 200ms 淡切):
    /// Today 用 compact 变体(← CompactTodayPane: 无背景/竖排紧凑/无底部药丸余量),
    /// Manage/Mine 复用手机版原样(与 原版本 右半直构 ManagementPage/MineScreen 同)。
    @ViewBuilder
    private var tabletRightPane: some View {
        SleepyNavigationContent(selection: tabletRightTab) { tab in
            switch tab {
            case .today:
                TodayScreen(viewModel: root.scheduleViewModel,
                            compact: true,
                            onEditCourse: { course in
                                root.navigator.session.beginEditCourse(course)
                                root.navigator.openAddCourse(courseId: course.id, editing: true)
                            })
            case .manage:
                managementPage
            default:
                screen(for: tab)
            }
        }
    }

    /// 双栏面板卡(Box.clip(RoundedCornerShape(16.dp))
    ///   .background(colors.surfaceContainerLow))
    private func tabletPaneCard<Content: View>(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ThemeRoleFill(role: \.surfaceContainerLow)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // ★ native 分支(ios26 起生效 — 部署目标 15.6 下此分支永不触达, iOS15/16
    //   设备由 resolver 判 floating/docked): 系统 TabView = 原生悬浮玻璃胶囊,
    //   选中动效/长按交互/无障碍/横屏收敛全部交系统。
    //   - ★ 内容直通屏底(2026-10-26 Kerry 实机指出): iOS26 系统栏仍给子内容
    //     加 bottom safe area → 课表容器在玻璃 dock 上方就被截断, dock 区露出
    //     一条死白背景。修复 = 每屏 ignoresSafeArea(.container,.bottom) 铺到
    //     屏底, 再注入 nativeScrollBottomPadding 作滚动余量(最后一行可滚离
    //     玻璃遮挡) — 与自绘 floating 的"直通屏底+navExtra"同一语义。
    //   - tabItem 使用 Android 同源矢量模板图，原生 TabView 负责玻璃与选中交互。
    //   - 4 屏无 onAppear 副作用(数据经 root/scheduleViewModel 常驻订阅),
    //     TabView 懒实例化其余 tab 安全。
    private var nativeTabs: some View {
        return TabView(selection: Binding(
            get: { root.currentTab },
            set: { root.currentTab = $0 })) {
            ForEach(orderedTabs(todayFirst: root.isTodayHome), id: \.self) { tab in
                screen(for: tab)
                    .nativeScreen(extraBottom: nativeScrollBottomPadding)
                    .tabItem {
                        Image(uiImage: AndroidMaterialIcon.navigationImage(for: tabIconKey(tab)))
                        Text(L10n.t(tabLabelKey(tab)))
                    }
                    .tag(tab)
            }
        }
        .modifier(NativeTabSelectionTint())
        // ★ 视口直通屏底(2026-10-26 实机): 每屏子级 ignoresSafeArea 在 iOS26
        // TabView 内被系统重新钳回安全区 → 提到 TabView 层打穿, 内容容器
        // 铺到玻璃 dock 正下方(与 原版本 edge-to-edge 一致)。
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// ★ native 每屏统一处理(2026-10-26 实机修复): 内容容器直通屏底
    /// (玻璃 dock 下透出课表背景, 不再截断成死白条), 同时注入滚动底部余量
    /// = 玻璃 dock 占位高(胶囊 ~64 + 底隙 ~20 + 缓冲), 最后一行可滚离遮挡。
    /// 余量走 .localNavExtraBottomPadding 与自绘 floating 同一注入点 —
    /// CourseTableView/Today/Mine/Management 已统一读该 env, 零页面改动。
    private var nativeScrollBottomPadding: CGFloat { 64 + 20 + 8 }

    /// 4 屏内容工厂 — docked/floating 单屏渲染与
    /// native TabView 多屏实例化共用, 页面接线零重复。
    @ViewBuilder
    private func screen(for tab: AppRootViewModel.Tab) -> some View {
        switch tab {
        case .schedule:
            ScheduleScreen(
                viewModel: root.scheduleViewModel,
                viewMode: $root.scheduleViewMode,
                onGoImport: { root.requestImport() },
                onShareRequested: { table, courses, period in
                    root.shareRequest = ScheduleShareRequest(table: table, courses: courses, periodTable: period)
                },
                onCourseDetailRequested: { root.courseDetailRequest = $0 },
                courseDetailPresented: root.courseDetailRequest != nil,
                onFloatingOccurrenceRequested: { root.floatingOccurrenceRequest = $0 },
                floatingOccurrencePresented: root.floatingOccurrenceRequest != nil,
                // ← 原版本 MainTabs:328 onManualAdd = navigator.openAddCourse()
                onManualAdd: { root.navigator.openAddCourse() },
                onCreateTable: { root.createNewTableThenEdit() },
                // ← 原版本 MainTabs:330 onEditCourse = session.beginEditCourse(course)
                //   + navigator.openAddCourse(course.id, editing: true)
                onEditCourse: { course in
                    root.navigator.session.beginEditCourse(course)
                    root.navigator.openAddCourse(courseId: course.id, editing: true)
                },
                onAddAt: { tableId, week, day, node, step in
                    _ = root.navigator.openAddCourseAt(tableId: tableId, week: week, day: day, node: node, step: step)
                })
        case .today:
            TodayScreen(viewModel: root.scheduleViewModel,
                        // ← 原版本 MainTabs:333 TodayScreen.onEditCourse 同式
                        onEditCourse: { course in
                            root.navigator.session.beginEditCourse(course)
                            root.navigator.openAddCourse(courseId: course.id, editing: true)
                        })
        case .manage:
            managementPage
        case .mine:
            // ← 原版本 MainTabs:370-377 MineScreen 八入口全部 navigator.openXxx()
            MineScreen(
                viewModel: root.scheduleViewModel,
                onOpenAllTables: { root.navigator.openAllTables() },
                onOpenCourseList: { root.navigator.openCourseList() },
                onOpenPeriodTables: { root.navigator.openPeriodTables() },
                onOpenScheduleDisplay: { root.navigator.openScheduleDisplay() },
                onOpenAppearance: { root.navigator.openAppearance() },
                onOpenGeneral: { root.navigator.openGeneral() },
                onOpenReminder: { root.navigator.openReminder() },
                onOpenAbout: { root.navigator.openAbout() })
        }
    }

    // 4 个 tab 的数据:共用于 docked / floating 两个自绘分支,避免重复
    // (v1.0.60 的 Mine tab 更新红点随「获取更新」切片 1.0.64 移除)
    private var navItems: [PillNavItemData] {
        orderedTabs(todayFirst: root.isTodayHome).map { tab in
            switch tab {
            case .schedule:
                return PillNavItemData(id: "schedule", icon: "calendar",
                                       label: L10n.format("tab_schedule"),
                                       selected: root.currentTab == .schedule) { root.currentTab = .schedule }
            case .today:
                return PillNavItemData(id: "today", icon: "doc.on.doc",
                                       label: L10n.format("tab_today"),
                                       selected: root.currentTab == .today) { root.currentTab = .today }
            case .manage:
                return PillNavItemData(id: "manage", icon: "gearshape",
                                       label: L10n.format("tab_manage"),
                                       selected: root.currentTab == .manage) { root.currentTab = .manage }
            case .mine:
                return PillNavItemData(id: "mine", icon: "person",
                                       label: L10n.format("tab_mine"),
                                       selected: root.currentTab == .mine) { root.currentTab = .mine }
            }
        }
    }

    private func orderedTabs(todayFirst: Bool) -> [AppRootViewModel.Tab] {
        todayFirst ? [.today, .schedule, .manage, .mine] : [.schedule, .today, .manage, .mine]
    }

    private func tabIconKey(_ tab: AppRootViewModel.Tab) -> String {
        switch tab {
        case .schedule: return "schedule"
        case .today: return "today"
        case .manage: return "manage"
        case .mine: return "mine"
        }
    }

    private func tabLabelKey(_ tab: AppRootViewModel.Tab) -> String {
        switch tab {
        case .schedule: return "tab_schedule"
        case .today: return "tab_today"
        case .manage: return "tab_manage"
        case .mine: return "tab_mine"
        }
    }

    // 当前 Tab 对应屏 — 工厂 screen(for:) 单源, 本壳仅供自绘 docked/floating 分支取当前页。
    @ViewBuilder
    private var tabContent: some View {
        SleepyNavigationContent(selection: root.currentTab,
                                keepAliveTabs: [.schedule, .today, .manage, .mine]) { tab in
            screen(for: tab)
        }
    }

    // Window-owned presentations keep import drafts alive across native/rail changes.
    private var managementPage: some View {
        ManagementPage(
            viewModel: root.scheduleViewModel,
            onImportRequested: { root.requestImport() },
            onAddCourses: { root.requestAddCourses(targetTableId: root.scheduleViewModel.state.selectedTableId ?? 0) },
            onEditCurrentTable: { root.navigator.openEditTable() },
            onExportRequested: { root.navigator.openExport() },
            onOpenAllTables: { root.navigator.openAllTables() },
            onOpenPeriodTables: { root.navigator.openPeriodTables() })
    }

    // ★ docked 模式:bar 占用 76pt(老行为)
    //   (注: ← 原版本 版 Compact 贴底已改官方 NavigationBar; iOS 维持自绘 docked =
    //   2026-10-26 Kerry 两项制定稿的有意差异, 不随 原版本 动)
    private var dockedTabs: some View {
        VStack(spacing: 0) {
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            PillNavigationBar(items: navItems, dockStyle: .docked)
        }
    }

    // ★ floating 模式:
    //   - ZStack overlay 让 bar 浮在内容之上,不占布局空间
    //   - ignoresSafeArea bottom 让内容背景直通屏幕底(无空缺)
    //   - 内容底部 padding = floatingScrollBottomPadding → FAB 式滚动余量,
    //     最后一节课不被悬浮 bar 遮挡(原版本 LocalNavExtraBottomPadding 同位)
    //   - bar alignment .bottom 自带 PillNavigationBar 内部 bottomFloat=12pt,
    //     浮在屏幕底 12pt 上(可视即"悬浮胶囊")
    //   - 同步把 floatingScrollBottomPadding 注入 .localNavExtraBottomPadding
    //     让 MineScreen/ManagementPage/TodayScreen/CourseTableView 自己读 →
    //     内部 padding(bottom, 16 + navExtra) 一字对齐 原版本。
    private var floatingTabs: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                tabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                PillNavigationBar(items: navItems, dockStyle: .floating)
            }
            // Content extends below the safe area while the capsule stays above it.
            // Keep the final scroll row clear of both the capsule and home indicator.
            .environment(\.localNavExtraBottomPadding,
                         floatingScrollBottomPadding + geometry.safeAreaInsets.bottom)
        }
    }

    // Floating obstruction = capsuleHeight(64) + bottomFloat(12).
    // The caller adds the actual bottom safe area exactly once.
    // ← 原版本 ff66ddd navHeight + fabPadding + WindowInsets.navigationBars
    private var floatingScrollBottomPadding: CGFloat {
        DockSpec.capsuleHeight + DockSpec.bottomFloat
    }

    // ← handleDeepLinkIntent(平台差异表#4: Intent extras → URL scheme)
    private func handleDeepLink(_ url: URL) {
        if ImportReceiverActivity.receiveIfFileURL(url) {
            return
        }
        guard url.scheme == "sleepy" else { return }
        switch url.host {
        case "open":
            break   // widget 点击(sleepy://open) → 冷启/回前台即达
        case "course":
            if let id = Int64(url.lastPathComponent) {
                root.handleDeepLinkCourse(id)
            }
        case "import":
            // 分享扩展/其他 app 传文本: sleepy://import?text=...
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let text = comps.queryItems?.first(where: { $0.name == "text" })?.value {
                PendingImportText.value = text
            }
        case "daily-agenda":
            // ← v1.0.62 B5: sleepy://daily-agenda/<date> (← DailyAgendaRoute.identity)
            //   严格回读解析, 非法日期不静默打开今天 (← DailyAgendaRouteTest 语义)
            if let date = DailyAgendaRoute.parse(url.lastPathComponent) {
                root.openDailyAgenda(date)
            }
        case "today-nav":
            if TodayDateNavStore.applyDeepLink(url) != nil {
                WidgetCenter.shared.reloadTimelines(ofKind: "TodayWidgetRV")
                WidgetCenter.shared.reloadTimelines(ofKind: "LockScreenCourseWidget")
            }
        default:
            break
        }
    }

    // ← v1.0.62 B5: 议程页 pending 消费(通知点击广播 + 冷启兜底共用单一入口)。
    //   raw 优先(delegate 热路径广播), 空则回退 PendingAgendaDate(冷启竞态兜底);
    //   经 DailyAgendaRoute 严格解析, 非法日期丢弃(不静默打开今天), 消费即清零。
    private func drainPendingAgendaDate(_ raw: String?) {
        guard let date = DailyAgendaRoute.parse(raw ?? PendingAgendaDate.value) else { return }
        PendingAgendaDate.value = nil
        root.openDailyAgenda(date)
    }
}

// ★ v7.10.18 type-check v3: 9 个独立 PresentXxx ViewModifier, 每个只挂 1 个
//   presentation (.fullScreenCover 或 .sheet), 由 Group { EmptyView().modifier(...) }
//   在 mainContent 里链式挂载。每个 modifier 子树类型推导独立预算, 避免
//   "unable to type-check this expression in reasonable time"。
//   闭包走构造注入, AppRoot 显式传 root 派生值。

/// tabs 画布底色。★ 必须是独立子 View:AppRoot.colors 读的是
/// SleepyThemeProvider 之上的环境值(= WakeUpColorsKey.defaultValue = lightScheme),
/// 直接 `.background(colors.background)` 会让暗黑模式透出 #FEF7FF 白底
/// (切换控件行留白/卡片缝隙处可见)。子 View 在 provider 子树内解析 env → 主题正确。
/// ★ native 每屏统一处理(2026-10-26 实机修复 — Kerry 指出课表没铺到 dock 下面):
/// iOS26 系统 TabView 仍给子内容加 bottom safe area → 屏幕内容在玻璃 dock 上方
/// 就截断, 露出 UITabBarController 的白底(死白条)。修复 = ignoresSafeArea 让
/// 内容直通屏底(玻璃下透出课表背景), 并注入滚动底部余量(与自绘 floating 同
/// 一点位 .localNavExtraBottomPadding, CourseTableView/Today/Mine/Management
/// 已统一读该 env) → 最后一行可滚离玻璃遮挡。
struct NativeScreenModifier: ViewModifier {
    @Environment(\.localWakeUpColors) private var colors
    let extraBottom: CGFloat

    init(extraBottom: CGFloat) { self.extraBottom = extraBottom }

    func body(content: Content) -> some View {
        content
            .tint(colors.primary)
            .ignoresSafeArea(.container, edges: .bottom)
            .environment(\.localNavExtraBottomPadding, extraBottom)
            // overlay 全屏坐标挂载(2026-10-26): background 探针被压缩 0×0 停在
            // 视口底, 爬到的链不完整 → 改 overlay + ignoresSafeArea 让探针
            // 铺满真实全屏 frame, 链 dump 才有意义。
            .overlay(TabBarTransparentProbe(colors: colors).allowsHitTesting(false).ignoresSafeArea())
    }
}

/// SwiftUI reapplies TabView's tint when selection changes. Give that native
/// layer the selection foreground; individual screens retain their primary tint.
struct NativeTabSelectionTint: ViewModifier {
    @Environment(\.localWakeUpColors) private var colors
    func body(content: Content) -> some View { content.tint(colors.onSecondaryContainer) }
}

/// Keep the system TabView and its indicator while applying the same Material
/// selection roles as the other navigation and segmented controls.
@MainActor
enum NativeTabBarTheme {
    static func apply(_ colors: WakeUpColorScheme, to tabBar: UITabBar) {
        let selectedBackground = UIColor(colors.secondaryContainer)
        let selectedContent = UIColor(colors.onSecondaryContainer)
        let unselectedContent = UIColor(colors.onSurfaceVariant)

        func matches(_ appearance: UITabBarAppearance) -> Bool {
            guard appearance.selectionIndicatorTintColor == selectedBackground else { return false }
            return [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                    appearance.compactInlineLayoutAppearance].allSatisfy { item in
                item.selected.iconColor == selectedContent && item.normal.iconColor == unselectedContent &&
                item.selected.titleTextAttributes[.foregroundColor] as? UIColor == selectedContent &&
                item.normal.titleTextAttributes[.foregroundColor] as? UIColor == unselectedContent
            }
        }

        func themed(_ source: UITabBarAppearance) -> UITabBarAppearance {
            let appearance = source.copy() as! UITabBarAppearance
            appearance.selectionIndicatorTintColor = selectedBackground
            for item in [appearance.stackedLayoutAppearance,
                         appearance.inlineLayoutAppearance,
                         appearance.compactInlineLayoutAppearance] {
                item.selected.iconColor = selectedContent
                var selectedTitle = item.selected.titleTextAttributes
                selectedTitle[.foregroundColor] = selectedContent
                item.selected.titleTextAttributes = selectedTitle
                item.normal.iconColor = unselectedContent
                var normalTitle = item.normal.titleTextAttributes
                normalTitle[.foregroundColor] = unselectedContent
                item.normal.titleTextAttributes = normalTitle
            }
            return appearance
        }

        if !matches(tabBar.standardAppearance) { tabBar.standardAppearance = themed(tabBar.standardAppearance) }
        if tabBar.scrollEdgeAppearance.map(matches) != true {
            tabBar.scrollEdgeAppearance = themed(tabBar.scrollEdgeAppearance ?? tabBar.standardAppearance)
        }
        if tabBar.tintColor != selectedContent { tabBar.tintColor = selectedContent }
        if tabBar.unselectedItemTintColor != unselectedContent { tabBar.unselectedItemTintColor = unselectedContent }
    }
}

/// ★ iOS26 TabView 容器白底打透 + 视口下探(2026-10-26 红画布实验定位):
/// SwiftUI TabView 底层 UITabBarController.view / wrapper 视图默认不透明
/// systemBackground, 盖在 TabsCanvasBackground 之上 → 玻璃 dock 区露死白条;
/// 且 iOS26 floating bar 注入 ~85pt bottom safe area, 子级/TabView 级
/// ignoresSafeArea 均被重钳(两层实验皆无效)。修复 = 探针沿 superview 链:
/// ① 沿途 wrapper 背景设 clear(画布从玻璃下透出);
/// ② 链上首个 VC 设 additionalSafeAreaInsets.bottom = -(系统基础 inset),
///    把视口推回真屏底(edge-to-edge, 与原实现一致; 玻璃 bar 悬浮其上,
///    滚动余量经 .localNavExtraBottomPadding=92pt 让最后一行可滚离遮挡)。
@MainActor
private struct TabBarTransparentProbe: UIViewRepresentable {
    let colors: WakeUpColorScheme

    func makeUIView(context: Context) -> TabBarProbeView {
        let v = TabBarProbeView(frame: .zero)
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        configure(v)
        return v
    }
    func updateUIView(_ uiView: TabBarProbeView, context: Context) {
        configure(uiView)
    }
    private func configure(_ view: TabBarProbeView) {
        // Read the latest theme when the queued hierarchy pass runs. A theme
        // update can arrive before the probe is attached to a window.
        view.applyToHierarchy = { Self.apply(from: $0, colors: colors) }
        view.scheduleApply()
    }

    @MainActor
    static func apply(from v: UIView, colors: WakeUpColorScheme) {
        var cur = v.superview
        var fixedVC = false
        while let c = cur, let w = c.window, c !== w {
            if c.backgroundColor != .clear { c.backgroundColor = .clear }
            // ★ 目标 = UITabBarController 本体(2026-10-26 二次修正): iOS26 的
            // 玻璃 bar 给其 view 注入 ~85pt bottom safe area, 子 tab 内容全部
            // 继承该 inset → 视口死锁 bar 上沿。给 bar 自己加负 additional →
            // 整棵内容树视口推到屏底。bar 悬浮位置由 bar 布局自管, 不随
            // safe area 移动(实测验证)。子级 hosting VC 的 additional 无效
            // (TabView 重钳), 不打。
            if !fixedVC, let tbc = c.next as? UITabBarController {
                fixedVC = true
                NativeTabBarTheme.apply(colors, to: tbc.tabBar)
                // ★ 打的是 tab 子 VC(2026-10-26 三次修正): iOS26 玻璃 bar 把
                // 自身高度(49pt)作为 safe area 注入每个 tab 内容 VC → 视口
                // 死锁 bar 上沿, 内容滚不到屏底。TBC.additionalSafeAreaInsets
                // 无效(实测 -34 只削掉 home indicator, 49 在子 VC 层另加)。
                // → 逐子 VC 抵消其 bar 贡献量, 只保留 home indicator(34),
                //   与 原版本 edge-to-edge + gesture inset 语义一致。
                for child in tbc.children {
                    let cs = child.view.safeAreaInsets.bottom - child.additionalSafeAreaInsets.bottom
                    let target = -(max(cs - 34, 0))
                    if abs(child.additionalSafeAreaInsets.bottom - target) > 0.5 {
                        var i = child.additionalSafeAreaInsets
                        i.bottom = target
                        child.additionalSafeAreaInsets = i
                    }
                }
            }
            cur = c.superview
        }
    }
}

private final class TabBarProbeView: UIView {
    var applyToHierarchy: ((UIView) -> Void)?
    private var applyIsScheduled = false

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        scheduleApply()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        scheduleApply()
    }

    func scheduleApply() {
        guard !applyIsScheduled else { return }
        applyIsScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyIsScheduled = false
            guard self.window != nil else { return }
            self.applyToHierarchy?(self)
        }
    }
}

private extension View {
    func nativeScreen(extraBottom: CGFloat) -> some View {
        modifier(NativeScreenModifier(extraBottom: extraBottom))
    }
}

private struct TabsCanvasBackground: View {
    @Environment(\.localWakeUpColors) private var colors

    var body: some View {
        colors.background
    }
}

/// overlay 容器底色 ← 原版本 SleepyNavHost 每个 composable 自带 Scaffold(containerColor)。
/// 同 TabsCanvasBackground: 独立子 View 在 themedOverlay 的 provider 子树内解析 env,
/// 深色模式不会误取 provider 之上的 lightScheme 默认值。
private struct OverlayCanvasBackground: View {
    @Environment(\.localWakeUpColors) private var colors

    var body: some View {
        colors.background
    }
}

private struct PresentOverlay: ViewModifier {
    let isDark: Bool
    let themeKey: String
    // ← AppRoot.customThemesJson 同源下发: 浮层页在自定义主题就地编辑后也要重跑 provider
    var customThemeVersion: String = ""
    let entries: [AppRootViewModel.OverlayEntry]
    let onPopEntry: (UUID) -> Void
    let onSavedPeriod: () -> Void
    let onOpenPeriodEdit: (Int64, _ isNew: Bool) -> Void
    let scheduleViewModel: ScheduleViewModel
    let courseEditorLeaveGuard: CourseEditorLeaveGuard
    let themeMode: String
    let onDismiss: () -> Void
    let onBack: () -> Void
    let onSavedAdd: () -> Void
    let onSavedTable: () -> Void
    let onDeletedTable: () -> Void
    let onCreateNewTable: () -> Void
    let onOpenEditTable: (Int64) -> Void
    let onThemeModeChange: (String) -> Void
    let onThemeKeyChange: () -> Void
    let onOpenLicense: () -> Void
    let onOpenPeriodHeaderSettings: () -> Void

    // ← AppRoot.schemeOverride 同源: system 模式 nil = 真跟随系统
    private var schemeOverride: ColorScheme? {
        themeMode == AppPrefs.THEME_MODE_SYSTEM ? nil : (isDark ? .dark : .light)
    }

    func body(content: Content) -> some View {
        SleepyNativeNavigationHost(pages: entries.map { entry in
            SleepyNativeNavigationEntry(id: AnyHashable(entry.id), content: AnyView(
                overlayContent(entry)
                    .background(OverlayCanvasBackground().ignoresSafeArea())
            ), onPop: { onPopEntry(entry.id) })
        }) {
            content
        }
    }

    @ViewBuilder
    @MainActor
    private func overlayContent(_ entry: AppRootViewModel.OverlayEntry) -> some View {
        let editingCourse = entry.editingCourse
        let initialCourseSlot = entry.initialCourseSlot
        let addCourseTargetTableId = entry.addCourseTargetTableId
        let editTableId = entry.editTableId
        let pendingNewTableId = entry.pendingNewTableId
        let periodEditId = entry.periodEditId
        let pendingNewPeriodTableId = entry.pendingNewPeriodTableId
        let dailyAgendaDate = entry.dailyAgendaDate
        switch entry.screen {
        case .addCourse:
            AddCourseScreen(
                viewModel: scheduleViewModel,
                onDismiss: onDismiss,
                onSaved: onSavedAdd,
                editingCourse: editingCourse,
                initialSlot: initialCourseSlot,
                targetTableId: addCourseTargetTableId,
                leaveGuard: courseEditorLeaveGuard)
                .id(CourseEditorIdentity(courseId: editingCourse?.id, initialSlot: initialCourseSlot,
                                         targetTableId: addCourseTargetTableId))
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .allTables:
            AllTablesScreen(
                viewModel: scheduleViewModel,
                onDismiss: onDismiss,
                onCreateNewTable: onCreateNewTable,
                onOpenEditTable: onOpenEditTable)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .editTable:
            EditTableScreen(
                viewModel: scheduleViewModel,
                tableId: editTableId,
                pendingNewTableId: pendingNewTableId,
                onDismiss: onBack,
                onDiscardPending: onBack,
                onSaved: onSavedTable,
                onDeleted: onDeletedTable)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .general:
            GeneralSettingsScreen(onDismiss: onDismiss, viewModel: scheduleViewModel)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .theme:
            AppearanceScreen(
                onDismiss: onDismiss,
                themeMode: themeMode,
                onThemeModeChange: onThemeModeChange,
                onThemeKeyChange: onThemeKeyChange,
                // ← 原版本 Appearance Section④ 节次表头入口 (默认 no-op 已解除)
                onOpenPeriodHeaderSettings: onOpenPeriodHeaderSettings)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .export:
            ExportScreen(viewModel: scheduleViewModel, onDismiss: onDismiss)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .reminder:
            ReminderScreen(onDismiss: onDismiss, viewModel: scheduleViewModel)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .about:
            AboutScreen(onDismiss: onDismiss, onOpenLicense: onOpenLicense)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .license:
            LicenseScreen(onDismiss: onDismiss)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .courseList:
            CourseListScreen(onBack: onDismiss)
                .environmentObject(scheduleViewModel)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .periodTables:
            PeriodTablesScreen(
                onBack: onDismiss,
                onOpenEdit: { periodId in
                    onOpenPeriodEdit(periodId, false)
                },
                onCreateNew: { newId in
                    // 新建 → 编辑页按"未保存新表"处理(返回时 handleBack 丢弃残留行)
                    onOpenPeriodEdit(newId, true)
                })
                .environmentObject(scheduleViewModel)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .periodHeaderSettings:
            // ← 原版本 PeriodHeaderSettingsScreen(外观页 Section④ 节次表头入口)
            //   屏自身直读 AppPrefs, 无需 VM 参数 (F087/F088 路由接线)
            PeriodHeaderSettingsScreen(onBack: onDismiss)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .periodEdit:
            PeriodTableEditScreen(
                viewModel: scheduleViewModel,
                periodTableId: periodEditId ?? SleepyRoute.NO_ID,
                isNewUnsaved: pendingNewPeriodTableId != nil,
                onBack: onBack,
                onSaved: onSavedPeriod)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .scheduleDisplay:
            ScheduleDisplayScreen(onBack: onDismiss, viewModel: scheduleViewModel)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        case .dailyAgenda:
            // ← v1.0.62 B5: 每日议程页(通知点击/深链落地; 日期经 DailyAgendaRoute 严格解析)
            DailyAgendaScreen(date: dailyAgendaDate ?? Date(), onBack: onDismiss)
                .themedOverlay(isDark: isDark, themeKey: themeKey, schemeOverride: schemeOverride,
                               customThemeVersion: customThemeVersion)

        }
    }
}

private extension View {
    func themedOverlay(isDark: Bool, themeKey: String, schemeOverride: ColorScheme?,
                       customThemeVersion: String = "") -> some View {
        modifier(SleepyThemeProvider(darkTheme: isDark, themeKey: themeKey,
                                     customThemeVersion: customThemeVersion))
            .preferredColorScheme(schemeOverride)
    }
}
