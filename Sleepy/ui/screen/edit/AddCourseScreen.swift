// AddCourseScreen.swift — ← ui/screen/edit/AddCourseScreen.kt (1857 行, 逐段翻译, GPL-3.0)
// 新建/编辑课程: 基本信息(名/别名 issue#26)+周次范围+多时段 block(标准节次 / 非常规节次 issue#23 /
// 非常规时间覆盖 + 时长反推)+校验(空名/天数/正数/时间格式/时段重叠)+保存(编辑=行级 diff, 新建=共享
// groupId)+删除组。HSV 调色盘(SV 面板+色相条)。边缘槽位暂存串接(pendingEdgeInserts/Edits)。

import SwiftUI
import Combine

// ← MeetingBlockDraft(SnapshotStateList → 值类型 + Binding 回写)
// 2026-10 对齐: 删除遗留 `mode: MeetingInputMode` — 原版本 1.0.61 在旧 ByClock 并入
// isIrregularTime 开关时已移除该字段 (kt L127-181 无 mode); 开关 OFF 分支不再置 mode,
// 卡形态只由 isIrregularNode / isIrregularTime 两个开关决定 (issue#23 §4)。
struct MeetingBlockDraft: Identifiable {
    var id: Int
    var days: Set<Int>
    var startNode: Int
    var step: Int
    var startTime: String
    var endTime: String
    var startWeek: Int
    var endWeek: Int
    var weekType: Int
    /// 按周次模式 (weekType=3) 的显式周集合, 取值 1..maxWeek; 其余模式忽略。
    var selectedWeeks: Set<Int> = []
    /// issue#22: 老师/地点/备注/颜色下沉到每时段独立编辑 — 同名同周次不同地点不再相互覆盖
    var room: String = ""
    var teacher: String = ""
    var note: String = ""
    var color: String = ""
    var colorMode: Int = CourseColorMode.GROUP
    /// issue#23 逐卡: 绑定边缘槽位 (0/-1/N+1…); true 时位置=selectedEdgeNode, step 锁 1
    var isIrregularNode: Bool = false
    var selectedEdgeNode: Int = 0
    /// issue#23 逐卡: 本卡覆盖起止时间 (与落库 ownTime 同值, §5 契约); 旧 ByClock 并入此开关
    var isIrregularTime: Bool = false
    /// issue#23 §2.4 B 规则: 持续时长(分钟)文本 — 改起止重算, 改时长反推结束
    var durationText: String = ""
    var clamped: Bool = false
    var fixedDate: String? = nil
    var isExpanded: Bool = false
    /// Opening values stay fixed while editing; new blocks have no ghost baseline.
    private(set) var initialStartNode: Int? = nil
    private(set) var initialStep: Int? = nil
    private(set) var initialStartWeek: Int? = nil
    private(set) var initialEndWeek: Int? = nil
    var blankSignature: String? = nil

    func savedSignature() -> String {
        let daysKey = days.sorted().map(String.init).joined(separator: ",")
        let weeksKey = selectedWeeks.sorted().map(String.init).joined(separator: ",")
        return "\(daysKey)|\(startNode)|\(step)|\(startTime)|\(endTime)|\(startWeek)|\(endWeek)|\(weekType)|\(weeksKey)|\(room)|\(teacher)|\(note)|\(color)|\(colorMode)|\(isIrregularNode)|\(selectedEdgeNode)|\(isIrregularTime)|\(fixedDate ?? "")"
    }

    /// ← 原 `irregularOptionsExpanded by mutableStateOf(isIrregularNode || isIrregularTime)`:
    /// 非常规选项折叠栏 — 编辑已启用任一非常规项的卡时自动展开, 否则默认收起
    /// (普通课程主路径不被"非常规"字样干扰)。计算属性 = 构造派生语义, 可直测。
    var shouldExpandIrregularOptions: Bool { isIrregularNode || isIrregularTime }

    /// §3.3 契约: 本卡生效起止 = 覆盖值 / 槽位默认 / 标准节次时间, 单一出口
    func effectiveRange(timeJson: String) -> (String, String)? {
        TimeTableUtils.effectiveCourseTime(
            isIrregularTime: isIrregularTime,
            startTime: startTime,
            endTime: endTime,
            startNode: isIrregularNode ? selectedEdgeNode : startNode,
            step: isIrregularNode ? 1 : step,
            timeJson: timeJson)
    }
}

/// issue#23 逐卡: 「新建槽位」暂存 — 保存课程成功后串接写回课表 timeJson
struct PendingEdgeInsert {
    let edgeClass: TimeTableUtils.EdgeClass
    let node: Int
    let start: String
    let end: String
    var ownerBlockId: Int = 0
}

/// issue#23 逐卡: 已有槽位默认时间编辑暂存
struct EdgeSlotEdit {
    let node: Int
    let start: String
    let end: String
}

/// issue#23 逐卡: 「新建槽位」确认弹层的目标 — 哪张卡片选择了哪个候选
struct NewSlotTarget: Identifiable {
    let id = UUID()
    let blockIndex: Int
    let candidate: TimeTableUtils.EdgeCandidate
}

/// issue#23 逐卡: 已有槽位默认时间编辑弹层的目标
struct SlotEditTarget: Identifiable {
    let id = UUID()
    let node: Int
    let start: String
    let end: String
}

struct ValidationIssue {
    let blockId: Int?
    let message: String
}

/// 课程编辑页与根导航之间的未保存状态: 深链要关掉编辑页时, 把跳转暂存在这里等确认。
final class CourseEditorLeaveGuard: ObservableObject {
    var isDirty = false
    @Published var pendingLeave: (() -> Void)?

    func reset() {
        isDirty = false
        pendingLeave = nil
    }
}

/// 有未保存改动时拦住侧滑返回与下滑关闭, 并统一承接返回和深链的放弃确认。
private struct CourseDiscardGuard: ViewModifier {
    let isDirty: Bool
    let leaveGuard: CourseEditorLeaveGuard?
    @Binding var isConfirming: Bool
    let onDismiss: () -> Void

    private var externalLeaveRequests: AnyPublisher<Void, Never> {
        guard let leaveGuard else { return Empty().eraseToAnyPublisher() }
        return leaveGuard.$pendingLeave.filter { $0 != nil }.map { _ in () }.eraseToAnyPublisher()
    }

    func body(content: Content) -> some View {
        content
            .onAppear { leaveGuard?.isDirty = isDirty }
            .onChange(of: isDirty) { leaveGuard?.isDirty = $0 }
            .onReceive(externalLeaveRequests) { isConfirming = true }
            .interactiveDismissDisabled(isDirty)
            .sleepyNavigationBackDisabled(isDirty)
            .sleepyConfirmDialog(
                isPresented: $isConfirming,
                title: L10n.format("theme_editor_discard_confirm"),
                titleIdentifier: "confirm_course_discard",
                message: nil,
                confirmText: L10n.format("theme_editor_discard"),
                destructive: true,
                onCancel: { leaveGuard?.pendingLeave = nil },
                onConfirm: discard)
    }

    private func discard() {
        guard let leave = leaveGuard?.pendingLeave else { return onDismiss() }
        leaveGuard?.reset()
        leave()
    }
}

