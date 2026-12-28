// ScheduleViewModel.swift — ← ui/screen/schedule/ScheduleViewModel.kt
// 课表页 VM: 表列表观察 → 选中表课程观察 → 状态派生。
// StateFlow/viewModelScope → @MainActor ObservableObject + Combine sink。

import Foundation
import Combine
import UIKit
import GRDB

struct ScheduleState {
    var tables: [TimeTableEntity] = []
    var selectedTableId: Int64? = nil
    var courses: [CourseEntity] = []
    var currentWeek: Int = 1
    var selectedWeek: Int = 1
    var weekDisplayContext: WeekDisplayContext? = nil
    var todayDisplayContext: WeekDisplayContext? = nil
    /// true = 用户手动选周；false = 跟随自动展示周。
    var weekSelectionManual: Bool = false
    /// false=首次加载(本周), true=用户/系统已选定周 — 课程变更时 selectedWeek 不再被重置
    var initialWeekSettled: Bool = false
    var nodesPerDay: Int = 12
    var selectedCourseId: Int64? = nil
    var showCourseDialog: Bool = false
    var error: String? = nil
    /// issue#40: 当前表绑定的独立时间节次表(null=未绑定/悬空, 渲染回退旧兼容列)
    var effectivePeriodTable: PeriodTableEntity? = nil
    /// issue#44: 当前表的调休映射; 切换课表/写盘后由 VM 刷新
    var transfers: [HolidayTransferEntry] = []

    /// 原始行(库内数据, timeJson 兼容列可能过期)
    var currentTable: TimeTableEntity? { tables.first { $0.id == selectedTableId } }

    /// v1.0.62 B5b: 展示周上限 = max(表 maxWeek, 学期内调休 targetDate 反解的最大周)
    /// ← 原版本 ScheduleState.displayMaxWeek: 补班日可能落在 maxWeek 之外(周末补下一学期首周的课),
    /// 翻页/跳周上限必须把这类周并入, 否则补班周翻不到。
    var displayMaxWeek: Int {
        guard let table = currentTable else { return 20 }
        let maxTransferWeek = transfers
            .filter {
                DateUtils.semesterStatus(startDate: table.startDate, maxWeek: table.maxWeek,
                                         today: $0.sourceDate) == .inRange
            }
            .map { DateUtils.currentWeek(startDate: table.startDate, today: $0.targetDate) }
            .max() ?? table.maxWeek
        return max(1, max(table.maxWeek, maxTransferWeek))
    }

    /// issue#40: 水合后的当前表 — 节次时间域一律从这里读, 不得直接读 currentTable.timeJson
    var effectiveCurrentTable: TimeTableEntity? {
        currentTable.map { $0.hydratedWith(effectivePeriodTable) }
    }

    /// Rendering a dated occurrence must not mutate the editable base period table.
    func effectiveTable(on date: Date) -> TimeTableEntity? {
        currentTable?.hydratedWith(effectivePeriodTable, forDateKey: HolidayTransferOps.dayKey(date))
    }

    func effectiveRenderTimeJson(on date: Date) -> String? {
        effectiveTable(on: date).map { TimeTableUtils.sanitizeTimeJsonForDisplay($0.timeJson) }
    }

    var effectiveRenderTimeJson: String? {
        effectiveCurrentTable.map { TimeTableUtils.sanitizeTimeJsonForDisplay($0.timeJson) }
    }

    var periodValidation: TimeTableUtils.PeriodValidationResult {
        effectiveCurrentTable.map { TimeTableUtils.validateTimeJson($0.timeJson) } ?? .valid
    }

    var hasPeriodConflict: Bool { periodValidation != .valid }

    var currentWeekCourses: [CourseEntity] {
        let list = courses.filter { $0.inWeek(selectedWeek) }
        // issue#40: 节次→时间 的解释真源 = 水合后的 effectiveCurrentTable,
        // 绑定作息表被编辑后立即生效(设计 §5.2 立即全部同步)。
        guard let tj = effectiveRenderTimeJson else { return list }
        return list.map { $0.normalizeNode(timeJson: tj) }
    }

    /// v1.0.62 B5b: 给定日期实际取课日 — 补班日=sourceDate, 放假日=nil(无课), 未命中=原日期
    /// ← 原版本 ScheduleState.courseDateFor → HolidayTransferOps.courseDateForDate
    func courseDateFor(_ date: Date) -> Date? {
        HolidayTransferOps.courseDateForDate(date, transfers)
    }

    /// v1.0.62 B5b: 给定日期实际按星期几取课(反向口径) ← 原版本 ScheduleState.courseDayFor
    func courseDayFor(_ date: Date) -> Int? {
        courseDateFor(date).map { DateUtils.todayDayOfWeek(today: $0) }
    }
}

@MainActor
final class ScheduleViewModel: ObservableObject {
    @Published private(set) var state = ScheduleState()
    /// 写库失败的提示文案, 由根视图以 snackbar 呈现。
    let writeFailures = PassthroughSubject<String, Never>()
    /// 尚未保存的新建课表; 放弃时按它把撤回栈放回建表之前。
    private var draftCheckpoint: (tableId: Int64, history: UndoCheckpoint)?
    @Published private(set) var pendingCourseMove: CourseDragMoveRequest?
    @Published private(set) var courseMovePromptPresented = false

    /// issue#40: 全部独立时间节次表(管理页列表) — 实时发布, 库内变化即刷新列表。
    /// ← 原版本 repo.observeAllPeriodTables().stateIn(WhileSubscribed(5000));
    /// GRDB ValueObservation 常驻观察, 语义等价(订阅即推最新值)。
    @Published private(set) var allPeriodTables: [PeriodTableEntity] = []

    private let repo: ScheduleRepository
    /// 数据变更 → 刷 WidgetKit timeline(← WidgetUpdater.notifyDataChanged)
    private let onWidgetsNeedReload: () -> Void