struct AddCourseScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @ObservedObject var viewModel: ScheduleViewModel
    let onDismiss: () -> Void
    let onSaved: () -> Void
    var editingCourse: CourseEntity? = nil
    var initialSlot: CourseAddSlot? = nil
    var targetTableId: Int64? = nil
    var leaveGuard: CourseEditorLeaveGuard? = nil

    @State private var loadedForId: Int64 = -1
    /// 载入完成时的表单快照, 用来判断有没有未保存的改动。
    @State private var baselineSignature: String? = nil
    @State private var showDiscardConfirm = false
    @State private var adoptedEditingCourse: CourseEntity? = nil
    @State private var courseNameFocusTrigger = 0
    @State private var showsFullQuickAdd = false
    @State private var courseName = ""
    /// issue#26: 课程别名(可选) — 空串 = 处处显示原名; 组级属性, 编辑页保存时整组覆盖
    @State private var courseAlias = ""
    @State private var startWeek = 1
    @State private var endWeek = 16
    @State private var validationIssues: [ValidationIssue] = []
    @State private var meetingBlocks: [MeetingBlockDraft] = []
    // 进页面要自动展开并滚到的那张卡(← 原版本 pendingLanding/landingBlockIndex)。
    // iOS 的分组回填是同步函数(loadIfNeeded/adoptExistingCourse 直接返回结果, 不经协程
    // 挂起), 没有原版本"查询提前结束导致 effect 被重启取消"那条竞态, 落地只需要在
    // meetingBlocks 刷新后滚一次; 消费后置空, 之后用户自己拖动不会被拽回去。
    @State private var pendingLandingBlockId: Int? = nil
    @State private var showDeleteConfirm = false
    // 改组色弹层状态(issue#22 spec §6.2 恢复): 编辑模式才有组色源, 新建模式无组
    @State private var showGroupColorPicker = false
    // 组色源色值: 同组 colorMode=GROUP 中 id 最小行的 color — UI 显示 + 改组色弹层初值
    @State private var groupSourceColorHex = ""
    // 本次编辑是否显式改动过组色: nil = 未动; "" = 显式恢复默认(自动); "#FF..." = 新自定义色
    @State private var draftGroupColorHex: String? = nil
    // 改组色两段式: 调色盘选中 → 暂存 → 确认对话框(spec §6.3)→ 落库
    @State private var pendingGroupColorHex: String? = nil
    @State private var showConflictConfirm = false
    @State private var pendingConflictDetails: [String] = []
    @State private var groupLoaded = false
    @State private var editorContext: CourseEditorContext? = nil
    // issue#23 逐卡: 边缘槽位暂存 + 三个弹层目标
    @State private var pendingEdgeInserts: [PendingEdgeInsert] = []
    @State private var pendingEdgeEdits: [EdgeSlotEdit] = []
    // ← 2026-09-23 对齐 原版本 state.effectiveCurrentTable: 水合后的节次时间域(绑定解算后),
    // loadIfNeeded 写入, effectiveTimeJson/保存写回读取。currentTable.timeJson 兼容列
    // 在绑定共享作息表时可能过期, 禁止直接当节次时间域用。
    @State private var hydratedTimeJson: String = TimeTableUtils.DEFAULT_TIME_JSON
    @State private var hydratedPeriodTableId: Int64? = nil
    @State private var edgePickTargetIndex: Int? = nil
    @State private var newSlotTarget: NewSlotTarget? = nil
    @State private var slotEditTarget: SlotEditTarget? = nil

    private var effectiveEditingCourse: CourseEntity? { editingCourse ?? adoptedEditingCourse }

    private var draftSignature: String {
        Self.draftSignature(name: courseName, alias: courseAlias, startWeek: startWeek, endWeek: endWeek,
                            blocks: meetingBlocks, groupColor: draftGroupColorHex,
                            edgeInserts: pendingEdgeInserts, edgeEdits: pendingEdgeEdits)
    }

    private var isDirty: Bool { baselineSignature.map { $0 != draftSignature } ?? false }

    static func draftSignature(name: String, alias: String, startWeek: Int, endWeek: Int,
                               blocks: [MeetingBlockDraft], groupColor: String?,
                               edgeInserts: [PendingEdgeInsert] = [], edgeEdits: [EdgeSlotEdit] = []) -> String {
        var parts = [name, alias, String(startWeek), String(endWeek), groupColor ?? "-"]
        parts += blocks.map { $0.savedSignature() }
        parts += edgeInserts.map { "insert|\($0.node)|\($0.start)|\($0.end)" }
        parts += edgeEdits.map { "edit|\($0.node)|\($0.start)|\($0.end)" }
        return parts.joined(separator: "\u{1F}")
    }

    private func requestBack() {
        if isDirty { showDiscardConfirm = true } else { onDismiss() }
    }

    private var sameNameCourse: CourseEntity? {
        guard effectiveEditingCourse == nil else { return nil }
        return Self.findSameNameCourse(viewModel.state.courses, courseName: courseName)
    }

    private var canSave: Bool {
        groupLoaded && !courseName.trimmingCharacters(in: .whitespaces).isEmpty && !meetingBlocks.isEmpty && sameNameCourse == nil
    }

    private var maxWeek: Int { min(30, max(1, editorContext?.table.maxWeek ?? 30)) }

    // ← 原 conflict AlertDialog 正文: "• " 前缀行, 最多 6 条, 多余折叠提示
    private var conflictDetailMessage: String {
        var lines = pendingConflictDetails.prefix(6).map { "• \($0)" }
        if pendingConflictDetails.count > 6 {
            lines.append(L10n.format("more_unexpanded", pendingConflictDetails.count - 6))
        }
        return lines.joined(separator: "\n")
    }

    /// ← 对齐安卓 AlertDialog text: Row(色块 + hex/自动文案) 在上, 影响说明文字在下;
    /// 色块由 groupColorConfirmDialog(_:) 另画, 这里只出说明文字那一段。
    private var groupColorConfirmMessage: String { L10n.format("group_color_confirm_msg") }

    /// 改组色确认弹窗: 色块预览 + hex/自动文案 + 影响说明, OK/取消两键(← 对齐安卓同名弹窗)。
    private func groupColorConfirmDialog(_ hex: String) -> some View {
        let label = Self.groupColorDisplayLabel(hex)
        return CenteredPickerDialog(
            title: L10n.format("group_color_confirm_title"),
            titleIdentifier: "confirm_group_color",
            onDismiss: { pendingGroupColorHex = nil },
            footer: AnyView(
                DialogActionButtons(
                    confirmText: L10n.format("ok"),
                    onConfirm: {
                        pendingGroupColorHex = nil
                        confirmGroupColor(hex)
                    },
                    dismissText: L10n.t("cancel"),
                    onDismiss: { pendingGroupColorHex = nil },
                    confirmIdentifier: "confirm_dialog_confirm",
                    dismissIdentifier: "confirm_dialog_cancel")
            )
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    GroupColorSwatch(hex: hex)
                    Text(label)
                        .font(SleepyTypography.bodySmall)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                Text(groupColorConfirmMessage)
                    .font(SleepyTypography.bodySmall)
                    .foregroundColor(colors.onSurfaceVariant)
            }
        }
    }

    /// issue#9/issue#23: 生效时间表 = 课表 timeJson + 本次会话暂存的新建槽位 + 槽位时间编辑。
    /// 候选集合/槽位时间展示/校验/落库全部以它为唯一依据。
    /// base 用水合域 (state.effectiveCurrentTable): 绑定共享作息表时兼容列可能已过期。
    private var effectiveTimeJson: String {
        let base = hydratedTimeJson
        var json = base
        for insert in pendingEdgeInserts {
            json = TimeTableUtils.insertEdgeNode(timeJson: json, edgeClass: insert.edgeClass,
                                                 start: insert.start, end: insert.end)
        }
        for edit in pendingEdgeEdits {
            json = TimeTableUtils.updateEdgeNodeTimes(timeJson: json, node: edit.node,
                                                      start: edit.start, end: edit.end)
        }
        return json
    }

    var body: some View {
        let state = viewModel.state
        let compactSlot = editingCourse == nil && !showsFullQuickAdd ? initialSlot : nil

        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format(compactSlot != nil ? "occurrence_add_title" :
                                               (editingCourse != nil ? "edit_course" : "create_course")),
                           onBack: requestBack)
            if let slot = compactSlot {
                compactCourseForm(slot)
            } else {
                fullCourseForm(currentTable: editorContext?.table)
            }
        }
        .background(colors.background)
        .onAppear { loadIfNeeded(state: state) }
        .modifier(CourseDiscardGuard(isDirty: isDirty, leaveGuard: leaveGuard,
                                     isConfirming: $showDiscardConfirm, onDismiss: onDismiss))
        .onChange(of: editingCourse?.id) { _ in loadIfNeeded(state: viewModel.state) }
        .onChange(of: targetTableId) { _ in
            loadedForId = -1
            loadIfNeeded(state: viewModel.state)
        }
        .onChange(of: initialSlot) { _ in
            loadedForId = -1
            loadIfNeeded(state: viewModel.state)
        }
        // 改组色弹层(issue#22 spec §6.2/§6.3 恢复): 调色盘 + 全组影响确认。
        // 新建/编辑两种模式都会弹(基础信息卡的「改组色」按钮两种模式下都在, 见下方
        // GroupColorSection 的调用条件 !meetingBlocks.isEmpty, 不看 editingCourse) ——
        // 对齐安卓 GroupColorSection 同一行为, 新建课程页同样可以先定组色, 创建时写入。
        .sheet(isPresented: $showGroupColorPicker) {
            NativeColorPicker(initialHex: groupSourceColorHex.isEmpty ? "#FF6750A4" : groupSourceColorHex, requiresConfirmation: true) { hex in
                showGroupColorPicker = false
                pendingGroupColorHex = hex
            }
        }
        // ← 对齐安卓确认弹窗的色块预览(Row { GroupColorSwatch + hex/自动文案 } 在说明文字之上):
        // 通用的 sleepyConfirmDialog 只接受纯文字 message, 没有色块预览, 这里改用
        // CenteredPickerDialog 自带内容槽直接画色块, 补回这一处可见的差异。
        .centeredDialog(isPresented: Binding(
            get: { pendingGroupColorHex != nil },
            set: { if !$0 { pendingGroupColorHex = nil } }
        )) {
            if let hex = pendingGroupColorHex {
                groupColorConfirmDialog(hex)
            }
        }
        .sleepyConfirmDialog(
            isPresented: $showDeleteConfirm,
            title: L10n.format("confirm_delete"),
            titleIdentifier: "confirm_course_delete",
            message: L10n.format("delete_course_confirm", effectiveEditingCourse?.courseName ?? ""),
            confirmText: L10n.format("delete"),
            destructive: true,
            onConfirm: {
                do {
                    guard let editorContext else { throw ScheduleRepository.TableEditSaveError.invalidCourseDraft }
                    try editorContext.deleteGroup(repository: ScheduleRepository(AppDatabase.getShared()))
                    onSaved()
                } catch {
                    validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("table_reminder_save_failed"))]
                }
            })
        .sleepyConfirmDialog(
            isPresented: $showConflictConfirm,
            title: L10n.format("conflict_detail_title"),
            titleIdentifier: "confirm_course_conflict",
            message: conflictDetailMessage,
            confirmText: L10n.format("conflict_detail_save_anyway"),
            cancelText: L10n.format("conflict_detail_go_back"),
            onConfirm: { save(forceAfterConflict: true) })
        // A single presenter keeps the candidate → new-slot transition inside the same dialog.
        .centeredDialog(isPresented: Binding(
            get: { edgePickTargetIndex != nil || newSlotTarget != nil || slotEditTarget != nil },
            set: { if !$0 {
                edgePickTargetIndex = nil
                newSlotTarget = nil
                slotEditTarget = nil
            } }
        )) {
            if let target = newSlotTarget {
                NewEdgeSlotDialog(candidate: target.candidate,
                    onConfirm: { start, end in
                        let c = target.candidate
                        pendingEdgeInserts.append(PendingEdgeInsert(
                            edgeClass: c.edgeClass, node: c.node, start: start, end: end,
                            ownerBlockId: meetingBlocks.indices.contains(target.blockIndex)
                                ? meetingBlocks[target.blockIndex].id : 0))
                        if meetingBlocks.indices.contains(target.blockIndex) {
                            meetingBlocks[target.blockIndex].isIrregularNode = true
                            meetingBlocks[target.blockIndex].selectedEdgeNode = c.node
                        }
                        newSlotTarget = nil
                    },
                    onDismiss: { newSlotTarget = nil })
                    .id(target.id)
            } else if let target = slotEditTarget {
                SlotEditDialog(node: target.node, initialStart: target.start, initialEnd: target.end,
                    onConfirm: { s, e in
                        pendingEdgeEdits.removeAll { $0.node == target.node }
                        pendingEdgeEdits.append(EdgeSlotEdit(node: target.node, start: s, end: e))
                        slotEditTarget = nil
                    },
                    onDismiss: { slotEditTarget = nil })
                    .id(target.id)
            } else if let index = edgePickTargetIndex {
                EdgeCandidatePickerDialog(
                    candidates: TimeTableUtils.edgeCandidates(effectiveTimeJson),
                    onPickExisting: { node in
                        if meetingBlocks.indices.contains(index) {
                            meetingBlocks[index].isIrregularNode = true
                            meetingBlocks[index].selectedEdgeNode = node
                        }
                        edgePickTargetIndex = nil
                    },
                    onPickNew: { candidate in
                        newSlotTarget = NewSlotTarget(blockIndex: index, candidate: candidate)
                        edgePickTargetIndex = nil
                    },
                    onDismiss: { edgePickTargetIndex = nil })
            }
        }
    }

    private func fullCourseForm(currentTable: TimeTableEntity?) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: SettingsLayout.cardGap) {
                Spacer().frame(height: 4)

                if !validationIssues.isEmpty {
                    ValidationCard(issues: validationIssues)
                }

                basicInfoCard
                weekRangeCard

                // 上课时段标题 — 列表自带 cardGap, 这里再补到分组间距(sectionGap)
                SectionHeader(title: L10n.format("meeting_slots"),
                              subtitle: L10n.format("meeting_slots_sub"))
                    .padding(.horizontal, SettingsLayout.cardInset)
                    .padding(.top, SettingsLayout.sectionGap - SettingsLayout.cardGap)

                ForEach(Array(meetingBlocks.enumerated()), id: \.element.id) { index, block in
                    MeetingBlockEditor(
                        title: L10n.format("slot_n", index + 1),
                        table: currentTable,
                        block: bindingForBlock(withId: block.id),
                        maxStd: TimeTableUtils.maxStandardNode(effectiveTimeJson),
                        maxWeek: maxWeek,
                        timeJson: effectiveTimeJson,
                        canRemove: meetingBlocks.count > 1,
                        issues: validationIssues.filter { $0.blockId == block.id }.map { $0.message },
                        groupSourceColorHex: groupSourceColorHex,
                        onRemove: { removeBlock(withId: block.id) },
                        onPickEdge: { edgePickTargetIndex = index },
                        onEditSlot: { node, s, e in slotEditTarget = SlotEditTarget(node: node, start: s, end: e) },
                        onDeselectEdge: { released in deselectEdge(from: index, released: released) })
                        .id(block.id)
                }

                // 新增时段按钮 (← 原版本: LazyColumn 独立 item, spacing 14)
                Button {
                    let nextId = (meetingBlocks.map(\.id).max() ?? 0) + 1
                    var newBlock = MeetingBlockDraft(
                        id: nextId, days: [2],
                        startNode: 3, step: 2, startTime: "10:00", endTime: "11:40",
                        // ← 原版本: 新卡默认固定 1..16, 不做 min/max 交换 (周次卡顶部值
                        // 经「应用到全部时段」显式下发, 倒挂交 slot_week_order 校验)
                        startWeek: 1, endWeek: 16, weekType: 0, isExpanded: true)
                    newBlock.blankSignature = newBlock.savedSignature()
                    meetingBlocks.append(newBlock)
                } label: {
                    HStack(spacing: 8) {
                        AndroidMaterialIcon(name: .add, size: 24)
                        Text(L10n.format("add_slot"))
                    }
                    .font(SleepyTypography.labelLarge)
                    .foregroundColor(colors.onSecondaryContainer)
                    .frame(maxWidth: .infinity)
                    .frame(height: style == .liquidGlass ? nil : 48)
                    .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.secondaryContainer, prominent: true)
                }
                .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
                .tint(colors.secondaryContainer)
                .accessibilityIdentifier("course_add_slot")

                // 保存
                Button(action: { save() }) {
                    HStack(spacing: 8) {
                        AndroidMaterialIcon(name: .check, size: 24)
                        Text(L10n.format(effectiveEditingCourse != nil ? "save_course" : "create_course_btn"))
                    }
                    .font(SleepyTypography.labelLarge)
                    .foregroundColor(colors.onPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: style == .liquidGlass ? nil : 48)
                    .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.primary, prominent: true)
                }
                .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
                .tint(colors.primary)
                .disabled(!canSave)
                .accessibilityIdentifier("course_save")

                // 删除(编辑模式)
                if editingCourse != nil {
                    Button(action: { showDeleteConfirm = true }) {
                        HStack(spacing: 8) {
                            AndroidSettingsIcon(name: .delete, size: 24)
                            Text(L10n.format("delete_course"))
                        }
                        .font(SleepyTypography.labelLarge)
                        .foregroundColor(colors.onErrorContainer)
                        .frame(maxWidth: .infinity)
                        .frame(height: style == .liquidGlass ? nil : 48)
                        .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.errorContainer, prominent: true)
                    }
                    .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                    .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
                    .tint(colors.errorContainer)
                    .disabled(!groupLoaded)
                    .accessibilityIdentifier("course_delete")
                }

                Spacer().frame(height: 32)
            }
            .padding(.horizontal, 16)
        }
        // 进页面落地: 自动展开的那张卡同时滚到可见(← 原版本 pendingLanding 效果的落点)。
        // 一次性消费: 滚完即清空, 之后用户自己怎么拖都不会被拽回去。
        .onChange(of: pendingLandingBlockId) { target in
            guard let target else { return }
            withAnimation { proxy.scrollTo(target, anchor: .top) }
            pendingLandingBlockId = nil
        }
        .onAppear {
            if let target = pendingLandingBlockId {
                withAnimation { proxy.scrollTo(target, anchor: .top) }
                pendingLandingBlockId = nil
            }
        }
        }
    }

    private func compactCourseForm(_ slot: CourseAddSlot) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !validationIssues.isEmpty {
                        ValidationCard(issues: validationIssues)
                    }
                    if let table = editorContext?.table, let first = meetingBlocks.first {
                        let block = bindingForBlock(withId: first.id)
                        Text(quickAddSummary(slot, table: table))
                            .foregroundColor(colors.onSurfaceVariant)
                            .sleepyScaledFont(14, relativeTo: .subheadline)
                            .accessibilityIdentifier("course_quick_add_summary")
                        FieldTextField(text: $courseName, label: L10n.format("course_name_required"),
                                       isError: sameNameCourse != nil, focusTrigger: courseNameFocusTrigger)
                        if let existing = sameNameCourse {
                            SameNameCoursePrompt(
                                onRename: { courseNameFocusTrigger += 1 },
                                onModifyExisting: { adoptExistingCourse(existing) })
                        }
                        FieldTextField(text: $courseAlias, label: L10n.format("course_alias"))
                        FieldTextField(text: block.teacher, label: L10n.format("course_teacher"))
                        FieldTextField(text: block.room, label: L10n.format("course_room"))
                        CourseNoteField(text: block.note)
                        ColorSection(block: block, groupSourceColorHex: groupSourceColorHex)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceContainer, in: RoundedRectangle(cornerRadius: SleepyShapes.extraLarge))
                .padding(16)
            }
            VStack(spacing: 8) {
                compactAction(L10n.format("save_course"), prominent: true) {
                    ImportSheet.dismissKeyboard()
                    save()
                }
                .disabled(!canSave)
                .accessibilityIdentifier("course_save")

                compactAction(L10n.format("occurrence_add_more"), prominent: false) {
                    ImportSheet.dismissKeyboard()
                    showsFullQuickAdd = true
                }
                .disabled(!groupLoaded)
                .accessibilityIdentifier("course_quick_add_more")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func quickAddSummary(_ slot: CourseAddSlot, table: TimeTableEntity) -> String {
        let date = CourseOccurrences.date(startDate: table.startDate, week: slot.week, day: slot.day)
            .map(HolidayTransferOps.dayKey) ?? L10n.format("schedule_week_prefix", slot.week)
        let nodes = slot.step == 1 ? String(slot.node) : "\(slot.node)-\(slot.node + slot.step - 1)"
        return "\(date) · \(DateUtils.localizedDay(slot.day)) · \(L10n.format("course_node_format", nodes))"
    }

    private func compactAction(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        let tint = prominent ? colors.primary : colors.secondaryContainer
        return Button(action: action) {
            Text(title)
                .font(SleepyTypography.labelLarge)
                .foregroundColor(prominent ? colors.onPrimary : colors.onSecondaryContainer)
                .frame(maxWidth: .infinity, minHeight: 44)
                .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: tint, prominent: true)
        }
        .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
        .tint(tint)
    }

    /// §2.3 槽位复用: 关闭非常规节次时, 无他卡引用的 owned 暂存槽位回收
    private func deselectEdge(from index: Int, released: Int) {
        guard meetingBlocks.indices.contains(index) else { return }
        let blockId = meetingBlocks[index].id
        pendingEdgeInserts.removeAll { ins in
            ins.ownerBlockId == blockId && ins.node == released &&
                !meetingBlocks.contains { o in
                    o.id != blockId && o.isIrregularNode && o.selectedEdgeNode == released
                }
        }
    }

    // ← 基本信息
    private var basicInfoCard: some View {
        CardSection(title: L10n.format("course_basic_info"),
                    subtitle: L10n.format("course_basic_info_sub")) {
            VStack(spacing: 12) {
                FieldTextField(text: $courseName, label: L10n.format("course_name_required"),
                               isError: sameNameCourse != nil, focusTrigger: courseNameFocusTrigger)
                if let existing = sameNameCourse {
                    SameNameCoursePrompt(
                        onRename: { courseNameFocusTrigger += 1 },
                        onModifyExisting: { adoptExistingCourse(existing) })
                }
                // issue#26: 别名输入(可选) — 空 = 原名; 语义是"展示名", 不参与身份/匹配
                FieldTextField(text: $courseAlias, label: L10n.format("course_alias"))
                // 组色 — 前置课程级色源 (2026-09-15 用户令二次修正): 基础信息卡
                // 只放整组组色编辑; 各时段卡保留自己的颜色行(见 ColorSection)
                if !meetingBlocks.isEmpty {
                    GroupColorSection(groupSourceColorHex: groupSourceColorHex,
                                      onChangeGroupColor: { showGroupColorPicker = true },
                                      onResetGroupColor: { pendingGroupColorHex = "" })
                }
                // issue#22: teacher/room/note/color 已下沉到每个 MeetingBlockDraft(同名多地点独立编辑)
            }
        }
    }

    // ← 周次范围
    private var weekRangeCard: some View {
        CardSection(title: L10n.format("week_range"),
                    subtitle: L10n.format("week_range_sub")) {
            let shown = IntSliderRange(start: startWeek, end: endWeek, minimum: 1, maximum: maxWeek)
            IntRangeSlider(summary: Self.weekRangeSummary(shown), minValue: 1, maxValue: maxWeek,
                startValue: shown.start, endValue: shown.end,
                onValueChange: { startWeek = $0; endWeek = $1 },
                initialStart: editorContext?.editingCourse?.startWeek,
                initialEnd: editorContext?.editingCourse?.endWeek,
                startLabel: L10n.format("start_week"), endLabel: L10n.format("end_week"),
                identifier: "course_week_range")
            HStack(spacing: 12) {
                NumberStepperField(label: L10n.format("start_week"), value: $startWeek, minV: 1, maxV: 30)
                    .frame(maxWidth: .infinity)
                NumberStepperField(label: L10n.format("end_week"), value: $endWeek, minV: 1, maxV: 30)
                    .frame(maxWidth: .infinity)
            }
            // ← 原版本 周次卡内「显式应用」按钮 (无图标, regularHeight 48, 卡内 spacing 12)
            // 原样下发起止周次 (倒挂由 slot_week_order 校验拦截), 不做静默 min/max 交换
            Button {
                for index in meetingBlocks.indices {
                    meetingBlocks[index].startWeek = startWeek
                    meetingBlocks[index].endWeek = endWeek
                }
            } label: {
                Text(L10n.format("apply_to_all_slots"))
                    .font(SleepyTypography.labelLarge)
                    .foregroundColor(colors.onSecondaryContainer)
                    .frame(maxWidth: .infinity)
                    .frame(height: style == .liquidGlass ? nil : 48)
                    .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.secondaryContainer, prominent: true)
            }
            .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
            .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
            .tint(colors.secondaryContainer)
            .accessibilityIdentifier("course_apply_to_all_slots")
        }
    }

    /// 按 **block id** 定位的绑定 —— 不按下标。
    ///
    /// 根因(2026-10-31): 旧实现 `bindingForBlock(at: index)` 的 getter/setter 直接
    /// `meetingBlocks[index]`。删除时段时数组收缩, 但 SwiftUI 正在消失的卡片的
    /// `Switch.updateUIView` / 子视图 getter 仍会读这个绑定 ⇒ `Array._checkSubscript`
    /// 越界 ⇒ `EXC_BREAKPOINT` (SIGTRAP) 闪退(见 .ips 回溯)。
    ///
    /// 改为按 id 查找后, 数组收缩与视图更新顺序不再影响取数: 找不到就返回占位稿
    /// (只读语义), 写入则丢弃 —— 删除动作本身不会因回写而崩溃。
    private func bindingForBlock(withId id: Int) -> Binding<MeetingBlockDraft> {
        Binding(
            get: {
                meetingBlocks.first(where: { $0.id == id })
                    ?? MeetingBlockDraft(id: id, days: [], startNode: 1, step: 2,
                                         startTime: "", endTime: "", startWeek: 1, endWeek: 1, weekType: 0)
            },
            set: { newValue in
                guard let idx = meetingBlocks.firstIndex(where: { $0.id == id }) else { return }
                meetingBlocks[idx] = newValue
            })
    }

    /// 删除指定 id 的时段(按 id, 不按下标 —— 删除时数组会收缩, 下标可能已失效)。
    private func removeBlock(withId id: Int) {
        meetingBlocks.removeAll { $0.id == id }
        if let i = edgePickTargetIndex, !meetingBlocks.indices.contains(i) {
            edgePickTargetIndex = nil
        }
    }

    // ← remember(editingCourse?.id) 初始状态 + 编辑模式查同 groupId 回填多 block
    private func loadIfNeeded(state: ScheduleState) {
        let key = editingCourse?.id ?? 0
        guard loadedForId != key else { return }
        loadedForId = key
        defer { baselineSignature = draftSignature }
        adoptedEditingCourse = nil
        showsFullQuickAdd = false
        groupLoaded = false
        editorContext = nil
        groupSourceColorHex = ""
        // ← kt L356 remember(editingCourse?.id): 组色草稿按课程键控 — 切课程时上一门课的
        // 草稿/待确认色不得泄漏进这一门课的保存(同名课程模式 adopt 不走本函数, 残留即显式携带)。
        draftGroupColorHex = nil
        pendingGroupColorHex = nil
        validationIssues = []
        pendingEdgeInserts = []
        pendingEdgeEdits = []
        pendingLandingBlockId = nil
        do {
            editorContext = try CourseEditorContext.load(editingCourse: editingCourse,
                targetTableId: targetTableId, initialSlot: initialSlot, selectedTableId: state.selectedTableId,
                repository: ScheduleRepository(AppDatabase.getShared()))
        } catch {
            meetingBlocks = []
            validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("edit_table_not_found"))]
            return
        }
        let source = editorContext?.editingCourse
        courseName = source?.courseName ?? ""
        courseAlias = source?.alias ?? ""
        startWeek = source?.startWeek ?? 1
        endWeek = source?.endWeek ?? 16
        var firstBlock = Self.initialMeetingBlock(source)
        firstBlock.isExpanded = source == nil
        if source == nil {
            firstBlock.blankSignature = firstBlock.savedSignature()
        }
        meetingBlocks = [firstBlock]
        hydratedTimeJson = editorContext?.table.timeJson ?? TimeTableUtils.DEFAULT_TIME_JSON
        hydratedPeriodTableId = editorContext?.table.periodTableId

        if editingCourse == nil, let initialSlot {
            guard let table = editorContext?.table, table.id == initialSlot.tableId else {
                meetingBlocks = []
                validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("edit_table_not_found"))]
                return
            }
            guard let block = Self.quickAddMeetingBlock(initialSlot, table: table) else {
                meetingBlocks = []
                validationIssues = [ValidationIssue(blockId: nil, message: L10n.format("slot_step_exceeds_max",
                    1, initialSlot.node, TimeTableUtils.maxStandardNode(hydratedTimeJson)))]
                return
            }
            startWeek = initialSlot.week
            endWeek = initialSlot.week
            var expanded = block
            expanded.isExpanded = true
            meetingBlocks = [expanded]
        }

        // LaunchedEffect(editingCourse?.groupId): 查同 groupId 分组回填
        if editingCourse != nil, let groupCourses = editorContext?.groupCourses, !groupCourses.isEmpty {
            // 组色源: 同组 colorMode=GROUP 中 id 最小行的 color (CourseColorUtil 单点)
            groupSourceColorHex = CourseColorUtil.groupSourceColorHex(groupCourses)
            // 按完整时段特征分组(保序: 原 groupBy 的 LinkedHashMap 首次出现序);
            // issue#22: room/teacher 进分组 key
            let slots = Self.groupSlotsForEdit(groupCourses)
            // issue#23 §4.3: startNode 落在边缘槽位 → 点亮该卡「非常规节次」;
            // ownTime=true → 点亮「非常规时间」并预填课程起止 (旧 ByClock 并入此开关)
            let edgeNodes = Set(TimeTableUtils.parseTimeSlotRows(
                hydratedTimeJson
            ).filter { $0.edgeClass != nil }.map { $0.node })
            var blocks: [MeetingBlockDraft] = []
            var bid = 1
            for courses in slots {
                let first = courses[0]
                let isEdge = edgeNodes.contains(first.startNode)
                var b = MeetingBlockDraft(
                    id: bid,
                    days: Set(courses.map { $0.day }),
                    startNode: first.startNode,
                    step: first.step,
                    startTime: first.startTime.isEmpty ? "08:00" : first.startTime,
                    endTime: first.endTime.isEmpty ? "09:40" : first.endTime,
                    startWeek: first.startWeek, endWeek: first.endWeek,
                    weekType: first.type,
                    selectedWeeks: first.explicitWeeks() ?? (first.type == 3 ? Set(first.startWeek...first.endWeek) : []),
                    room: first.room, teacher: first.teacher,
                    note: first.note, color: first.color,
                    colorMode: first.colorMode,
                    isIrregularNode: isEdge,
                    selectedEdgeNode: isEdge ? first.startNode : 0,
                    isIrregularTime: first.ownTime,
                    fixedDate: first.fixedDate,
                    initialStartNode: first.startNode, initialStep: first.step,
                    initialStartWeek: first.startWeek, initialEndWeek: first.endWeek)
                // §2.4: 覆盖时间的卡补派生时长文本
                if b.isIrregularTime {
                    b.durationText = String(Self.minutesBetween(b.startTime, b.endTime) ?? 0)
                    if Int(b.durationText) == 0 { b.durationText = "" }
                }
                b.isExpanded = courses.contains { $0.id == source?.id }
                // 点进来的那一行所在的卡: 进页面自动展开并滚到这里(← 原版本 findTargetBlockIndex)。
                if b.isExpanded { pendingLandingBlockId = b.id }
                blocks.append(b)
                bid += 1
            }
            meetingBlocks = blocks
        }
        groupLoaded = true
    }

    // ← 保存: 校验 → 冲突报告 → 编辑行级 diff / 新建共享 groupId + 槽位暂存写回
    /// 改组色确认: 只进编辑页草稿并在页面预览, 保存课程时随同一事务落库 (与安卓 #487 草稿语义一致);
    /// 不保存直接退出即丢弃。
    private func confirmGroupColor(_ hex: String) {
        pendingGroupColorHex = nil
        groupSourceColorHex = hex
        draftGroupColorHex = hex
    }

    /// 「在同名课程基础上修改」: 本页填过的时段、组色草稿、暂存的槽位一起带过去, 页面就地转成那门课的编辑页。
    private func adoptExistingCourse(_ existing: CourseEntity) {
        let repo = ScheduleRepository(AppDatabase.getShared())
        guard let loaded = try? CourseEditorContext.load(
            editingCourse: existing,
            targetTableId: existing.tableId,
            initialSlot: nil,
            selectedTableId: existing.tableId,
            repository: repo
        ), !loaded.groupCourses.isEmpty else {
            validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("edit_table_not_found"))]
            return
        }
        adoptedEditingCourse = loaded.editingCourse ?? existing
        editorContext = loaded
        showsFullQuickAdd = true
        courseName = existing.courseName
        courseAlias = existing.alias
        startWeek = existing.startWeek
        endWeek = existing.endWeek
        if groupSourceColorHex.isEmpty {
            groupSourceColorHex = CourseColorUtil.groupSourceColorHex(loaded.groupCourses)
        }
        let edgeNodes = Set(TimeTableUtils.parseTimeSlotRows(hydratedTimeJson)
            .filter { $0.edgeClass != nil }.map(\.node))
        let slots = Self.groupSlotsForEdit(loaded.groupCourses)
        var existingBlocks: [MeetingBlockDraft] = []
        var bid = 1
        for courses in slots {
            let first = courses[0]
            let isEdge = edgeNodes.contains(first.startNode)
            var b = MeetingBlockDraft(
                id: bid,
                days: Set(courses.map(\.day)),
                startNode: first.startNode,
                step: first.step,
                startTime: first.startTime.isEmpty ? "08:00" : first.startTime,
                endTime: first.endTime.isEmpty ? "09:40" : first.endTime,
                startWeek: first.startWeek, endWeek: first.endWeek,
                weekType: first.type,
                selectedWeeks: first.explicitWeeks() ?? (first.type == 3 ? Set(first.startWeek...first.endWeek) : []),
                room: first.room, teacher: first.teacher,
                note: first.note, color: first.color,
                colorMode: first.colorMode,
                isIrregularNode: isEdge,
                selectedEdgeNode: isEdge ? first.startNode : 0,
                isIrregularTime: first.ownTime,
                fixedDate: first.fixedDate,
                isExpanded: false,
                initialStartNode: first.startNode, initialStep: first.step,
                initialStartWeek: first.startWeek, initialEndWeek: first.endWeek)
            if b.isIrregularTime {
                b.durationText = String(Self.minutesBetween(b.startTime, b.endTime) ?? 0)
                if Int(b.durationText) == 0 { b.durationText = "" }
            }
            existingBlocks.append(b)
            bid += 1
        }
        let carried = meetingBlocks.filter { !Self.isUntouchedBlankCard($0) }.enumerated().map { offset, raw in
            var copy = raw
            copy.id = bid + offset
            copy.isExpanded = true
            copy.blankSignature = nil
            return copy
        }
        if carried.isEmpty, !existingBlocks.isEmpty {
            existingBlocks[0].isExpanded = true
        }
        meetingBlocks = existingBlocks + carried
        // 带着草稿转进来时落到带过来的第一张卡(按对象身份, 这里用新分配的 id 即可); 否则落到
        // 本课第一张回填出来的卡(← 原版本 landingBlockIndex 的 carriedFirst 分支)。
        pendingLandingBlockId = carried.first?.id ?? existingBlocks.first?.id
        validationIssues = []
    }

    private func save(forceAfterConflict: Bool = false) {
        guard groupLoaded else {
            validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("edit_table_not_found"))]
            return
        }
        let timeJson = effectiveTimeJson
        let issues = Self.validateCourseDraft(courseName: courseName, blocks: meetingBlocks,
                                              startWeek: startWeek, endWeek: endWeek,
                                              timeJson: timeJson)
        validationIssues = issues
        guard issues.isEmpty else { return }

        let repo = ScheduleRepository(AppDatabase.getShared())
        let context: CourseEditorContext
        do {
            if let loaded = editorContext {
                context = loaded
            } else {
                // Only a manual draft opened without any table may create one.
                guard editingCourse == nil, targetTableId == nil, initialSlot == nil else {
                    throw ScheduleRepository.TableEditSaveError.missingTable
                }
                let newId = viewModel.createEmptyTable()
                guard let created = try CourseEditorContext.load(editingCourse: nil,
                    targetTableId: newId, selectedTableId: nil, repository: repo) else {
                    throw ScheduleRepository.TableEditSaveError.missingTable
                }
                context = created
                editorContext = created
            }
        } catch {
            validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("table_reminder_save_failed"))]
            return
        }
        let tableId = context.table.id
        // issue#22: color/teacher/room/note 从 block 取(每时段独立); issue#26: alias 组级
        // 用户报障 2026-09-10: ownTime 课落库即反算真实节点 —
        // 裸节点消费方(今日页/小组件/详情页)不再拿到表单占位节点。
        let drafts = meetingBlocks.flatMap { block in
            block.days.sorted().map { day in
                Self.buildCourseEntity(
                    tableId: tableId, groupId: "",
                    courseName: courseName.trimmingCharacters(in: .whitespaces),
                    day: day, block: block,
                    alias: courseAlias.trimmingCharacters(in: .whitespaces),
                    timeJson: timeJson,
                    tableStartDate: context.table.startDate)
            }
        }

        // 冲突检测(新建 / 编辑同一 groupId 的草稿都不算 — 用 groupId 排除被编辑的自己)。
        // 基准 = effectiveTimeJson(含本次会话 pendingEdgeInserts/Edits, ← 原 kt L362-364);
        // 无表时 createEmptyTable 后仍检查 (原版本 同序)。
        if !forceAfterConflict {
            let storedRows: [CourseEntity]
            do {
                storedRows = try repo.getCourses(tableId).filter { effectiveEditingCourse?.groupId != $0.groupId }
            } catch {
                validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("table_reminder_save_failed"))]
                return
            }
            let stored = storedRows.map { Self.conflictLite($0.normalizeNode(timeJson: timeJson)) }
            let draftLites = drafts.map(Self.conflictLite)
            let dayNames = (1...7).map { DateUtils.localizedDay($0) }
            let transfers = AppPrefs.shared.getHolidayTransfers(tableId)
            let details: [String]
            if var table = (try? repo.getTable(tableId)),
               !transfers.isEmpty || drafts.contains(where: { $0.fixedDate != nil }) || storedRows.contains(where: { $0.fixedDate != nil }) {
                table.timeJson = timeJson
                details = CourseOccurrences.conflictDetails(drafts: drafts, stored: storedRows, table: table, transfers: transfers)
            } else {
                details = ConflictDetailReporter.draftConflictDetails(
                    drafts: draftLites, stored: stored, dayNames: dayNames, timeJson: timeJson)
                    .map { ConflictDetailReporter.formatDetail($0, template: L10n.format("conflict_detail_line")) }
            }
            if !details.isEmpty {
                pendingConflictDetails = details
                showConflictConfirm = true
                return
            }
        }

        var fixedDrafts = drafts
        for i in fixedDrafts.indices { fixedDrafts[i].tableId = tableId }
        do {
            if let eg = effectiveEditingCourse {
                for i in fixedDrafts.indices { fixedDrafts[i].groupId = eg.groupId }
            } else {
                // 新建: 所有草稿共享同一个 groupId
                let gid = UUID().uuidString
                for i in fixedDrafts.indices { fixedDrafts[i].groupId = gid }
            }
            // 保存管线组色解算(安卓 #521 kt L526-541): 新建把草稿组色写进跟随行;
            // 编辑先写草稿组色, 未改组色时再给「跟随组色却没有颜色值」的行(本次新增时段/旧遗留)
            // 回填已落库组色 — 草稿显式改色或重置为 "" 时不回填, 否则重置会被旧色抵消。
            fixedDrafts = Self.applyGroupColorPipeline(fixedDrafts,
                                                       isEditing: effectiveEditingCourse != nil,
                                                       draftGroupColorHex: draftGroupColorHex,
                                                       savedGroupColorHex: groupSourceColorHex)
            let hasStagedSlots = !pendingEdgeInserts.isEmpty || !pendingEdgeEdits.isEmpty
            let timeChange = hasStagedSlots ? ScheduleRepository.CourseTimeChange(
                expectedPeriodTableId: hydratedPeriodTableId,
                originalTimeJson: hydratedTimeJson, updatedTimeJson: timeJson) : nil
            // The repository reads the group, applies its row diff, writes staged slots
            // and the staged group color in one transaction and one undo action.
            // draftGroupColorHex == "" explicitly resets all GROUP rows back to automatic color.
            try context.save(drafts: fixedDrafts, timeChange: timeChange, repository: repo,
                             pendingGroupColorHex: draftGroupColorHex)
        } catch {
            // 落库失败留在表单，不触发 onSaved 伪装成保存成功。
            validationIssues = [ValidationIssue(blockId: nil, message: L10n.t("table_reminder_save_failed"))]
            return
        }
        onSaved()
    }

    // ← groupSlotsForEdit (编辑回填: 按完整时段特征分组, 周次/单双周/地点/老师进 key)
    /// issue#22: room/teacher 进分组 key — 同名同周次不同地点/老师 → 独立编辑块。
    /// 顺序契约: 原 `groupBy{}.values` 走 LinkedHashMap 保持首次出现顺序,
    /// Dictionary(grouping:) 遍历序无保证 → 这里手写保序分组, 时段卡顺序跨会话稳定。
    static func groupSlotsForEdit(_ courses: [CourseEntity]) -> [[CourseEntity]] {
        var order: [String] = []
        var groups: [String: [CourseEntity]] = [:]
        for c in courses {
            let key = "\(c.ownTime)|\(c.startNode)|\(c.step)|\(c.startTime)|\(c.endTime)|\(c.startWeek)|\(c.endWeek)|\(c.type)|\(c.selectedWeeks)|\(c.room)|\(c.teacher)|\(c.fixedDate ?? "")"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(c)
        }
        return order.map { groups[$0]! }
    }

    /// 只初始化新增草稿；既有 fixedDate 编辑回填仍由 initialMeetingBlock 原路径处理。
    static func quickAddMeetingBlock(_ slot: CourseAddSlot, table: TimeTableEntity) -> MeetingBlockDraft? {
        guard slot.isValid(for: table) else { return nil }
        var block = initialMeetingBlock(nil)
        block.days = [slot.day]
        block.startNode = slot.node
        block.step = slot.step
        block.startWeek = slot.week
        block.endWeek = slot.week
        block.weekType = 0
        block.isIrregularNode = TimeTableUtils.parseTimeSlotRows(table.timeJson)
            .contains { $0.node == slot.node && $0.edgeClass != nil }
        block.selectedEdgeNode = slot.node
        return block
    }

    // ← initialMeetingBlock
    static func initialMeetingBlock(_ course: CourseEntity?) -> MeetingBlockDraft {
        guard let course = course else {
            return MeetingBlockDraft(id: 1, days: [1], startNode: 1, step: 2,
                                     startTime: "08:00", endTime: "09:40",
                                     startWeek: 1, endWeek: 16, weekType: 0)
        }
        return MeetingBlockDraft(id: 1, days: [course.day],
                                 startNode: course.startNode, step: course.step,
                                 startTime: course.startTime.isEmpty ? "08:00" : course.startTime,
                                 endTime: course.endTime.isEmpty ? "09:40" : course.endTime,
                                 startWeek: course.startWeek, endWeek: course.endWeek,
                                 weekType: course.type,
                                 selectedWeeks: course.explicitWeeks() ?? (course.type == 3 ? Set(course.startWeek...course.endWeek) : []),
                                 room: course.room, teacher: course.teacher,
                                 note: course.note, color: course.color,
                                 colorMode: course.colorMode,
                                 isIrregularTime: course.ownTime,
                                 fixedDate: course.fixedDate,
                                 initialStartNode: course.startNode, initialStep: course.step,
                                 initialStartWeek: course.startWeek, initialEndWeek: course.endWeek)
    }

    static func weekRangeSummary(_ range: IntSliderRange) -> String {
        range.start == range.end ? L10n.format("slot_summary_week_single", range.start)
            : L10n.format("slot_summary_week_range", range.start, range.end)
    }

    static func nodeRangeSummary(_ range: IntSliderRange) -> String {
        let count = range.end - range.start + 1
        return count == 1 ? L10n.format("slot_summary_period_single", range.start)
            : L10n.format("slot_summary_period_range", range.start, range.end, count)
    }

    /// 组色的展示文案: 有自定义色就显示它的 hex, 否则显示"自动(黄金角)" —
    /// GroupColorSection 的色块行与改组色确认弹窗共用同一条判断(← 对齐安卓两处
    /// 各自重复的 `if (hasCustom) groupSourceColorHex else stringResource(color_group_auto)`,
    /// 这里收成一个纯函数, 两个调用点都改引用它, 避免两处措辞各自漂移)。
    static func groupColorDisplayLabel(_ hex: String) -> String {
        CourseColorUtil.hasCustomColorHex(hex) ? hex : L10n.format("color_group_auto")
    }

    static func findSameNameCourse(_ existing: [CourseEntity], courseName: String) -> CourseEntity? {
        if courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        let wanted = ImportRoster.importNameKey(courseName)
        return existing
            .filter { ImportRoster.importNameKey($0.courseName) == wanted }
            .min(by: { $0.id < $1.id })
    }

    static func isUntouchedBlankCard(_ block: MeetingBlockDraft) -> Bool {
        guard let blank = block.blankSignature else { return false }
        return block.savedSignature() == blank
    }

    static func weekBoundsForSave(_ block: MeetingBlockDraft) -> (Int, Int) {
        if block.weekType != 3 { return (block.startWeek, block.endWeek) }
        let picked = block.selectedWeeks.filter { $0 > 0 }
        return (picked.min() ?? block.startWeek, picked.max() ?? block.endWeek)
    }

    // ← buildCourseEntity (issue#26 alias 参数; 用户报障 2026-09-10: ownTime 落库前反算真实节点)
    static func buildCourseEntity(tableId: Int64, groupId: String, courseName: String,
                                  day: Int, block: MeetingBlockDraft,
                                  alias: String = "",
                                  // 用户报障 2026-09-10: 落库前把 ownTime 课的占位节点反算成真实节点
                                  // (timeToNode), 时间零交集的 ownTime 课对不再共享相同节点区间 —
                                  // 裸节点消费方(今日页/小组件/详情页/prune)从此拿到自洽坐标。
                                  timeJson: String = "", tableStartDate: String? = nil) -> CourseEntity {
        let savedWeekBounds = weekBoundsForSave(block)
        // issue#22: color/colorMode 从 block 取;AUTO 模式 color 留空(渲染时按 hash 取)
        let finalColor: String
        switch block.colorMode {
        case CourseColorMode.CUSTOM:
            finalColor = block.color.isEmpty ? "#FF6750A4" : block.color
        case CourseColorMode.AUTO:
            finalColor = ""
        default:
            finalColor = block.color.isEmpty ? "#FF6750A4" : block.color
        }
        // issue#23 逐卡: 边缘槽位卡 → startNode=槽位号, step 锁 1;
        // 覆盖时间卡 → ownTime=isIrregularTime 且起止为覆盖值 (§5 同值契约)
        let rawStartNode = block.isIrregularNode ? block.selectedEdgeNode : block.startNode
        let rawStep = block.isIrregularNode ? 1 : block.step
        // ownTime 反算: 时间可解析且非边缘槽位卡 → 真实节点; 失败/边缘卡保持原值
        let finalPair: (Int, Int)
        if block.isIrregularTime && !block.isIrregularNode && !timeJson.isEmpty {
            finalPair = TimeTableUtils.timeToNode(block.startTime.trimmingCharacters(in: .whitespaces),
                                                  block.endTime.trimmingCharacters(in: .whitespaces),
                                                  timeJson) ?? (rawStartNode, rawStep)
        } else {
            finalPair = (rawStartNode, rawStep)
        }
        let ownTime = block.isIrregularTime
        let fixedDate: String?
        if block.fixedDate != nil, let start = tableStartDate,
           let date = CourseOccurrences.date(startDate: start, week: block.startWeek, day: day) {
            fixedDate = HolidayTransferOps.dayKey(date)
        } else { fixedDate = block.fixedDate }
        return CourseEntity(
            groupId: groupId, tableId: tableId, courseName: courseName,
            teacher: block.teacher.trimmingCharacters(in: .whitespaces),
            room: block.room.trimmingCharacters(in: .whitespaces),
            note: block.note.trimmingCharacters(in: .whitespaces),
            day: day,
            startNode: finalPair.0,
            step: finalPair.1,
            // 「应用到全部时段」原样下发, 倒挂由 slot_week_order 校验拦截 (对齐 原版本)
            startWeek: savedWeekBounds.0,
            endWeek: savedWeekBounds.1, type: block.weekType,
            color: finalColor, colorMode: block.colorMode,
            isIrregularNode: block.isIrregularNode,
            isIrregularTime: block.isIrregularTime,
            ownTime: ownTime,
            startTime: ownTime ? block.startTime.trimmingCharacters(in: .whitespaces) : "",
            endTime: ownTime ? block.endTime.trimmingCharacters(in: .whitespaces) : "",
            alias: alias.trimmingCharacters(in: .whitespaces), fixedDate: fixedDate,
            selectedWeeks: block.weekType == 3 ? encodeSelectedWeeks(block.selectedWeeks) : "")
    }

    /// 把改组色草稿写进待保存的草稿行 (用户报障 2026-11-28: 改组色后点保存不生效)。
    /// 只写跟随组色的行(colorMode=GROUP); AUTO 行色相随组色自动跟随, 不需要写; CUSTOM 行独立色不跟组。
    /// groupColorHex 为 nil 表示这次没有改组色, 原样返回。
    static func applyGroupColorDraft(_ drafts: [CourseEntity], groupColorHex: String?) -> [CourseEntity] {
        guard let hex = groupColorHex else { return drafts }
        return drafts.map { draft in
            guard draft.colorMode == CourseColorMode.GROUP else { return draft }
            var copy = draft
            copy.color = hex
            return copy
        }
    }

    /// 保存管线组色解算 — ← kt v1.1.0 L526-541 (#521):
    /// drafts = applySavedGroupColorToUncoloredRows(applyGroupColorDraft(rows, draftGroupColorHex), savedFollowColorHex)。
    /// - 新建: savedGroupColorHex 传 ""(无组), 跟随行落草稿组色或组色源显示色;
    /// - 编辑: 草稿组色(nil=未动)先写, savedFollowColorHex 仅在 isEditing 且 draftGroupColorHex == nil
    ///   且已落库组色为自定义色时非 nil — 显式改色/重置为 "" 都跳过旧色回填。
    ///   编辑分支的落库组色统一写由 repository 事务完成(pendingGroupColorHex), 此处只补草稿行颜色。
    static func applyGroupColorPipeline(_ drafts: [CourseEntity], isEditing: Bool,
                                        draftGroupColorHex: String?,
                                        savedGroupColorHex: String) -> [CourseEntity] {
        let colorDraft = isEditing
            ? draftGroupColorHex
            : draftGroupColorHex ?? (savedGroupColorHex.isEmpty ? nil : savedGroupColorHex)
        let savedFollowColorHex: String? = (isEditing && draftGroupColorHex == nil
                                            && CourseColorUtil.hasCustomColorHex(savedGroupColorHex))
            ? savedGroupColorHex : nil
        return applySavedGroupColorToUncoloredRows(
            applyGroupColorDraft(drafts, groupColorHex: colorDraft),
            groupColorHex: savedFollowColorHex)
    }

    /// 编辑已有课程时, 给「跟随组色却没有颜色值」的待保存行补上已落库的组色。
    /// 自己带着颜色值的行、自动散色行、自定义色行原样返回; groupColorHex 为 nil 时整份原样返回。
    static func applySavedGroupColorToUncoloredRows(_ drafts: [CourseEntity], groupColorHex: String?) -> [CourseEntity] {
        guard let hex = groupColorHex else { return drafts }
        return drafts.map { draft in
            let uncolored = draft.colorMode == CourseColorMode.GROUP &&
                !CourseColorUtil.hasCustomColorHex(draft.color)
            guard uncolored else { return draft }
            var copy = draft
            copy.color = hex
            return copy
        }
    }

    // ← validateCourseDraft (issue#23: 生效时间表唯一依据; 非常规卡独立校验)
    static func validateCourseDraft(courseName: String, blocks: [MeetingBlockDraft],
                                    startWeek: Int, endWeek: Int,
                                    timeJson: String) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if courseName.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(ValidationIssue(blockId: nil, message: L10n.format("course_name_empty")))
        }
        if startWeek <= 0 || endWeek <= 0 {
            issues.append(ValidationIssue(blockId: nil, message: L10n.format("week_must_be_positive")))
        }
        let rows = TimeTableUtils.parseTimeSlotRows(timeJson)
        let maxStd = TimeTableUtils.maxStandardNode(timeJson)

        for (index, block) in blocks.enumerated() {
            if let fixedDate = block.fixedDate,
               CourseOccurrences.parseDate(fixedDate) == nil || block.days.count != 1 || block.startWeek != block.endWeek || block.weekType != 0 {
                issues.append(ValidationIssue(blockId: block.id, message: "定日课程须选择一个星期、一个周次并使用每周类型。"))
            }
            if block.days.isEmpty {
                issues.append(ValidationIssue(blockId: block.id, message: L10n.format("slot_at_least_one_day", index + 1)))
            }
            if block.weekType == 3 {
                if block.selectedWeeks.filter({ $0 > 0 }).isEmpty {
                    issues.append(ValidationIssue(blockId: block.id,
                                                  message: L10n.format("slot_weeks_required", index + 1)))
                }
            } else if block.startWeek <= 0 || block.endWeek <= 0 || block.startWeek > block.endWeek {
                issues.append(ValidationIssue(blockId: block.id,
                                              message: L10n.format("slot_week_order", index + 1)))
            }
            // issue#23 逐卡: 非常规节次卡 → 槽位必须真实存在于生效时间表;
            // 标准卡 → 1..maxStd 越界拒绝。时间格式/顺序只对勾了「非常规时间」的卡检查。
            if block.isIrregularNode {
                let row = rows.first { $0.node == block.selectedEdgeNode && $0.edgeClass != nil }
                if row == nil {
                    issues.append(ValidationIssue(blockId: block.id,
                                                  message: L10n.format("irregular_node_required", index + 1)))
                }
            } else {
                if block.startNode < 1 {
                    issues.append(ValidationIssue(blockId: block.id, message: L10n.format("slot_start_node_positive", index + 1)))
                }
                if block.step <= 0 {
                    issues.append(ValidationIssue(blockId: block.id, message: L10n.format("slot_step_positive", index + 1)))
                }
                // issue#9: startNode+step-1 越过标准 1..maxStd 段上界时拒绝保存(边缘槽位不受此限)
                let endNode = block.startNode + block.step - 1
                if endNode > maxStd {
                    issues.append(ValidationIssue(
                        blockId: block.id,
                        message: L10n.format("slot_step_exceeds_max", index + 1, block.startNode, endNode, maxStd)))
                }
            }
            if block.isIrregularTime {
                guard let start = parseHm(block.startTime), let end = parseHm(block.endTime) else {
                    issues.append(ValidationIssue(blockId: block.id, message: L10n.format("irregular_time_format")))
                    continue
                }
                if start >= end {
                    issues.append(ValidationIssue(blockId: block.id, message: L10n.format("irregular_time_order")))
                }
            }
        }
        // 时段重叠检测
        for i in blocks.indices {
            for j in (i + 1)..<blocks.count {
                let first = blocks[i], second = blocks[j]
                if let a = first.fixedDate, let b = second.fixedDate, a != b { continue }
                let overlapDays = first.days.intersection(second.days)
                if overlapDays.isEmpty { continue }
                guard let firstRange = blockRangeMinutes(first, timeJson),
                      let secondRange = blockRangeMinutes(second, timeJson) else { continue }
                if firstRange.0 < secondRange.1 && secondRange.0 < firstRange.1 {
                    if !weekRangesOverlap(first.startWeek, first.endWeek, first.weekType,
                                          second.startWeek, second.endWeek, second.weekType) { continue }
                    let dayText = overlapDays.sorted().map { DateUtils.localizedDay($0) }.joined(separator: " / ")
                    issues.append(ValidationIssue(blockId: second.id,
                                                  message: L10n.format("slot_time_overlap", i + 1, j + 1, dayText)))
                }
            }
        }
        return issues
    }

    /// ← weekRangesOverlap(周次区间 + 单双周相交判定; 原 private fun 同名)
    static func weekRangesOverlap(_ s1: Int, _ e1: Int, _ t1: Int, _ s2: Int, _ e2: Int, _ t2: Int) -> Bool {
        if s1 > e2 || s2 > e1 { return false }
        // 同 type 或有一方每周 → 区间交即重叠; 单 vs 双 无交
        if t1 == t2 || t1 == 0 || t2 == 0 { return true }
        if (t1 == 1 && t2 == 2) || (t1 == 2 && t2 == 1) { return false }
        return true  // type 3(按周次) 保守当重叠
    }

    static func maxNode(for table: TimeTableEntity?) -> Int {
        let nodes = TimeTableUtils.parseNodes(table?.timeJson ?? TimeTableUtils.DEFAULT_TIME_JSON)
        return nodes.map(\.node).max() ?? table?.nodesPerDay ?? 12
    }

    private static func conflictLite(_ course: CourseEntity) -> CourseEntityLite {
        CourseEntityLite(courseName: course.courseName, day: course.day,
                         startNode: course.startNode, step: course.step,
                         startWeek: course.startWeek, endWeek: course.endWeek,
                         type: course.type,
                         ownTime: course.ownTime, startTime: course.startTime,
                         endTime: course.endTime, isIrregularTime: course.isIrregularTime,
                         isIrregularNode: course.isIrregularNode,
                         selectedWeeks: course.selectedWeeks)
    }

    // ← blockRangeMinutes (§3.3 契约的分钟化: 本卡生效起止 → [startMin, endMin))
    static func blockRangeMinutes(_ block: MeetingBlockDraft, _ timeJson: String) -> (Int, Int)? {
        guard let range = block.effectiveRange(timeJson: timeJson) else { return nil }
        guard let start = parseHm(range.0), let end = parseHm(range.1) else { return nil }
        return (start, end)
    }

    /// §2.4 B 规则: 起止时间差(分钟), 解析失败返回 nil
    static func minutesBetween(_ start: String, _ end: String) -> Int? {
        guard let s = parseHm(start), let e = parseHm(end) else { return nil }
        return e - s
    }

    /// 非常规选项折叠态摘要 — 收起但已启用选项时, 栏头露出启用了什么 (irregularOptionsSummary)。
    /// 纯函数便于 XCTest 直测; 参数都是已解析的文案/值, 不触 SwiftUI。
    static func irregularOptionsSummary(isIrregularNode: Bool, isIrregularTime: Bool,
                                        startTime: String, endTime: String,
                                        nodeSwitchLabel: String, edgeNodeLabel: String,
                                        timeSwitchLabel: String) -> String {
        var parts: [String] = []
        if isIrregularNode {
            parts.append([nodeSwitchLabel, edgeNodeLabel].joined(separator: " · "))
        }
        if isIrregularTime {
            // 起止齐全才拼区间; 缺一(如跨午夜回退清空)只显示开关名, 不露半截区间
            let startBlank = startTime.trimmingCharacters(in: .whitespaces).isEmpty
            let endBlank = endTime.trimmingCharacters(in: .whitespaces).isEmpty
            if !startBlank && !endBlank {
                parts.append([timeSwitchLabel, "\(startTime)–\(endTime)"].joined(separator: " · "))
            } else {
                parts.append(timeSwitchLabel)
            }
        }
        return parts.joined(separator: " / ")
    }

    /// 卡头两行摘要 (MeetingBlockSummary): 1) 上课日 + 周次范围 + 周次类型;
    /// 2) 节次/自定时间 + 已填写的老师和地点。纯函数直测, View 只负责渲染。
    /// 直接读取 block 实时状态 → 用户改任一字段时摘要立即更新。
    static func meetingBlockSummary(block: MeetingBlockDraft, timeJson: String) -> (calendar: String, detail: String) {
        let daysText = block.days.isEmpty
            ? L10n.format("select_at_least_one_day")
            : block.days.sorted().map { DateUtils.localizedDay($0) }.joined(separator: " / ")
        let weekRangeText = block.startWeek == block.endWeek
            ? L10n.format("slot_summary_week_single", block.startWeek)
            : L10n.format("slot_summary_week_range", block.startWeek, block.endWeek)
        let weekTypeText: String
        switch block.weekType {
        case 1: weekTypeText = L10n.format("week_odd")
        case 2: weekTypeText = L10n.format("week_even")
        case 3: weekTypeText = L10n.format("week_custom")
        default: weekTypeText = L10n.format("week_every")
        }
        let calendarSummary = [daysText, weekRangeText, weekTypeText].joined(separator: " · ")

        let effectiveRange = block.effectiveRange(timeJson: timeJson)
        let timingSummary: String
        if block.isIrregularTime {
            timingSummary = L10n.format("slot_summary_time_range",
                                        block.startTime.isEmpty ? "--:--" : block.startTime,
                                        block.endTime.isEmpty ? "--:--" : block.endTime)
        } else if block.isIrregularNode {
            let nodeText = L10n.format("edge_node_label", block.selectedEdgeNode)
            if let r = effectiveRange {
                timingSummary = nodeText + " · " + L10n.format("slot_summary_time_range", r.0, r.1)
            } else {
                timingSummary = nodeText
            }
        } else if block.step <= 1 {
            timingSummary = L10n.format("slot_summary_period_single", block.startNode)
        } else {
            timingSummary = L10n.format("slot_summary_period_range",
                                        block.startNode, block.startNode + block.step - 1, block.step)
        }
        // 老师/地点只在已填写时出现 (EditCourseSlotSummaryContractTest 契约)
        let teacherSummary = block.teacher.trimmingCharacters(in: .whitespaces).isEmpty
            ? nil : L10n.format("slot_summary_teacher", block.teacher.trimmingCharacters(in: .whitespaces))
        let roomSummary = block.room.trimmingCharacters(in: .whitespaces).isEmpty
            ? nil : L10n.format("slot_summary_room", block.room.trimmingCharacters(in: .whitespaces))
        let detailSummary = [timingSummary, teacherSummary, roomSummary]
            .compactMap { $0 }.joined(separator: " · ")
        return (calendarSummary, detailSummary)
    }

    // ← parseHm("HH:mm" → 当日分钟数)
    static func parseHm(_ value: String) -> Int? {
        let parts = value.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        return h * 60 + m
    }
}