    /// Whether the user has explicitly selected a table (vs auto-picking default on load)
    private var manualSelectDone = false
    private var tablesCancellable: AnyCancellable?
    private var coursesCancellable: AnyCancellable?
    private var periodTablesCancellable: AnyCancellable?
    private var dateContextCancellable: AnyCancellable?

    /// ← coursesJob: 切换表时取消上一个课程观察, 避免多订阅互相覆盖 state.courses
    /// (iOS 侧用单一 coursesCancellable + loadCourses 先 cancel, 同名守卫见 sink 内 tableId 比对)

    /// 甲案 (设计文档 §2.1): 每张课表一个作息编辑会话状态, 按 tableId 缓存。
    /// EditTableScreen 打开时经 editStateFor 拿到; 弹窗/再次保存逻辑全走它。
    /// 表被删除时对应条目一并清理 (见 removeEditState), 避免长会话堆积。
    private var editStates: [Int64: ScheduleEditPolicyState] = [:]

    init(repo: ScheduleRepository, onWidgetsNeedReload: @escaping () -> Void = {}) {
        self.repo = repo
        self.onWidgetsNeedReload = onWidgetsNeedReload
        loadTables()
        observePeriodTables()
        observeDateContext()
    }

    /// 跨日、改时区或回到前台后重算本周与今天。即使周次没变也会重新发布状态,
    /// 让以构建时刻取"今天"的视图一并刷新。
    private func observeDateContext() {
        let center = NotificationCenter.default
        dateContextCancellable = Publishers.MergeMany(
            [NSNotification.Name.NSSystemTimeZoneDidChange,
             UIApplication.significantTimeChangeNotification,
             UIApplication.didBecomeActiveNotification].map { center.publisher(for: $0) })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recalculateWeekDisplay() }
    }

    // ← allPeriodTables = observeAllPeriodTables().stateIn(...): 管理页列表实时刷新
    private func observePeriodTables() {
        periodTablesCancellable = repo.observeAllPeriodTables()
            .catch { _ in Just<[PeriodTableEntity]>([]) }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tables in
                self?.allPeriodTables = tables
            }
    }

    // MARK: - 甲案 §2.1 编辑会话 API (← ScheduleViewModel.kt editStates)

    /// 取 (必要时建) 该课表的作息编辑会话状态。
    /// 同会话内视图反复调用返回同一实例 (策略/草稿得以存活)。
    /// 进入编辑页时须走 startEditSession 重建, 保证 original 是"本次进入"的快照。
    func editStateFor(tableId: Int64, originalEffectiveSchedule: PeriodTableEntity?) -> ScheduleEditPolicyState {
        if let existing = editStates[tableId] { return existing }
        let created = ScheduleEditPolicyState(tableId: tableId, originalEffectiveSchedule: originalEffectiveSchedule)
        editStates[tableId] = created
        return created
    }

    /// 开始一次新的编辑会话 (EditTableScreen 每次进入调用一次, 按 tableId keyed):
    /// originalEffectiveSchedule = 进入编辑时刻的实际生效作息快照
    /// (绑定 → 水合源 periodTable; 未绑定 → null)。旧会话残留策略一并作废。
    @discardableResult
    func startEditSession(tableId: Int64, originalEffectiveSchedule: PeriodTableEntity?) -> ScheduleEditPolicyState {
        let session = ScheduleEditPolicyState(tableId: tableId, originalEffectiveSchedule: originalEffectiveSchedule)
        editStates[tableId] = session
        return session
    }

    /// An explicit editor target can differ from the selected timetable. Resolve
    /// its binding directly instead of borrowing the selected table's snapshot.
    @discardableResult
    func startEditSessionForEditing(tableId: Int64) throws -> ScheduleEditPolicyState {
        guard let table = try repo.getTable(tableId) else { throw ScheduleRepository.TableEditSaveError.missingTable }
        let effective: PeriodTableEntity?
        if let periodId = table.periodTableId {
            guard let period = try repo.getPeriodTable(periodId) else { throw ScheduleRepository.TableEditSaveError.missingPeriodTable }
            effective = period
        } else {
            effective = nil
        }
        return startEditSession(tableId: tableId, originalEffectiveSchedule: effective)
    }

    /// 该课表当前是否有已登记未执行的策略 (UI 待执行提醒 banner 依据)。
    func hasPendingPolicy(tableId: Int64) -> Bool {
        guard let policy = editStates[tableId]?.pendingSchedulePolicy else { return false }
        return policy != .none
    }

    /// 表删除/退出编辑时清理会话状态, 防止跨会话残留策略。
    func removeEditState(tableId: Int64) {
        editStates.removeValue(forKey: tableId)
    }

    /// 甲案 §4.1: 弹窗"另有 N 张课表绑定"提示 — 绑定到指定作息表的课表数。
    func repoTablesBoundToCount(periodTableId: Int64) -> Int {
        return ((try? repo.getTablesBoundTo(periodTableId)) ?? []).count
    }

    /// 甲案 (设计文档 §3.1-§3.3, §3.5): 执行已登记的作息策略 + 完成普通保存。
    /// 三选项共用同一份草稿源 (§3.4) = 用户编辑后的 draftEffectiveSchedule。
    /// 仓库在单事务内完成策略与普通字段保存，提交成功才清策略并退出编辑页。
    ///
    /// - Parameters:
    ///   - editedTable: 普通字段(名称/日期/周次)+本表节次兼容列写值, 由 UI 层构建
    ///   - onFinish: 普通保存(策略写库)完成后的 UI 回调(导航返回)
    @discardableResult
    func executePolicyAndSave(
        tableId: Int64,
        editedTable: TimeTableEntity,
        newTimeJson: String,
        smartConfigJson: String,
        nodesPerDay: Int,
        onFinish: @escaping () -> Void = {},
        onFailure: (String) -> Void = { _ in }
    ) -> Bool {
        performTableSave({
            guard let editState = editStates[tableId], editedTable.id == tableId,
                  var draft = editState.draftEffectiveSchedule,
                  editState.pendingSchedulePolicy != .none else { throw ScheduleRepository.TableEditSaveError.missingPolicy }
            draft.timeJson = newTimeJson
            draft.smartConfigJson = smartConfigJson
            draft.nodesPerDay = nodesPerDay
            try repo.executeScheduleEditPolicy(editedTable: editedTable, draft: draft,
                                               policy: editState.pendingSchedulePolicy)
            editState.selectPolicy(.none)
        }, onFinish: onFinish, onFailure: onFailure)
    }

    /// Navigation and draft disposal belong after a successful database commit.
    @discardableResult
    private func performTableSave(_ save: () throws -> Void, onFinish: () -> Void,
                                  onFailure: (String) -> Void) -> Bool {
        do {
            try save()
            state.error = nil
            onFinish()
            return true
        } catch {
            let message = L10n.format("table_reminder_save_failed")
            state.error = message
            onFailure(message)
            return false
        }
    }

    // ← loadTables: observeAllTables → 选表逻辑
    private func loadTables() {
        tablesCancellable = repo.observeAllTables()
            .catch { _ in Just<[TimeTableEntity]>([]) }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tables in
                guard let self = self else { return }
                if tables.isEmpty {
                    // 没有课表就老实空着,不强行造占位表
                    // 观察出错时上面的 catch 也给空数组, 库里确实没有表才清掉选中记录。
                    if (try? self.repo.tableCount()) == 0 { AppPrefs.shared.clearCurrentTableId() }
                    self.coursesCancellable?.cancel()
                    self.coursesCancellable = nil
                    var next = self.state
                    next.tables = []
                    next.selectedTableId = nil
                    next.weekDisplayContext = nil
                    next.weekSelectionManual = false
                    next.courses = []
                    next.effectivePeriodTable = nil
                    next.transfers = []
                    next.initialWeekSettled = false
                    next.currentWeek = 1
                    next.selectedWeek = 1
                    next.nodesPerDay = 12
                    self.state = next
                    return
                }
                let selectedId = self.state.selectedTableId
                let previousDefaultTableId = self.state.tables.first(where: { $0.isDefault })?.id
                let prefTableId = AppPrefs.shared.getCurrentTableId()
                let targetId: Int64
                if !self.manualSelectDone, let prefTableId = prefTableId,
                   tables.contains(where: { $0.id == prefTableId }) {
                    // ← prefTableId 分支: 未手动选表时, 恢复上次(含跨进程/重启)查看的课表。
                    targetId = prefTableId
                } else {
                    // ← resolveSelectedTableId: 新落定的默认表(含另一个页面导入)优先于保留选中。
                    targetId = resolveSelectedTableId(
                        tables: tables,
                        selectedTableId: selectedId,
                        previousDefaultTableId: previousDefaultTableId,
                        preserveSelection: self.manualSelectDone
                    ) ?? tables[0].id
                }
                var next = self.state
                next.tables = tables
                next.selectedTableId = targetId
                next.transfers = AppPrefs.shared.getHolidayTransfers(targetId)
                if selectedId != targetId {
                    next.initialWeekSettled = false
                    next.weekSelectionManual = false
                    next.weekDisplayContext = nil
                    next.courses = []
                    next.effectivePeriodTable = nil
                }
                next.selectedWeek = min(max(next.selectedWeek, 1), max(next.displayMaxWeek, 1))
                self.state = next
                self.loadCourses(targetId)
            }
    }

    // ← loadCourses: 取消旧观察,避免多 observeCourses 同时写 state.courses 互相覆盖
    private func loadCourses(_ tableId: Int64) {
        coursesCancellable?.cancel()
        // issue#40: 课程流与绑定时间节次表流合并 — 时间节次表改动会 emit 新值,
        // 所有绑定课表立即按新作息解释节次(设计 §5.2 立即全部同步), 课程行不重算
        coursesCancellable = Publishers.CombineLatest(
            repo.observeCourses(tableId)
                .catch { _ in Just<[CourseEntity]>([]) },
            repo.observeEffectivePeriodTable(tableId: tableId)
                .catch { _ in Just<PeriodTableEntity?>(nil) }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] courses, periodTable in
            guard let self = self, self.state.selectedTableId == tableId else { return }
            let rawTable = self.state.tables.first { $0.id == tableId }
            // 水合: 绑定存在时 nodesPerDay/timeJson/smartConfigJson 以时间节次表为准
            let now = AppClock.now
            let civil = CourseReminderCalendar(timeZone: .current).civilDay(containing: now) ?? now
            let table = rawTable.map { $0.hydratedWith(periodTable, forDateKey: HolidayTransferOps.dayKey(civil)) }
            let transfers = AppPrefs.shared.getHolidayTransfers(tableId)
            let trigger = AppPrefs.shared.getNearestBusyDayTrigger()
            let displayContext = table.map {
                // v1.0.62 B5b: resolver 传入调休映射 ← 原版本 WeekDisplayResolver.resolve(transfers=...)
                // (放假日跳最近有课日 / 补班日计入扫描终点; AppPrefs 直读 = 原版本 同源新读)
                WeekDisplayResolver.resolve(
                    startDate: $0.startDate,
                    maxWeek: $0.maxWeek,
                    now: now,
                    courses: courses,
                    timeJson: $0.timeJson,
                    enabled: AppPrefs.shared.isNearestBusyDayEnabledForSchedule(),
                    transfers: transfers,
                    trigger: trigger
                )
            }
            let todayDisplayContext = table.map {
                WeekDisplayResolver.resolve(
                    startDate: $0.startDate,
                    maxWeek: $0.maxWeek,
                    now: now,
                    courses: courses,
                    timeJson: $0.timeJson,
                    enabled: AppPrefs.shared.isNearestBusyDayEnabledForToday(),
                    transfers: transfers,
                    trigger: trigger
                )
            }
            let week = displayContext?.actualWeek ?? 1
            // v7.10.16s: 只更新真实周(currentWeek, 供"回到本周"), 不再重置 selectedWeek —
            // 用户在第 x 周编辑/删课, 保存回来仍停在 x 周(此前被拽回真实周=跳回第一周体验)。
            // 首次加载(initial=true)仍落目标周, 保持原行为
            // Publish one coherent snapshot instead of invalidating every
            // subscriber once for each field in the same database delivery.
            var next = self.state
            next.courses = courses
            next.currentWeek = week
            next.selectedWeek = self.weekForNextTick(week: week, targetWeek: displayContext?.targetWeek)
            next.weekDisplayContext = displayContext
            next.todayDisplayContext = todayDisplayContext
            next.initialWeekSettled = true
            next.nodesPerDay = table?.nodesPerDay ?? 12
            next.effectivePeriodTable = periodTable
            next.transfers = transfers
            next.selectedWeek = min(max(next.selectedWeek, 1), max(next.displayMaxWeek, 1))
            self.state = next
            // 课程数据变更后刷新所有 widget
            self.onWidgetsNeedReload()
        }
    }

    /// ← 原 when { !initialWeekSettled -> targetWeek ?: week
    ///                  !weekSelectionManual -> targetWeek ?: week
    ///                  else -> selectedWeek }
    private func weekForNextTick(week: Int, targetWeek: Int?) -> Int {
        if !state.initialWeekSettled || !state.weekSelectionManual {
            return targetWeek ?? week
        }
        return state.selectedWeek
    }

    // ← selectTable: 切表 + setDefault(小组件严格跟随 App 当前选中表)
    func selectTable(_ id: Int64) {
        manualSelectDone = true
        AppPrefs.shared.setCurrentTableId(id)
        // 切表 = 新学期语境, 周选择回到该表真实周(initialWeekSettled 复位, loadCourses 重新落周)
        var next = state
        next.selectedTableId = id
        next.initialWeekSettled = false
        next.weekSelectionManual = false
        next.weekDisplayContext = nil
        next.transfers = AppPrefs.shared.getHolidayTransfers(id)
        next.selectedWeek = min(max(next.selectedWeek, 1), max(next.displayMaxWeek, 1))
        state = next
        loadCourses(id)
        Task {
            do { try repo.setDefault(id) } catch { reportWriteFailure() }
            onWidgetsNeedReload()
        }
    }

    /// v7.10.16 撤回最近一次数据改动(导入/加课/编辑/删课/删表/建表...)。
    /// 返回 false = 没有可撤回的操作(调用方 toast 提示)。
    @discardableResult
    func undoLastChange() -> Bool {
        let ok: Bool
        // 返回 false 只表示没有可撤回的操作; 写库失败另行提示。
        do { ok = try repo.restoreLastSnapshot() } catch { reportWriteFailure(); return true }
        if ok {
            manualSelectDone = false   // 恢复后按选中记录落定, 记录的表已不存在时回到默认表
            onWidgetsNeedReload()
        }
        return ok
    }

    /// 2026-09-21 用户令: 取消最近一次撤回(单级 redo)。
    /// 返回 false = 没有可取消的撤回(调用方 toast 提示)。
    @discardableResult
    func redoLastUndo() -> Bool {
        let ok: Bool
        do { ok = try repo.redoLastUndo() } catch { reportWriteFailure(); return true }
        if ok {
            manualSelectDone = false   // 与 undo 同语义
            onWidgetsNeedReload()
        }
        return ok
    }

    private func reportWriteFailure() {
        writeFailures.send(L10n.format("write_failed"))
    }

    /// 新课表默认开学日: 上周一, 固定按公历输出, 不受设备历法影响。
    nonisolated static func newTableStartDate(now: Date) -> String {
        let today = DateUtils.civilDay(now)
        let offset = DateUtils.todayDayOfWeek(today: today) - 1 + 7
        let monday = DateUtils.civilCalendar.date(byAdding: .day, value: -offset, to: today) ?? today
        return DateUtils.fullDate(monday)
    }

    /// Create a new empty table with auto-generated name. ← createEmptyTable
    /// - Parameter commitSelection: true=立刻切到新表; false=只插入不切(调用方回滚/后切)
    @discardableResult
    func createEmptyTable(commitSelection: Bool = true) -> Int64 {
        let existingNames = Set(state.tables.map { $0.name })
        var index = state.tables.count + 1
        var name = L10n.format("default_table_with_num", index)
        while existingNames.contains(name) {
            index += 1
            name = L10n.format("default_table_with_num", index)
        }
        // 没有任何表时,新表自动 isDefault = true,避免"无默认表"
        let isFirstTable = state.tables.isEmpty
        let table = TimeTableEntity(
            name: name,
            startDate: Self.newTableStartDate(now: AppClock.now),
            isDefault: isFirstTable)
        let history = commitSelection ? nil : UndoManager.shared.checkpoint()
        let id: Int64
        do { id = try repo.insertTable(table) } catch {
            reportWriteFailure()
            return 0
        }
        if var draftHistory = history {
            draftHistory.revision = UndoManager.shared.revision
            draftCheckpoint = (id, draftHistory)
        }
        if isFirstTable {
            // 数据库侧 isDefault 唯一性保证
            do { try repo.setDefault(id) } catch { reportWriteFailure() }
        }
        // observeAllTables 在 receive(on: DispatchQueue.main) 后异步回调。
        // 先同步补入内存状态,让立即打开的 EditTableScreen 能解析新表。
        if id != 0, !state.tables.contains(where: { $0.id == id }) {
            var insertedTable = table
            insertedTable.id = id
            state.tables.append(insertedTable)
        }
        if commitSelection {
            manualSelectDone = true
            AppPrefs.shared.setCurrentTableId(id)
            state.selectedTableId = id
            loadCourses(id)
        }
        onWidgetsNeedReload()
        return id
    }

    func updateTable(_ table: TimeTableEntity) {
        Task {
            do { try repo.updateTable(table) } catch { reportWriteFailure() }
        }
    }

    /// v7.10.15 创建课表副本 — 全量复制表配置+课程, 新副本不接管默认表也不切选中,
    /// 命名沿用导入路径的去重规则(原名+"2"/"3"...)。
    @discardableResult
    func duplicateTable(_ id: Int64, newName: String? = nil, onFailure: (String) -> Void = { _ in }) -> Bool {
        performTableSave({ _ = try repo.duplicateTable(id, newName: newName) },
                         onFinish: onWidgetsNeedReload, onFailure: onFailure)
    }

    func deleteTable(_ id: Int64) {
        editStates.removeValue(forKey: id)
        Task {
            let selectedId = self.state.selectedTableId
            do { try repo.deleteTable(id) } catch {
                self.reportWriteFailure()
                return
            }
            self.manualSelectDone = false
            // 删的是当前课表时落定新的默认表并写回选中记录
            if selectedId == id, let def = try? repo.getDefaultTable(), def.id != id {
                self.selectTable(def.id)
            }
            // 成就：首次删除课表
            AchievementTracker.shared.checkDeleteOnce()
        }
    }

    /// Discard a newly-created table that was never saved. ← discardNewTable
    func discardNewTable(_ newId: Int64, fallbackId: Int64?) {
        editStates.removeValue(forKey: newId)
        Task {
            do { try self.removeDraftTable(newId) } catch { self.reportWriteFailure() }
            self.manualSelectDone = false
            let remaining = ((try? self.repo.getAllTables()) ?? []).filter { $0.id != newId }
            let targetId: Int64?
            if let fallbackId = fallbackId, remaining.contains(where: { $0.id == fallbackId }) {
                targetId = fallbackId
            } else if let def = remaining.first(where: { $0.isDefault }) {
                targetId = def.id
            } else {
                targetId = remaining.first?.id
            }
            if let targetId = targetId {
                self.selectTable(targetId)
            }
        }
    }

    /// 放弃草稿表。期间没有别的改动时, 建表与删表都不进撤回栈, 原有的撤回与重做保持不变。
    private func removeDraftTable(_ id: Int64) throws {
        let history = UndoManager.shared
        guard let draft = draftCheckpoint, draft.tableId == id,
              draft.history.revision == history.revision else {
            try repo.deleteTable(id)
            return
        }
        history.restoring = true
        defer { history.restoring = false }
        try repo.deleteTable(id)
        history.restore(draft.history)
        draftCheckpoint = nil
    }

    func changeWeek(_ week: Int) {
        // 防呆: 下限 1, 上限 displayMaxWeek — v1.0.62 B5b: 上限改 displayMaxWeek
        // (changeWeek: 补班日可能落在 maxWeek 之外, 翻页上限并入调休目标周)
        let maxWeek = state.displayMaxWeek
        guard week >= 1, week <= maxWeek,
              week != state.selectedWeek || !state.weekSelectionManual else { return }
        // 甲案语境: 用户手动翻周 = 停止自动跟随 targetWeek
        var next = state
        next.selectedWeek = week
        next.weekSelectionManual = true
        state = next
    }

    /// 源身份在 lift 时捕获；目标按逐日投影解析，写入前回查原始行。
    var occurrenceRepository: ScheduleRepository { repo }

    func occurrenceSaved() {
        onWidgetsNeedReload()
        recalculateWeekDisplay()
    }

    /// Capture the displayed destination without silently choosing a holiday policy.
    /// Every approval belongs to this immutable database/period/transfer snapshot.
    func stageDraggedOccurrence(source: CourseDragContext.Source, targetWeek: Int,
                                displayDay: Int, targetNode: Int, targetStartTime: String? = nil,
                                targetStep: Int? = nil, resizeOnly: Bool? = nil) -> Bool {
        guard pendingCourseMove == nil, source.course.tableId == state.selectedTableId,
              let table = state.effectiveCurrentTable,
              let original = try? repo.getCourse(source.course.id), original == source.course,
              source.occurrence.matches(original, startDate: table.startDate),
              targetWeek >= 1, targetWeek <= state.displayMaxWeek,
              CourseOccurrences.date(startDate: table.startDate, week: targetWeek, day: displayDay) != nil,
              let displayDate = CourseOccurrences.date(startDate: table.startDate,
                week: source.displayWeek, day: source.displayDay),
              let occurrence = CourseOccurrences.resolve(course: original, displayDate: displayDate,
                table: table, transfers: state.transfers),
              CourseOccurrences.week(startDate: table.startDate, date: occurrence.sourceDate) == source.occurrence.week,
              CourseOccurrences.day(occurrence.sourceDate) == source.occurrence.day,
              let courses = try? repo.getCourses(table.id) else { return false }
        let step = targetStep ?? source.renderedCourse.step
        let nodes = Set(TimeTableUtils.parseTimeSlotRows(table.timeJson).map(\.node))
        guard step > 0, step <= nodes.count, targetNode > 0, targetNode <= Int.max - step,
              (targetNode..<(targetNode + step)).allSatisfy(nodes.contains) else { return false }
        let sameDate = source.displayWeek == targetWeek && source.displayDay == displayDay
        if sameDate, targetNode == source.renderedCourse.startNode,
           step == source.renderedCourse.step { return true }
        let spanConfirm = source.displayWeek == targetWeek &&
            (resizeOnly == true || (source.displayDay == displayDay && targetNode == source.renderedCourse.startNode))
        pendingCourseMove = CourseDragMoveRequest(source: source, targetWeek: targetWeek,
            displayDay: displayDay, targetNode: targetNode,
            targetStep: step, table: table, courses: courses, transfers: state.transfers,
            resizeOnly: spanConfirm)
        courseMovePromptPresented = true
        return true
    }

    func cancelPendingCourseMove() {
        courseMovePromptPresented = false
        pendingCourseMove = nil
    }

    /// One button advances one approval. Only the final stage may write the occurrence.
    @discardableResult
    func advancePendingCourseMove(_ choice: CourseDragMoveChoice = .confirm) -> CourseDragMoveAdvance {
        guard var request = pendingCourseMove else { return .failed }
        courseMovePromptPresented = false
        if case .cancel = choice {
            cancelPendingCourseMove()
            return .canceled
        }
        do {
            switch request.prompt {
            case .change:
                guard case .confirm = choice, let step = request.targetStep,
                      let occurrence = courseMoveOccurrence(request), let targetDate = request.targetDate else {
                    throw CourseOccurrences.ValidationError.invalidOccurrence
                }
                var edited = request.source.course
                edited.startNode = request.targetNode
                edited.step = step
                let rows = TimeTableUtils.parseTimeSlotRows(request.table.timeJson)
                let custom = edited.ownTime || edited.isIrregularTime
                edited.ownTime = custom
                edited.isIrregularTime = custom
                if custom {
                    guard let start = rows.first(where: { $0.node == edited.startNode })?.start,
                          let end = rows.first(where: { $0.node == edited.startNode + step - 1 })?.end else {
                        throw CourseOccurrences.ValidationError.invalidNodes
                    }
                    edited.startTime = start
                    edited.endTime = end
                } else {
                    edited.startTime = ""
                    edited.endTime = ""
                }
                edited.isIrregularNode = rows.contains { $0.node == edited.startNode && $0.edgeClass != nil }
                try CourseOccurrences.validateTime(edited, table: request.table)
                edited = edited.normalizeNode(timeJson: request.table.timeJson)
                request.replacement = try CourseOccurrences.replacementForEdit(edited, occurrence: occurrence,
                    selectedDate: targetDate, table: request.table)
                switch CourseOccurrences.dateApproval(originalDate: occurrence.displayDate,
                    selectedDate: targetDate, transfers: request.transfers) {
                case .destination: request.prompt = .destination; return presentCourseMoveApproval(request)
                case .outgoing: request.prompt = .outgoing; return presentCourseMoveApproval(request)
                case .none: break
                }
            case .destination:
                if case .direct = choice {
                    request.prompt = .hidden
                    return presentCourseMoveApproval(request)
                }
                guard case .confirm = choice, let replacement = request.replacement,
                      let targetDate = request.targetDate,
                      let incoming = request.transfers.last(where: {
                          HolidayTransferOps.dayKey($0.targetDate) == HolidayTransferOps.dayKey(targetDate)
                      }) else { throw CourseOccurrences.ValidationError.invalidDate }
                // Follow the incoming transfer's source date exactly, including its week.
                request.replacement = try CourseOccurrences.atDate(replacement, date: incoming.sourceDate,
                    table: request.table, fixed: false)
            case .hidden, .outgoing:
                guard case .confirm = choice else { throw CourseOccurrences.ValidationError.invalidOccurrence }
            case .conflicts:
                guard case .confirm = choice else { throw CourseOccurrences.ValidationError.invalidOccurrence }
                return commitPendingCourseMove(request)
            }
            guard let occurrence = courseMoveOccurrence(request), let replacement = request.replacement else {
                throw CourseOccurrences.ValidationError.invalidOccurrence
            }
            let remaining = try CourseOccurrences.without(occurrence.course,
                sourceDate: occurrence.sourceDate, startDate: request.table.startDate)
            request.conflicts = CourseOccurrences.conflictDetails(drafts: [replacement],
                stored: request.courses.filter { $0.id != occurrence.course.id } + remaining,
                table: request.table, transfers: request.transfers)
            if !request.conflicts.isEmpty {
                request.prompt = .conflicts
                return presentCourseMoveApproval(request)
            }
            return commitPendingCourseMove(request)
        } catch {
            cancelPendingCourseMove()
            return .failed
        }
    }

    /// Compatibility for callers confirming a simple, single-stage move.
    /// A subsequent holiday/conflict question remains pending instead of being bypassed.
    @discardableResult
    func confirmPendingCourseMove() -> Bool { advancePendingCourseMove() == .saved }

    private func presentCourseMoveApproval(_ request: CourseDragMoveRequest) -> CourseDragMoveAdvance {
        pendingCourseMove = request
        // SwiftUI first dismisses the alert whose button was pressed, then presents the next one.
        DispatchQueue.main.async { [weak self] in
            guard self?.pendingCourseMove?.id == request.id,
                  self?.pendingCourseMove?.prompt == request.prompt else { return }
            self?.courseMovePromptPresented = true
        }
        return .awaitingApproval
    }

    private func courseMoveOccurrence(_ request: CourseDragMoveRequest) -> CourseOccurrence? {
        guard let displayDate = CourseOccurrences.date(startDate: request.table.startDate,
                week: request.source.displayWeek, day: request.source.displayDay),
              let occurrence = CourseOccurrences.resolve(course: request.source.course, displayDate: displayDate,
                table: request.table, transfers: request.transfers),
              CourseOccurrences.week(startDate: request.table.startDate, date: occurrence.sourceDate) == request.source.occurrence.week,
              CourseOccurrences.day(occurrence.sourceDate) == request.source.occurrence.day else { return nil }
        return occurrence
    }

    private func commitPendingCourseMove(_ request: CourseDragMoveRequest) -> CourseDragMoveAdvance {
        defer { cancelPendingCourseMove() }
        guard state.selectedTableId == request.table.id,
              let occurrence = courseMoveOccurrence(request), let replacement = request.replacement else { return .failed }
        do {
            let saved = try repo.saveOccurrence(occurrence, replacement: replacement,
                expectedCourses: request.courses, expectedTable: request.table, expectedTransfers: request.transfers)
            if saved { onWidgetsNeedReload() }
            return saved ? .saved : .failed
        } catch { return .failed }
    }

    /// issue#44: 设置页保存调休映射后, 通知 VM 重新拉当前表的映射。
    /// 现有 courses 列表不需重查, 只需刷新 dayFor() 的真源, 一次 reload 即生效。
    /// v1.0.62 B5b: ← 原 refreshTransfer 尾部追加 recalculateWeekDisplay() —
    /// 映射变更会改变 targetWeek(放假日跳最近有课日/补班日计入), 展示周须同帧重算。
    func refreshTransfer() {
        recalculateWeekDisplay()
    }

    /// ← recalculateWeekDisplay (原版本): 外部语境变化(如回到本周)后重算展示周。
    /// weekSelectionManual=true 时保留用户所选周, 否则跟随 targetWeek。
    func recalculateWeekDisplay() {
        let now = AppClock.now
        let civil = CourseReminderCalendar(timeZone: .current).civilDay(containing: now) ?? now
        guard let table = state.effectiveTable(on: civil) else { return }
        // v1.0.62 B5b: 传入调休映射 ← 原版本 recalculateWeekDisplay(transfers=AppPrefs 直读)
        let transfers = AppPrefs.shared.getHolidayTransfers(table.id)
        let trigger = AppPrefs.shared.getNearestBusyDayTrigger()
        let context = WeekDisplayResolver.resolve(
            startDate: table.startDate,
            maxWeek: table.maxWeek,
            now: now,
            courses: state.courses,
            timeJson: table.timeJson,
            enabled: AppPrefs.shared.isNearestBusyDayEnabledForSchedule(),
            transfers: transfers,
            trigger: trigger
        )
        let todayContext = WeekDisplayResolver.resolve(
            startDate: table.startDate,
            maxWeek: table.maxWeek,
            now: now,
            courses: state.courses,
            timeJson: table.timeJson,
            enabled: AppPrefs.shared.isNearestBusyDayEnabledForToday(),
            transfers: transfers,
            trigger: trigger
        )
        let selected = state.weekSelectionManual ? state.selectedWeek : context.targetWeek
        var next = state
        next.currentWeek = context.actualWeek
        next.weekDisplayContext = context
        next.todayDisplayContext = todayContext
        next.transfers = transfers
        next.selectedWeek = selected
        next.selectedWeek = min(max(next.selectedWeek, 1), max(next.displayMaxWeek, 1))
        state = next
    }

    func openCourse(_ id: Int64) {
        var next = state
        next.selectedCourseId = id
        next.showCourseDialog = true
        state = next
    }

    func dismissCourseDialog() {
        state.showCourseDialog = false
    }

    // ← addEmptyCourse: 没课表就先生成一张,再加课
    func addEmptyCourse() {
        let tableId = state.selectedTableId ?? createEmptyTable()
        guard tableId != 0 else { return }
        let empty = CourseEntity(
            groupId: UUID().uuidString,
            tableId: tableId,
            courseName: L10n.format("new_course"),
            teacher: "",
            room: "",
            day: DateUtils.todayDayOfWeek(),
            startNode: 1,
            step: 1,
            startWeek: state.currentWeek,
            endWeek: state.currentWeek + 16,
            color: "#FF6750A4")
        do { openCourse(try repo.insertCourse(empty)) } catch { reportWriteFailure() }
    }

    func updateCourse(_ course: CourseEntity) {
        Task {
            do { try repo.updateCourse(course) } catch { reportWriteFailure() }
        }
    }

    func deleteCourse(_ id: Int64) {
        Task {
            do { try repo.deleteCourse(id) } catch { self.reportWriteFailure() }
            self.dismissCourseDialog()
        }
    }
}

// MARK: - PeriodTable 面 (issue#40 / v1.0.56 T7-T9, ← ScheduleViewModel.kt L297-497)

extension ScheduleViewModel {

    /// 全部作息表(管理页列表)。
    /// ← 原版本 allPeriodTables.value (ScheduleViewModel.kt L77 StateFlow):
    /// 返回实时发布缓存, 库内变化后调用方读到最新值(§5.2 立即全部同步)。
    /// 冷启动首次 emit 未到达时缓存为空 → 回落一次同步读库, 防止调用方拿到假空列表。
    func loadExportSnapshot(tableId: Int64) throws -> ScheduleExportSnapshot {
        try repo.loadExportSnapshot(tableId: tableId)
    }

    func loadAllPeriodTables() -> [PeriodTableEntity] {
        if !allPeriodTables.isEmpty { return allPeriodTables }
        return (try? repo.getAllPeriodTables()) ?? []
    }

    /// 复制作息表预填名 — 原名参与全局唯一名顺延, 原名本身不占位。nil = 源不存在。
    func suggestPeriodTableCopyName(sourceId: Int64) -> String? {
        guard let src = (try? repo.getAllPeriodTables())?.first(where: { $0.id == sourceId }) else { return nil }
        let courseNames = ((try? repo.getAllTables()) ?? []).map { $0.name }
        let periodNames = ((try? repo.getAllPeriodTables()) ?? []).map { $0.name }
        return TimeTableUtils.suggestUniqueName(src.name, courseTableNames: courseNames, periodTableNames: periodNames)
    }