// ← ValidationCard
private struct ValidationCard: View {
    @Environment(\.localWakeUpColors) private var colors
    let issues: [ValidationIssue]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.format("fix_issues_first"))
                .font(SettingsLayout.cardTitleStyle)
                .foregroundColor(colors.onErrorContainer)
            ForEach(issues.prefix(4)) { issue in
                Text("• \(issue.message)")
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onErrorContainer)
            }
            if issues.count > 4 {
                Text(L10n.format("more_unexpanded", issues.count - 4))
                    .font(SleepyTypography.labelSmall)
                    .foregroundColor(colors.onErrorContainer)
            }
        }
        .padding(.horizontal, SettingsLayout.cardInset)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.errorContainer)
        .cornerRadius(SleepyShapes.large)
    }
}

extension ValidationIssue: Identifiable {
    var id: String { "\(blockId ?? -1)-\(message)" }
}

// ← CardSection(带副标题)
private struct CardSection<Content: View>: View {
    @Environment(\.localWakeUpColors) private var colors
    let title: String
    let subtitle: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(SettingsLayout.cardTitleStyle)
                    .foregroundColor(colors.onSurface)
                Text(subtitle)
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.extraLarge)
    }
}

/// issue#23 逐卡: 标签 + 副标题 + Toggle 的标准行 — 卡内两个非常规开关共用
private struct SwitchRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let label: String
    let sub: String
    @Binding var checked: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(label)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                Text(sub)
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            Spacer()
            Toggle("", isOn: $checked)
                .labelsHidden()
                .toggleStyle(SleepyToggleStyle())
                .tint(colors.primary)
        }
    }
}