    /// 按用户确认的名字建副本。返回新副本 id; 源不存在 -1; 撞名 -2。
    func copyPeriodTableAs(sourceId: Int64, newName: String) -> Int64 {
        guard let src = try? repo.getPeriodTable(sourceId) else { return -1 }
        let courseNames = ((try? repo.getAllTables()) ?? []).map { $0.name }
        let periodNames = ((try? repo.getAllPeriodTables()) ?? []).map { $0.name }
        if !newName.isBlank,
           TimeTableUtils.isTableNameTaken(newName, courseTableNames: courseNames, periodTableNames: periodNames) {
            return -2
        }
        let finalName = newName.isBlank ? src.name : newName
        return (try? repo.copyPeriodTableAs(sourceId: sourceId, newName: finalName)) ?? -1
    }

    /// 新建空白时间节次表(创建即落库, 编辑页把它当"未保存新表"处理)。
    @discardableResult
    func insertPeriodTable(
        name: String,
        timeJson: String = TimeTableUtils.DEFAULT_TIME_JSON,
        nodesPerDay: Int = 12,
        smartConfigJson: String = ""
    ) -> Int64 {
        let entity = PeriodTableEntity(
            name: name, nodesPerDay: nodesPerDay,
            timeJson: timeJson, smartConfigJson: smartConfigJson
        )
        return (try? repo.insertPeriodTable(entity)) ?? -1
    }

    /// 新建作息表(自动唯一命名) — 全局唯一名顺延, 空名走默认名。
    @discardableResult
    func insertPeriodTableWithUniqueName(
        name: String,
        defaultName: String,
        timeJson: String = TimeTableUtils.DEFAULT_TIME_JSON,
        nodesPerDay: Int = 12,
        smartConfigJson: String = ""
    ) -> Int64 {
        let courseNames = ((try? repo.getAllTables()) ?? []).map { $0.name }
        let periodNames = ((try? repo.getAllPeriodTables()) ?? []).map { $0.name }
        let unique = TimeTableUtils.suggestUniqueName(
            name, courseTableNames: courseNames, periodTableNames: periodNames, defaultName: defaultName
        )
        return insertPeriodTable(name: unique, timeJson: timeJson, nodesPerDay: nodesPerDay, smartConfigJson: smartConfigJson)
    }

    /// issue#40: 修改共享时间节次表内容 — 全部绑定课表立即生效, 课程行零改动(updatePeriodTableContent)
    @discardableResult
    func updatePeriodTableContent(_ table: PeriodTableEntity, onFinish: () -> Void = {},
                                  onFailure: (String) -> Void = { _ in }) -> Bool {
        performTableSave({ _ = try repo.savePeriodTable(table) }, onFinish: onFinish, onFailure: onFailure)
    }