// ← MeetingBlockEditor (issue#23 逐卡: 卡内两个独立开关 — 非常规节次 / 非常规时间)
private struct MeetingBlockEditor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let title: String
    let table: TimeTableEntity?
    @Binding var block: MeetingBlockDraft
    let maxStd: Int
    let maxWeek: Int
    let timeJson: String
    let canRemove: Bool
    let issues: [String]
    let groupSourceColorHex: String
    let onRemove: () -> Void
    let onPickEdge: () -> Void
    let onEditSlot: (_ node: Int, _ start: String, _ end: String) -> Void
    let onDeselectEdge: (_ releasedNode: Int) -> Void

    private var candidates: [TimeTableUtils.EdgeCandidate] {
        TimeTableUtils.edgeCandidates(timeJson)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // issue#9 延伸: 输入超界被夹紧时, 卡顶提示 (clamped hint 在卡首)
            if block.clamped {
                Text(L10n.format(
                    "slot_step_clamped_hint",
                    block.startNode,
                    block.startNode + block.step - 1,
                    maxStd))
                    .font(SleepyTypography.labelSmall)
                    .foregroundColor(colors.onErrorContainer)
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(title)
                        .font(SettingsLayout.cardTitleStyle)
                        .foregroundColor(colors.onSurface)
                    // ← 原版本 MeetingBlockSummary: 两行可扫读摘要(上课日+周次+类型 / 节次或时间+老师+地点)
                    let summary = AddCourseScreen.meetingBlockSummary(block: block, timeJson: timeJson)
                    Text(summary.calendar)
                        .font(SleepyTypography.labelSmall)
                        .foregroundColor(colors.onSurfaceVariant)
                        .lineLimit(2)
                        .truncationMode(.tail)
                    Text(summary.detail)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if canRemove {
                    Button(action: onRemove) {
                        AndroidSettingsIcon(name: .close, size: 24)
                            .foregroundColor(colors.onSurfaceVariant)
                            .frame(width: style == .liquidGlass ? nil : 48,
                                   height: style == .liquidGlass ? nil : 48)
                    }
                    .sleepyPlatformButtonStyle(cornerRadius: 24, shape: .circle)
                    .frame(width: 48, height: 48)
                    .accessibilityLabel(L10n.t("delete_slot"))
                    .accessibilityIdentifier("course_slot_\(block.id)_remove")
                }
                Button { withAnimation(SleepyMotionPolicy(reduceMotion: reduceMotion).fastSpatial) { block.isExpanded.toggle() } } label: {
                    AndroidSettingsIcon(name: .expandMore, size: 24)
                        .rotationEffect(.degrees(block.isExpanded ? 180 : 0))
                        .frame(width: style == .liquidGlass ? nil : 48,
                               height: style == .liquidGlass ? nil : 48)
                }
                .sleepyPlatformButtonStyle(cornerRadius: 24, shape: .circle)
                .frame(width: 48, height: 48)
                .accessibilityLabel(L10n.t(block.isExpanded ? "slot_collapse" : "slot_expand"))
                .accessibilityIdentifier("course_slot_\(block.id)_expand")
            }

            if block.isExpanded {
            if let table { FixedDateCourseField(block: $block, table: table) }
            MultiDayPicker(selectedDays: block.days) { day in
                if block.days.contains(day) { block.days.remove(day) } else { block.days.insert(day) }
            }

            // issue#23 逐卡: 非常规节次 / 非常规时间 — 收进同一折叠栏 (2026-09-09 折叠栏改版)
            IrregularOptionsSection(
                block: $block,
                timeJson: timeJson,
                initiallyExpanded: block.shouldExpandIrregularOptions,
                onPickEdge: onPickEdge,
                onEditSlot: onEditSlot,
                onDeselectEdge: onDeselectEdge)

            if !block.isIrregularNode {
                // 标准卡: startNode/step, 1..maxStd
                let shown = IntSliderRange(start: block.startNode, end: block.startNode + block.step - 1,
                                           minimum: 1, maximum: maxStd)
                IntRangeSlider(summary: AddCourseScreen.nodeRangeSummary(shown), minValue: 1, maxValue: maxStd,
                    startValue: shown.start, endValue: shown.end,
                    onValueChange: { block.startNode = $0; block.step = $1 - $0 + 1 },
                    initialStart: block.initialStartNode,
                    initialEnd: block.initialStartNode.flatMap { start in block.initialStep.map { start + $0 - 1 } },
                    identifier: "course_slot_\(block.id)_nodes")
                HStack(spacing: 12) {
                    NumberStepperField(label: L10n.format("start_node"), value: Binding(
                        get: { block.startNode }, set: {
                            block.startNode = $0
                            let stepCap = Swift.max(1, maxStd - block.startNode + 1)
                            if block.step > stepCap {
                                block.step = stepCap
                                block.clamped = true
                            }
                        }), minV: 1, maxV: maxStd,
                        onClamp: { block.clamped = true })
                        .frame(maxWidth: .infinity)
                    // startNode 上调 → step 上限同步收紧, 避免越界
                    NumberStepperField(label: L10n.format("step_count"), value: Binding(
                        get: { block.step }, set: { block.step = $0 }),
                        minV: 1, maxV: Swift.max(1, maxStd - block.startNode + 1),
                        onClamp: { block.clamped = true })
                        .frame(maxWidth: .infinity)
                }
            }

            SettingsChoiceControl(options: [
                (0, L10n.format("week_every")),
                (1, L10n.format("week_odd")),
                (2, L10n.format("week_even")),
                (3, L10n.format("week_custom"))
            ], selected: block.weekType, onSelect: { newType in
                block.weekType = newType
                if newType == 3 && block.selectedWeeks.isEmpty {
                    let lo = max(1, min(block.startWeek, block.endWeek))
                    let hi = min(maxWeek, max(block.startWeek, block.endWeek))
                    if lo <= hi {
                        block.selectedWeeks = Set(lo...hi)
                    }
                }
            })

            if block.weekType == 3 {
                MultiWeekPicker(maxWeek: maxWeek, selectedWeeks: block.selectedWeeks) { week in
                    if block.selectedWeeks.contains(week) {
                        block.selectedWeeks.remove(week)
                    } else {
                        block.selectedWeeks.insert(week)
                    }
                }
            } else {
                let shownWeeks = IntSliderRange(start: block.startWeek, end: block.endWeek, minimum: 1, maximum: maxWeek)
                IntRangeSlider(summary: AddCourseScreen.weekRangeSummary(shownWeeks), minValue: 1, maxValue: maxWeek,
                    startValue: shownWeeks.start, endValue: shownWeeks.end,
                    onValueChange: { block.startWeek = $0; block.endWeek = $1 },
                    initialStart: block.initialStartWeek, initialEnd: block.initialEndWeek,
                    startLabel: L10n.format("start_week"), endLabel: L10n.format("end_week"),
                    identifier: "course_slot_\(block.id)_weeks")
                HStack(spacing: 12) {
                    NumberStepperField(label: L10n.format("slot_week_range") + " " + L10n.format("start_week"), value: $block.startWeek, minV: 1, maxV: 30)
                        .frame(maxWidth: .infinity)
                    NumberStepperField(label: L10n.format("slot_week_range") + " " + L10n.format("end_week"), value: $block.endWeek, minV: 1, maxV: 30)
                        .frame(maxWidth: .infinity)
                }
            }

            // issue#22: 老师/地点/备注下沉到每时段独立编辑
            // (嵌套 Group — ViewBuilder 单 builder 10 子视图上限)
            Group {
                FieldTextField(text: $block.teacher, label: L10n.format("course_teacher"))
                FieldTextField(text: $block.room, label: L10n.format("course_room"))
                CourseNoteField(text: $block.note)
                // 颜色 — 三态(GROUP 跟组 / AUTO 自动 / CUSTOM 自定义); 改组色入口在
                // 基础信息卡组色节, 逐卡 OFF 态仅显示组色色块+hex (2026-09-15 用户令二次修正)
                ColorSection(block: $block, groupSourceColorHex: groupSourceColorHex)
            }

            }
            // 尾部 if 合并进 Group, 防外层 builder 超 10 子视图
            Group {
                if !issues.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(issues, id: \.self) { issue in
                            Text(issue)
                                .font(SleepyTypography.labelSmall)
                                .foregroundColor(colors.error)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, SettingsLayout.cardInset)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 有 issue 或输入被夹紧时整卡变 errorContainer, 无描边
        .background(issues.isEmpty && !block.clamped ? colors.surfaceContainerHigh : colors.errorContainer)
        .cornerRadius(SleepyShapes.large)
    }
}