    /// issue#40: 换绑课程表的时间节次表(只写 periodTableId, 课程行零改动)
    @discardableResult
    func bindPeriodTable(timeTableId: Int64, periodTableId: Int64?, onFinish: () -> Void = {},
                         onFailure: (String) -> Void = { _ in }) -> Bool {
        performTableSave({ try repo.bindPeriodTable(timeTableId: timeTableId, periodTableId: periodTableId) },
                         onFinish: onFinish, onFailure: onFailure)
    }

    /// issue#40: 复制时间节次表, 返回新副本 id (-1 = 源不存在)
    @discardableResult
    func copyPeriodTable(sourceId: Int64) -> Int64 {
        return (try? repo.copyPeriodTable(sourceId: sourceId)) ?? -1
    }

    /// 2026-09-23 症状3修复: 仅写课程表元数据, 不动绑定关系。
    @discardableResult
    func updateTableMetadata(_ table: TimeTableEntity, writeTimeDomain: Bool = false,
                             onFinish: () -> Void = {}, onFailure: (String) -> Void = { _ in }) -> Bool {
        performTableSave({ try repo.updateTableMetadata(table, writeTimeDomain: writeTimeDomain) },
                         onFinish: onFinish, onFailure: onFailure)
    }

    /// 2026-09-23 症状3修复: 元数据 + 共享作息表内容, 单事务原子双写。
    @discardableResult
    func updateTableMetadataWithPeriodTable(table: TimeTableEntity, periodTable: PeriodTableEntity,
                                           onFinish: () -> Void = {}, onFailure: (String) -> Void = { _ in }) -> Bool {
        performTableSave({ try repo.updateTableMetadataWithPeriodTable(table: table, periodTable: periodTable) },
                         onFinish: onFinish, onFailure: onFailure)
    }