// ← IrregularOptionsSection (2026-09-09 折叠栏改版): 「非常规节次」「非常规时间」两个开关
// 绑到一起收进可展开区块, 默认折叠; 编辑已启用任一非常规项的卡时自动展开 (initiallyExpanded)。
// 原版本: Column clip medium + bg surfaceContainerHighest, 栏头 padding h12 v10 spacedBy 10,
// 展开内容 padding start/end/bottom 12 spacedBy 12, chevron 20dp 随展开旋转 180°。
private struct IrregularOptionsSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Binding var block: MeetingBlockDraft
    let timeJson: String
    let initiallyExpanded: Bool
    let onPickEdge: () -> Void
    let onEditSlot: (_ node: Int, _ start: String, _ end: String) -> Void
    let onDeselectEdge: (_ releasedNode: Int) -> Void
    @State private var expanded: Bool

    private var candidates: [TimeTableUtils.EdgeCandidate] {
        TimeTableUtils.edgeCandidates(timeJson)
    }

    // ← irregularOptionsExpanded 由构造参数派生 (isIrregularNode || isIrregularTime)
    init(block: Binding<MeetingBlockDraft>, timeJson: String, initiallyExpanded: Bool,
         onPickEdge: @escaping () -> Void,
         onEditSlot: @escaping (_ node: Int, _ start: String, _ end: String) -> Void,
         onDeselectEdge: @escaping (_ releasedNode: Int) -> Void) {
        _block = block
        self.timeJson = timeJson
        self.initiallyExpanded = initiallyExpanded
        self.onPickEdge = onPickEdge
        self.onEditSlot = onEditSlot
        self.onDeselectEdge = onDeselectEdge
        _expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 栏头: 标题 + 摘要 + chevron, 整行可点
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                        Text(L10n.format("irregular_options_section"))
                            .font(SettingsLayout.cardTitleStyle)
                            .foregroundColor(colors.onSurface)
                        Text(headerSub)
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.onSurfaceVariant)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    AndroidSettingsIcon(name: .expandMore, size: 20)
                        .foregroundColor(colors.onSurfaceVariant)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .buttonStyle(SleepyButtonStyle())

            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    // 开关一 — 非常规节次 (§4 逐卡开关设计, 行为原样保留)
                    SwitchRow(label: L10n.format("irregular_node_switch"),
                              sub: L10n.format("irregular_node_switch_sub"),
                              checked: Binding(
                                get: { block.isIrregularNode },
                                set: { on in
                                    if on {
                                        block.isIrregularNode = true
                                        onPickEdge()
                                    } else {
                                        let released = block.selectedEdgeNode
                                        block.isIrregularNode = false
                                        block.selectedEdgeNode = 0
                                        onDeselectEdge(released)
                                    }
                                    block.clamped = false
                                }))

                    if block.isIrregularNode {
                        // 非常规节次卡: 槽位摘要 + 已有槽位默认时间编辑入口
                        let selected = candidates.first { $0.node == block.selectedEdgeNode }
                        HStack(spacing: 12) {
                            Text(selected.flatMap { s in s.exists
                                    ? L10n.format("edge_node_range", s.node, s.start, s.end)
                                    : nil }
                                 ?? L10n.format("edge_node_label", block.selectedEdgeNode))
                                .font(SettingsLayout.itemStyle)
                                .foregroundColor(colors.onSurface)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let s = selected, s.exists {
                                Button {
                                    onEditSlot(s.node, s.start, s.end)
                                } label: {
                                    AndroidSettingsIcon(name: .edit, size: 24)
                                        .foregroundColor(colors.onSurfaceVariant)
                                        .frame(width: style == .classic ? 48 : 34, height: style == .classic ? 48 : 34)
                                }
                                .sleepyPlatformButtonStyle(shape: .circle)
                                .frame(width: 48, height: 48)
                                .accessibilityLabel(L10n.format("irregular_slot_edit_title"))
                            }
                        }
                    }

                    // 开关二 — 非常规时间 (吞并旧 ByClock 模式, 行为原样保留)
                    SwitchRow(label: L10n.format("irregular_time_switch"),
                              sub: L10n.format("irregular_time_switch_sub"),
                              checked: Binding(
                                get: { block.isIrregularTime },
                                set: { on in
                                    if on {
                                        block.isIrregularTime = true
                                        if block.startTime.isEmpty || block.endTime.isEmpty {
                                            // 首次开启: 预填本卡生效时间 (槽位默认 / 标准节次时间), §4 B 规则
                                            if let r = block.effectiveRange(timeJson: timeJson) {
                                                block.startTime = r.0
                                                block.endTime = r.1
                                            }
                                        }
                                        if block.durationText.isEmpty {
                                            let d = AddCourseScreen.minutesBetween(block.startTime, block.endTime) ?? 0
                                            block.durationText = d > 0 ? String(d) : ""
                                        }
                                    } else {
                                        // 关闭覆盖时间 → 回落槽位默认 / 标准节次时间
                                        block.isIrregularTime = false
                                        block.startTime = ""
                                        block.endTime = ""
                                        block.durationText = ""
                                    }
                                }))

                    if block.isIrregularTime {
                        // §2.4 B 规则: 起止/时长三输入 — 改起止重算时长, 改时长反推结束
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                TimePickerField(value: block.startTime, onValueChange: { v in
                                    block.startTime = v
                                    let d = AddCourseScreen.minutesBetween(block.startTime, block.endTime) ?? 0
                                    block.durationText = d > 0 ? String(d) : ""
                                }, label: L10n.format("start_time"))
                                .frame(maxWidth: .infinity)
                                TimePickerField(value: block.endTime, onValueChange: { v in
                                    block.endTime = v
                                    let d = AddCourseScreen.minutesBetween(block.startTime, block.endTime) ?? 0
                                    block.durationText = d > 0 ? String(d) : ""
                                }, label: L10n.format("end_time"))
                                .frame(maxWidth: .infinity)
                            }
                            NumberStepperField(label: L10n.format("irregular_duration_label"),
                                               value: Binding(
                                                get: { Int(block.durationText) ?? 0 },
                                                set: { mins in
                                                    guard mins > 0 else { return }
                                                    block.durationText = String(mins)
                                                    if let s = AddCourseScreen.parseHm(block.startTime) {
                                                        let end = s + mins
                                                        if end < 24 * 60 {
                                                            block.endTime = String(format: "%02d:%02d", end / 60, end % 60)
                                                        }
                                                        // 跨午夜 → 回退清空交由校验报错
                                                        let diff = AddCourseScreen.minutesBetween(block.startTime, block.endTime) ?? -1
                                                        if diff != mins || end >= 24 * 60 {
                                                            block.endTime = ""
                                                            block.durationText = ""
                                                        }
                                                    }
                                                }),
                                               minV: 1, maxV: 24 * 60)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainerHighest)
        .cornerRadius(SleepyShapes.medium)
    }

    // ← irregularOptionsSummary: 折叠态摘要 — 收起但已启用选项时, 栏头露出启用了什么
    private var headerSub: String {
        if expanded { return L10n.format("irregular_options_section_sub") }
        var parts: [String] = []
        if block.isIrregularNode {
            // 与原实现一致: 未选槽位时 edgeNodeLabel 为空串仍拼入
            let nodeLabel = block.selectedEdgeNode != 0
                ? L10n.format("edge_node_label", block.selectedEdgeNode) : ""
            parts.append([L10n.format("irregular_node_switch"), nodeLabel].joined(separator: " · "))
        }
        if block.isIrregularTime {
            // 起止齐全才拼区间; 缺一(如跨午夜回退清空)只显示开关名
            if !block.startTime.isEmpty && !block.endTime.isEmpty {
                parts.append([L10n.format("irregular_time_switch"), "\(block.startTime)–\(block.endTime)"]
                    .joined(separator: " · "))
            } else {
                parts.append(L10n.format("irregular_time_switch"))
            }
        }
        let summary = parts.joined(separator: " / ")
        return summary.isEmpty ? L10n.format("irregular_options_section_sub") : summary
    }
}

// issue#22: 颜色三态 — 开关 OFF = 跟组色(GROUP);开关 ON 后可切 AUTO/CUSTOM
// 2026-09-15 用户令二次修正: 每张节次卡保留自己的颜色行; 改组色入口上移基础信息卡
// GroupColorSection, 逐卡 OFF 态仅显示组色色块+hex(无按钮)。
// 开关左侧文案固定「自定义颜色」(color_custom_switch, 只描述开=什么, 不随开关态变)。
private struct ColorSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Binding var block: MeetingBlockDraft
    let groupSourceColorHex: String
    @State private var showColorPicker = false

    private var useDifferent: Bool { block.colorMode != CourseColorMode.GROUP }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L10n.format("course_color"))
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                Spacer()
                // 文案只描述开=什么 (2026-09-15 用户令): 静态「自定义颜色」, 不随开关态变
                Text(L10n.format("color_custom_switch"))
                    .font(SleepyTypography.labelSmall)
                    .foregroundColor(colors.onSurfaceVariant)
                Toggle("", isOn: Binding(
                    get: { useDifferent },
                    set: { on in
                        // 第一次打开: 落 AUTO(自动散色), 用户可再切自定义
                        block.colorMode = on ? CourseColorMode.AUTO : CourseColorMode.GROUP
                    }
                ))
                .labelsHidden()
                .toggleStyle(SleepyToggleStyle())
                .tint(colors.primary)
            }
            if !useDifferent {
                // OFF = 跟随组色: 仅显示组色 (改组色入口在基础信息卡组色节, 此处无按钮)
                HStack(spacing: 8) {
                    GroupColorSwatch(hex: groupSourceColorHex)
                    Text(CourseColorUtil.hasCustomColorHex(groupSourceColorHex)
                         ? groupSourceColorHex
                         : L10n.format("color_group_auto"))
                        .font(SleepyTypography.labelSmall)
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            if useDifferent {
                HStack(spacing: 8) {
                    // 自动 — 渲染时由 hueForCourse 按黄金角散色
                    AutoColorDot(selected: block.colorMode == CourseColorMode.AUTO) {
                        block.colorMode = CourseColorMode.AUTO
                        block.color = ""
                    }
                    // 自定义 — 弹出调色盘选固定色
                    CustomColorDot(hex: block.colorMode == CourseColorMode.CUSTOM && !block.color.isEmpty
                                   ? block.color : nil) {
                        showColorPicker = true
                    }
                    if block.colorMode == CourseColorMode.CUSTOM && !block.color.isEmpty {
                        Text(block.color)
                            .font(SleepyTypography.labelSmall)
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                }
            }
        }
        .sheet(isPresented: $showColorPicker) {
            NativeColorPicker(initialHex: block.color.isEmpty ? "#FF6750A4" : block.color, requiresConfirmation: true) { hex in
                block.color = hex
                block.colorMode = CourseColorMode.CUSTOM
                showColorPicker = false
            }
        }
    }
}