    /// 2026-09-23 症状3修复: 元数据 + 换绑/解绑(+目标作息表内容), 单事务原子完成。
    @discardableResult
    func updateTableMetadataAndBind(
        table: TimeTableEntity,
        periodTableId: Int64?,
        periodContent: PeriodTableEntity? = nil,
        onFinish: () -> Void = {},
        onFailure: (String) -> Void = { _ in }
    ) -> Bool {
        performTableSave({ try repo.updateTableMetadataAndBind(table: table, periodTableId: periodTableId, periodContent: periodContent) },
                         onFinish: onFinish, onFailure: onFailure)
    }

    /// issue#28 P3: 保存课表编辑 — timeJson 变更时课程节次按绝对时间自适应
    @discardableResult
    func updateTableRemappingCourses(_ table: TimeTableEntity, onFinish: () -> Void = {},
                                    onFailure: (String) -> Void = { _ in }) -> Bool {
        performTableSave({ try repo.updateTableRemappingCourses(table) }, onFinish: onFinish, onFailure: onFailure)
    }

    /// 用户确认删除后冻结绑定课表的当前作息。
    @discardableResult
    func deletePeriodTable(id: Int64) -> Bool {
        return (try? repo.deletePeriodTable(id, onlyIfUnbound: false)) ?? false
    }