/// 组色 — 课程级色源(基础信息卡): 整组统一色的唯一编辑入口
/// (弹调色盘+全组确认, 只写组色源; 跟随组色的节次渲染随之更新)。
/// 2026-09-15 用户令二次修正: 前面放组色一档, 各节次卡保留自己的颜色行。
/// ← GroupColorSection (kt L1811-1851)
private struct GroupColorSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let groupSourceColorHex: String
    let onChangeGroupColor: () -> Void
    let onResetGroupColor: () -> Void

    var body: some View {
        let hasCustom = CourseColorUtil.hasCustomColorHex(groupSourceColorHex)
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.format("course_group_color"))
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.onSurfaceVariant)
            HStack(spacing: 8) {
                GroupColorSwatch(hex: groupSourceColorHex)
                Text(AddCourseScreen.groupColorDisplayLabel(groupSourceColorHex))
                    .font(SleepyTypography.labelSmall)
                    .foregroundColor(colors.onSurfaceVariant)
                Spacer()
                if hasCustom {
                    Button(action: onResetGroupColor) {
                        Text(L10n.format("reset_group_color"))
                            .font(SleepyTypography.labelMedium)
                            .foregroundColor(colors.onSurfaceVariant)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, style == .liquidGlass ? 0 : 12)
                            .padding(.vertical, style == .liquidGlass ? 0 : 8)
                    }
                    .modifier(ResetGroupColorButtonChrome(style: style, borderColor: colors.outlineVariant))
                }
                if style == .liquidGlass {
                    Button(action: onChangeGroupColor) {
                        Text(L10n.format("change_group_color"))
                            .font(SleepyTypography.labelMedium)
                            .foregroundColor(colors.onSecondaryContainer)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .sleepyPlatformButtonStyle(prominent: true,
                                                           cornerRadius: SleepyShapes.medium)
                    .tint(colors.secondaryContainer)
                } else {
                    Button(action: onChangeGroupColor) {
                        Text(L10n.format("change_group_color"))
                            .font(SleepyTypography.labelMedium)
                            .foregroundColor(colors.onSecondaryContainer)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(colors.secondaryContainer)
                            .cornerRadius(SleepyShapes.medium)
                    }
                    .buttonStyle(SleepyButtonStyle())
                }
            }
        }
    }
}

private struct ResetGroupColorButtonChrome: ViewModifier {
    let style: SleepyUIStyle
    let borderColor: Color
    func body(content: Content) -> some View {
        if style == .liquidGlass {
            content.sleepyPlatformButtonStyle(prominent: false, cornerRadius: SleepyShapes.medium)
        } else {
            content
                .overlay(RoundedRectangle(cornerRadius: SleepyShapes.medium).stroke(borderColor, lineWidth: 1))
                .buttonStyle(SleepyButtonStyle())
        }
    }
}

/// GROUP 模式组色色块 — 有自定义组色显示色块, 无则显示 AUTO 黄金角中性色
private struct GroupColorSwatch: View {
    @Environment(\.localWakeUpColors) private var colors
    let hex: String

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(swatchColor)
            .frame(width: 20, height: 20)
    }

    private var swatchColor: Color {
        if CourseColorUtil.hasCustomColorHex(hex), let argb = CourseColorUtil.parseColor(hex) {
            return Color(uiArgb: UInt32(argb))
        }
        return colors.surfaceVariant
    }
}

// ← MultiDayPicker(AddCourseScreen.kt L1981): 4+3 芯片网格, 与 原版本对齐
struct SameNameCoursePrompt: View {
    @Environment(\.localWakeUpColors) private var colors
    let onRename: () -> Void
    let onModifyExisting: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("course_name_exists"))
                .font(SettingsLayout.descriptionStyle)
                .foregroundColor(colors.error)
                .accessibilityIdentifier("same_name_course_prompt_text")
            HStack(spacing: 8) {
                Button(action: onRename) {
                    Text(L10n.t("course_name_rename"))
                        .font(SleepyTypography.labelLarge)
                        .foregroundColor(colors.onSecondaryContainer)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(colors.secondaryContainer)
                        .cornerRadius(SleepyShapes.large)
                }
                .buttonStyle(SleepyButtonStyle())
                .accessibilityIdentifier("same_name_course_rename")

                Button(action: onModifyExisting) {
                    Text(L10n.t("course_name_modify_existing"))
                        .font(SleepyTypography.labelLarge)
                        .foregroundColor(colors.onSecondaryContainer)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(colors.secondaryContainer)
                        .cornerRadius(SleepyShapes.large)
                }
                .buttonStyle(SleepyButtonStyle())
                .accessibilityIdentifier("same_name_course_modify_existing")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 按周次多选: 1..maxWeek 每行 7 个, 不透明色块, 不叠加玻璃。
private struct MultiWeekPicker: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let maxWeek: Int
    let selectedWeeks: Set<Int>
    let onToggleWeek: (Int) -> Void

    private var weekRows: [[Int]] {
        let all = Array(1...max(1, maxWeek))
        return stride(from: 0, to: all.count, by: 7).map {
            Array(all[$0..<min($0 + 7, all.count)])
        }
    }

    var body: some View {
        let cornerRadius: CGFloat = style == .liquidGlass ? 12 : SleepyShapes.medium
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.format("week_pick_summary", selectedWeeks.filter { $0 >= 1 && $0 <= maxWeek }.count))
                .font(SleepyTypography.labelMedium)
                .foregroundColor(colors.onSurfaceVariant)
            ForEach(Array(weekRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    ForEach(row, id: \.self) { week in
                        let selected = selectedWeeks.contains(week)
                        Button { onToggleWeek(week) } label: {
                            Text("\(week)")
                                .font(SleepyTypography.labelLarge)
                                .foregroundColor(selected ? colors.onPrimary : colors.onSurface)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(selected ? colors.primary : colors.surfaceContainerHighest)
                                .cornerRadius(cornerRadius)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SleepyButtonStyle())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("week_pick_\(week)")
                    }
                    if row.count < 7 {
                        ForEach(0..<(7 - row.count), id: \.self) { _ in
                            Spacer().frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }
}

// 选中=primary 底 + onPrimary 字, 未选=surfaceContainerHighest 底 + onSurface 字; 无勾选符号。
private struct MultiDayPicker: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let selectedDays: Set<Int>
    let onToggleDay: (Int) -> Void

    var body: some View {
        VStack(spacing: 8) {
            dayRow(1...4)
            dayRow(5...7)
        }
    }

    @ViewBuilder
    private func dayRow(_ range: ClosedRange<Int>) -> some View {
        HStack(spacing: 8) {
            ForEach(range, id: \.self) { day in
                let selected = selectedDays.contains(day)
                if style == .liquidGlass {
                    Button { onToggleDay(day) } label: {
                        Text(DateUtils.localizedDay(day))
                            .font(SleepyTypography.labelLarge)
                            .foregroundColor(selected ? colors.onPrimary : colors.onSurface)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                    }
                    .sleepyPlatformButtonStyle(prominent: selected,
                                                           cornerRadius: SleepyShapes.medium, compact: true)
                    .tint(colors.primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                } else {
                    Button {
                        onToggleDay(day)
                    } label: {
                        Text(DateUtils.localizedDay(day))
                            .font(SleepyTypography.labelLarge)
                            .foregroundColor(selected ? colors.onPrimary : colors.onSurface)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(selected ? colors.primary : colors.surfaceContainerHighest)
                            .cornerRadius(SleepyShapes.medium)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SleepyButtonStyle())
                }
            }
            // 第二行 3 个时补空位, 保证芯片宽度与第一行一致 (kt: repeat(4 - row.size) Spacer)
            if range.count < 4 {
                ForEach(0..<(4 - range.count), id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                }
            }
        }
    }
}

// ← NumberField(数字输入, 外部值同步 + 空回退 min)
// 空态契约 (kt L2031-2064): 清空 → 文本保持空呈现空态, model 收 min;
// LaunchedEffect(value) 只在 text.isNotEmpty() 时回填 → 外部程序改值不覆盖用户编辑中的文本。
struct NumberStepperField: View {
    @Environment(\.localWakeUpColors) private var colors
    let label: String
    @Binding var value: Int
    var minV: Int
    var maxV: Int
    var onClamp: (() -> Void)? = nil

    @State private var text: String = ""
    /// 上一次观测到的外部 value — 区分"用户自己输入"与"外部程序改值"
    /// (SwiftUI 无 LaunchedEffect(key) 对等物, onChange(of: value) + 前值比较语义等价)
    @State private var lastValue: Int? = nil

    var body: some View {
        HStack(spacing: 4) {
            TextField(label, text: Binding(
                get: { text },
                set: { txt in
                    text = txt
                    if txt.isEmpty {
                        // 清空时回调最小值，保证 model 有合法值; 文本留空 = 空态可见
                        value = minV
                    } else if let v = Int(txt) {
                        let clamped = Swift.min(Swift.max(v, minV), maxV)
                        if clamped != v {
                            onClamp?()
                            // ← 原版本 越界: onChange(coerced) 后 LaunchedEffect 回填钳位值;
                            //   binding 写回是同步的, onChange 不会重触发, 直接回写文本
                            text = "\(clamped)"
                        }
                        value = clamped
                    }
                    // 非数字字符不回调，但保留 text 让用户继续编辑
                }
            ))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(colors.surfaceContainerHighest)   // ← fieldColors 容器色 surfaceContainerHighest
            .cornerRadius(SleepyTheme.fieldShape)
            // ← 原 filled TextField, 无描边
        }
        .onAppear {
            lastValue = value
            text = "\(value)"
        }
        .onChange(of: value) { newValue in
            // ← LaunchedEffect(value) { if (parsed != value && text.isNotEmpty()) text = value.toString() }
            //   逐分支对齐: ①外部程序改值且文本非空/不匹配 → 回填(含用户输入越界被钳位后的回写);
            //   ②文本为空 → 保持空态, 用户清空后不弹出 min 值;
            //   ③文本已与 value 一致 → 不动文本, 不干扰用户继续编辑。
            defer { lastValue = newValue }
            guard lastValue != newValue, !text.isEmpty, Int(text) != newValue else { return }
            text = "\(newValue)"
        }
    }
}

// ── issue#23 逐卡弹层 ──

/// issue#23 §2.2 候选弹层: Before 组升序 + After 组升序, 已有槽位显示默认时间,
/// 「新建」候选点击后进入 NewEdgeSlotDialog 填时间
private struct EdgeCandidatePickerDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let candidates: [TimeTableUtils.EdgeCandidate]
    let onPickExisting: (Int) -> Void
    let onPickNew: (TimeTableUtils.EdgeCandidate) -> Void
    let onDismiss: () -> Void

    var body: some View {
        CenteredPickerDialog(title: L10n.format("irregular_node_pick"), maxContentHeight: 360,
                             onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 4) {
                    ForEach(candidates, id: \.self) { c in
                        Button {
                            if c.exists { onPickExisting(c.node) } else { onPickNew(c) }
                        } label: {
                            Text(c.exists
                                 ? L10n.format("edge_node_range", c.node, c.start, c.end)
                                 : L10n.format("irregular_node_new", c.node))
                                .font(SettingsLayout.itemStyle)
                                .foregroundColor(c.exists ? colors.onSecondaryContainer : colors.onSurface)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(c.exists ? colors.secondaryContainer : colors.surfaceContainerHighest)
                                .cornerRadius(SleepyShapes.medium)
                        }
                        .buttonStyle(SleepyButtonStyle())
                    }
                }
                HStack {
                    Spacer()
                    Button(action: onDismiss) {
                        Text(L10n.format("cancel"))
                            .font(SleepyTypography.labelLarge)
                            .foregroundColor(colors.onSecondaryContainer)
                            .padding(.horizontal, 24)
                            .frame(height: style == .classic ? 48 : nil)
                            .sleepyControlSurface(cornerRadius: SleepyShapes.large,
                                                  tint: colors.secondaryContainer, prominent: true)
                    }
                    .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                    .frame(minHeight: style == .liquidGlass ? 48 : nil)
                    .tint(colors.secondaryContainer)
                }
            }
        }
    }
}

/// issue#23: 新建槽位 — 输入起止时间后加入 pendingEdgeInserts (保存时写回课表)
private struct NewEdgeSlotDialog: View {
    let candidate: TimeTableUtils.EdgeCandidate
    let onConfirm: (_ start: String, _ end: String) -> Void
    let onDismiss: () -> Void
    @State private var start = ""
    @State private var end = ""

    private var valid: Bool {
        AddCourseScreen.parseHm(start) != nil && AddCourseScreen.parseHm(end) != nil
    }

    var body: some View {
        CenteredPickerDialog(title: L10n.format("irregular_node_new_title", candidate.node),
                             onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 12) {
                TimePickerField(value: start, onValueChange: { start = $0 },
                                label: L10n.format("edge_insert_start_label"))
                TimePickerField(value: end, onValueChange: { end = $0 },
                                label: L10n.format("edge_insert_end_label"))
                DialogActionButtons(confirmText: L10n.format("edge_insert_ok"),
                                    onConfirm: { onConfirm(start, end) },
                                    dismissText: L10n.format("cancel"), onDismiss: onDismiss,
                                    confirmEnabled: valid)
            }
        }
    }
}

/// issue#23 §2.5: 已有槽位默认时间编辑 — 全局生效于所有引用该槽位的课程
private struct SlotEditDialog: View {
    let node: Int
    let initialStart: String
    let initialEnd: String
    let onConfirm: (_ start: String, _ end: String) -> Void
    let onDismiss: () -> Void
    @State private var start: String
    @State private var end: String

    init(node: Int, initialStart: String, initialEnd: String,
         onConfirm: @escaping (String, String) -> Void, onDismiss: @escaping () -> Void) {
        self.node = node
        self.initialStart = initialStart
        self.initialEnd = initialEnd
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        _start = State(initialValue: initialStart)
        _end = State(initialValue: initialEnd)
    }

    private var valid: Bool {
        AddCourseScreen.parseHm(start) != nil && AddCourseScreen.parseHm(end) != nil
    }

    var body: some View {
        CenteredPickerDialog(title: L10n.format("irregular_slot_edit_title", node), onDismiss: onDismiss) {
            VStack(alignment: .leading, spacing: 12) {
                TimePickerField(value: start, onValueChange: { start = $0 },
                                label: L10n.format("edge_insert_start_label"))
                TimePickerField(value: end, onValueChange: { end = $0 },
                                label: L10n.format("edge_insert_end_label"))
                DialogActionButtons(confirmText: L10n.format("edge_insert_ok"),
                                    onConfirm: { onConfirm(start, end) },
                                    dismissText: L10n.format("cancel"), onDismiss: onDismiss,
                                    confirmEnabled: valid)
            }
        }
    }
}

// ── 课程颜色选择器 ──

// ← AutoColorDot
private struct AutoColorDot: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let selected: Bool
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            // ← AutoColorDot.kt: 选中 primaryContainer 色块, 无描边
            ZStack {
                Circle()
                    .fill(selected ? colors.primaryContainer : colors.surfaceVariant)
                    .frame(width: 32, height: 32)
                Text(L10n.format("label_from"))
                    .font(.system(size: 11))
                    .foregroundColor(selected ? colors.onPrimaryContainer : colors.onSurfaceVariant)
            }
            .frame(width: style == .classic ? 48 : 34, height: style == .classic ? 48 : 34)
            .contentShape(Circle())
        }
        .sleepyPlatformButtonStyle(shape: .circle)
        .frame(width: 48, height: 48)
        .contentShape(Circle())
    }
}

// ← CustomColorDot
private struct CustomColorDot: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let hex: String?
    let onClick: () -> Void

    var body: some View {
        let c = hex.flatMap { CourseColorUtil.parseColor($0).map { Color(uiArgb: UInt32($0)) } }
            ?? colors.surfaceVariant
        Button(action: onClick) {
            // ← CustomColorDot.kt: 纯色圆 + ＋号, 无描边
            ZStack {
                Circle()
                    .fill(c)
                    .frame(width: 32, height: 32)
                if hex == nil {
                    Text("＋")
                        .font(.system(size: 16))
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            .frame(width: style == .classic ? 48 : 34, height: style == .classic ? 48 : 34)
            .contentShape(Circle())
        }
        .sleepyPlatformButtonStyle(shape: .circle)
        .frame(width: 48, height: 48)
        .contentShape(Circle())
    }
}

private struct CourseNoteField: View {
    @Environment(\.localWakeUpColors) private var colors
    @Binding var text: String

    var body: some View {
        MultilineFieldCompat(placeholder: L10n.format("course_note"), text: $text, minLines: 2, maxLines: 4)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(colors.surfaceContainerHighest)
            .cornerRadius(SleepyTheme.fieldShape)
            .accessibilityLabel(L10n.format("course_note"))
            .accessibilityIdentifier("field_\(L10n.format("course_note"))")
    }
}