    /// 丢弃一个从未保存过的新建时间节次表(残留清理; 不走删除守卫)。
    func discardNewPeriodTable(id: Int64) {
        _ = try? repo.deletePeriodTable(id)
    }

    /// issue#40: 全库课程(保存预览用) — 预览须覆盖所有绑定表的课。
    func getAllCoursesOnce() -> [CourseEntity] {
        return (try? repo.getAllCourses()) ?? []
    }

    /// Editing a nonselected table still needs its complete course spans for reorder validation.
    func getCoursesForEditing(_ tableId: Int64) throws -> [CourseEntity] {
        try repo.getCourses(tableId)
    }

    /// 删表确认要告知会一并删除多少课程: 按被删课表查库, 与主页当前选中哪张表无关。
    func courseCountForDeletion(tableId: Int64) -> Int {
        // ← 对齐安卓 #566: 删表提示按课程名合并计数, 不是安排行数。
        groupCoursesForList((try? repo.getCourses(tableId)) ?? []).count
    }

    /// v1.0.56 T9: 全局唯一名预填用 — 课表名 + 作息表名。
    func getAllTableNamesOnce() -> [String] {
        return ((try? repo.getAllTables()) ?? []).map { $0.name }
    }
    func getAllPeriodTableNamesOnce() -> [String] {
        return ((try? repo.getAllPeriodTables()) ?? []).map { $0.name }
    }
}
