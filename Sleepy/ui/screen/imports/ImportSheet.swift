// ImportSheet.swift — ← ui/screen/imports/ImportSheet.kt (v1.0.61, 1816 行)
// 导入课表弹窗: 教务直连 / 从文本导入(折叠) / 从文件导入 + 支持格式说明 +
// 预览对话框(五模式按钮) + 确认对话框(表名/开始日期/节次编辑器/作息表 Tab) +
// v1.0.56 T9 纯作息导入命名框。
//
// 平台映射: OpenDocument → fileImporter; SnackbarHost → 底部胶囊浮层(← JwImportFlow
// statusMsg 同款); Activity recreate → LocaleHelper 无关此处。

import SwiftUI
import UniformTypeIdentifiers
import UIKit

// --- shared types(← private enum/data class, sheet 自包含) ---

enum ImportApplyMode {
    case replaceCurrent
    case importAsNew
    case appendNonConflict
    /// 当前课表 + 导入数据合并, 创建新课表保存, 用户命名(v7.10.13)
    case appendAsNew
    /// 连冲突课一起追加进当前课表(红标: 会形成同格多层)(v7.10.13)
    case appendAll
}

struct CourseConflict {
    let incoming: CourseEntity
    /// incoming 在本次导入课程列表(parseResult.courses)中的序号 —— 两行内容完全相同的
    /// 导入课程撞上同一门已有课程时, 内容摘要分不出它们, 靠这个序号兜底唯一。
    let incomingIndex: Int
    let existing: CourseEntity
}

struct ImportPreview {
    /// Stored once per parsed document; editing its confirmation keeps the same identity.
    let id = UUID()
    let targetTableId: Int64
    let targetTableName: String
    let parseResult: ScheduleParser.ParseResult
    let existingCourses: [CourseEntity]
    let conflicts: [CourseConflict]
    /// issue#22: 同 groupId 多地点提示 — 不阻塞导入,只让用户心里有数
    var multiLocationWarnings: [String] = []
    var effectiveTimeJson: String = ""
    var sourceDraftId: String? = nil

    /// 门数全部改走 我的页/管理页 同一个 groupCoursesForList 入口(← 对齐安卓同一函数),
    /// 不再另写一份按名聚合的 key — 预览上的"门数"要和用户在其他页面看到的门数一致。
    ///
    /// 导入课程门数: 按课程名合并, 不是安排行数(← 对齐安卓 #566)。
    var incomingCount: Int { groupCoursesForList(parseResult.courses).count }
    /// 冲突课程门数: 名下至少一行冲突即计入 —— 部分时段冲突的课程同时计入冲突和可追加,
    /// 与"仅追加无冲突时段"的实际写入行为一致, 两者之和可能大于导入课程门数。
    var conflictCount: Int { groupCoursesForList(conflicts.map(\.incoming)).count }
    /// 可追加课程门数: 名下至少一行不冲突即计入。
    ///
    /// 预览阶段的课程还没有入库, CourseEntity.id 一律是默认值 0 —— 按 id 判断冲突会把
    /// 所有预览课程都当成同一条(conflictingIds = {0}), 可追加永远算成 0。改成按整行内容
    /// 相减(CourseEntity 已是 Hashable), 对齐安卓
    /// `courseCount(parseResult.courses - conflicts.map { it.incoming }.toSet())`。
    var cleanCount: Int {
        let conflictingCourses = Set(conflicts.map(\.incoming))
        let cleanCourses = parseResult.courses.filter { !conflictingCourses.contains($0) }
        return groupCoursesForList(cleanCourses).count
    }
}

/// Preview and confirmation belong to the same document. Replacing it invalidates old actions.
struct ImportPreviewSession {
    var preview: ImportPreview? = nil
    var pendingMode: ImportApplyMode? = nil
    var confirmedPreview: ImportPreview? = nil
    var confirmedTableName = ""
    var confirmedStartDate = ""
    var confirmedTimeJson = ""
    var confirmedBindPeriodTableId: Int64? = nil
    // #571 补充: 「覆盖当前课表」确认框的备份开关, 默认开(← 对齐安卓默认值)。
    var confirmedBackupOriginal = true

    mutating func replacePreview(_ preview: ImportPreview?) {
        self = ImportPreviewSession(preview: preview)
    }

    /// Failed saves retain the same presented draft, including the dialog's edited name.
    mutating func completeImportIfSaved(_ save: () -> Bool) -> Bool {
        guard save() else { return false }
        replacePreview(nil)
        return true
    }
}

/// 覆盖已有课表的确认框起始值(← 对齐安卓 ImportSheet.kt ReplacePrefill, #571)。
struct ReplacePrefill: Equatable {
    var tableName: String
    var startDate: String
    var timeJson: String
    var bindPeriodTableId: Int64?
}

/// 导入内容赢; 导入没声明的字段沿用课表自身的值。已绑定的共享作息表继续绑定,
/// 除非导入声明了不同的节次(与当季生效的节次比也算同一套, 不因换季解绑)。
/// ← 对齐安卓 ImportSheet.kt replacePrefill。
func replacePrefill(_ parsed: ScheduleParser.ParseResult, table: TimeTableEntity, bound: PeriodTableEntity?) -> ReplacePrefill {
    let declared = !parsed.timeJson.isEmpty
    let todayKey = HolidayTransferOps.dayKey(Date())
    let keepBound: PeriodTableEntity? = bound.flatMap { candidate -> PeriodTableEntity? in
        let rows = TimeTableUtils.parseTimeSlotRows(parsed.timeJson)
        let matches = !declared
            || rows == TimeTableUtils.parseTimeSlotRows(candidate.timeJson)
            || rows == TimeTableUtils.parseTimeSlotRows(candidate.timeJson(forDateKey: todayKey))
        return matches ? candidate : nil
    }
    let timeJson: String
    if let keepBound {
        timeJson = keepBound.timeJson
    } else {
        timeJson = TimeTableUtils.mergeMostComplete(
            currentJson: declared ? "" : table.timeJson,
            incomingJson: parsed.timeJson,
            requiredNodeCount: max(parsed.nodesPerDay, parsed.courses.map { $0.startNode + $0.step - 1 }.max() ?? 0))
    }
    let nameDeclared = !parsed.tableName.isEmpty && !parsed.undeclared.contains(.name)
    let startDateDeclared = !parsed.startDate.isEmpty && !parsed.undeclared.contains(.startDate)
    return ReplacePrefill(
        tableName: nameDeclared ? parsed.tableName : table.name,
        startDate: startDateDeclared ? parsed.startDate : table.startDate,
        timeJson: timeJson,
        bindPeriodTableId: keepBound?.id)
}

/// 没声明周数的导入可以把课表延长, 不能缩短(课程实际到达的最大周次兜底)。
/// ← 对齐安卓 ImportSheet.kt replacedMaxWeek。
func replacedMaxWeek(_ parsed: ScheduleParser.ParseResult, currentMaxWeek: Int) -> Int {
    let declared: Int? = (parsed.maxWeek > 0 && !parsed.undeclared.contains(.maxWeek)) ? parsed.maxWeek : nil
    return max(declared ?? currentMaxWeek, parsed.courses.map(\.endWeek).max() ?? 0)
}

/// ← 对齐安卓 ImportSheet.kt acceptPreview: `else if (value.parseResult.courses.isEmpty())`
/// 一支, 在预览弹窗弹出前就把"什么都没解析到"的情况拦掉 —— 这份解析结果没有课程可以
/// 展示, 也就没有"覆盖当前课表"/"追加"/"新建"可言, 不能让用户点进一个空预览再点按钮
/// 落到仓库层才报错。纯作息导入(courses 为空但带 periodTable)是既有的合法例外,
/// 走的是 PurePeriodImportDialog, 不受这里拦截。
func parseResultShowableInPreview(_ parsed: ScheduleParser.ParseResult) -> Bool {
    !parsed.courses.isEmpty || parsed.periodTable != nil
}

// 外部打开 json → 主壳 pendingImportText(← MainActivity companion, iOS 为全局)
enum PendingImportText {
    static let changedNotification = Notification.Name("sleepy.import.pending.changed")
    private(set) static var deliveryID: UUID?
    static var value: String? = nil {
        didSet {
            deliveryID = value == nil ? nil : UUID()
            NotificationCenter.default.post(name: changedNotification, object: nil)
        }
    }

    static func take() -> String? {
        guard let text = value else { return nil }
        value = nil
        return text
    }
}

/// 导入链路的报错弹窗: 标题沿用 jw_error_dialog_title, 确认键为关闭。
struct ImportErrorDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        CenteredPickerDialog(title: L10n.format("jw_error_dialog_title"), maxContentHeight: 320,
                             onDismiss: onDismiss,
                             footer: AnyView(DialogActionButtons(
                                 confirmText: L10n.format("action_close"),
                                 onConfirm: onDismiss,
                                 confirmIdentifier: "import_error_dismiss"))) {
            Text(message)
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.error)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("import_error_message")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("import_error_dialog")
    }
}

/// 格式详情弹窗键(ImportFormat, sheet(item:) 驱动)
enum ImportFormatKey: String, Identifiable, CaseIterable {
    case wakeupShare, wakeupJson, ics, csv, html, plain
    var id: String { rawValue }

    /// L10n key 前缀(wakeupShare → wakeup_share, 其余同 rawValue)
    var l10nKey: String {
        switch self {
        case .wakeupShare: return "wakeup_share"
        case .wakeupJson: return "wakeup_json"
        case .ics, .csv, .html, .plain: return rawValue
        }
    }

    /// AI 提示词，显示与复制共用
    static var aiPromptText: String { L10n.t("ai_prompt_text") }

    /// 什么时候用(← format_*_when)
    var whenText: String { L10n.format("format_\(l10nKey)_when") }
    /// 识别要求条目(← string-array format_*_spec, 扁平化为 _0.._n)
    var specItems: [String] {
        var items: [String] = []
        var i = 0
        while L10n.has("format_\(l10nKey)_spec_\(i)") {
            items.append(L10n.format("format_\(l10nKey)_spec_\(i)"))
            i += 1
        }
        return items
    }
    /// 示例(← format_*_example)
    var exampleText: String {
        // plain 的资源已是最终文字, 再解码会破坏示例里的反斜杠
        if self == .plain { return L10n.t("format_plain_example") }
        return Self.decodeAndroidResourceEscapes(L10n.format("format_\(l10nKey)_example"))
    }

    /// Decode the migrated Android resource layer once. A doubled backslash
    /// belongs to the example itself, such as an ICS DESCRIPTION's literal \n.
    static func decodeAndroidResourceEscapes(_ value: String) -> String {
        var output = ""
        output.reserveCapacity(value.utf8.count)
        var characters = value.makeIterator()
        while let character = characters.next() {
            guard character == "\\", let escaped = characters.next() else {
                output.append(character)
                continue
            }
            switch escaped {
            case "n": output.append("\n")
            case "t": output.append("\t")
            case "\\": output.append("\\")
            default:
                output.append("\\")
                output.append(escaped)
            }
        }
        return output
    }
}

/// 从其他应用打开/分享文件、正在等用户选「新建」还是「追加到已有课表」的那一份预览,
/// 和已经定好的追加目标(← 对齐安卓 ImportSheet.kt externalImport 状态)。
private struct ExternalImportChoice {
    let preview: ImportPreview
    let target: TimeTableEntity
}

/// 草稿列表与教务导入是同一页面上的两个 .sheet; 用户点「恢复」时前一个还在收起动画里,
/// 同一帧内再挂后一个 SwiftUI 可能直接吞掉, 点「恢复」后什么都不出现。
/// 改为先记下待恢复的草稿编号关闭列表, 等列表 sheet 的 onDismiss 真正触发(收起动画
/// 走完)后再取出编号弹教务导入页; 直接关掉列表时没有记录, 不弹出任何页面。
enum DraftRestoreHandoff {
    /// 取出 [pending] 的值并清空, 不论是否有值; 可单测的小纯函数, 不依赖 SwiftUI。
    static func take(_ pending: inout String?) -> String? {
        defer { pending = nil }
        return pending
    }
}

struct ImportSheet: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.localCoursePalette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: ScheduleViewModel
    let onDismiss: () -> Void
    var onImported: () -> Void = {}
    // ← 对齐安卓 #575: 草稿箱入口回到本页返回栏右上角, 底部弹层展示/恢复/删除
    // (见下方 showDrafts); drafts/onDeleteDraft 由 SleepyApp 的 importDrafts 真源提供。
    var drafts: [ImportDraftRowModel] = []
    var onDeleteDraft: (String) -> Void = { _ in }
    var onJwDismissed: () -> Void = {}
    var canCreateNewTable = false
    var targetTableId: Int64? = nil
    var initialImportText: String? = nil
    var onManualCourseSaved: () -> Void = {}

    @State private var consumedInitialImport = false
    @State private var jwPresentation: JwImportPresentation? = nil
    @State private var showDrafts = false
    /// 待恢复的草稿编号 — showDrafts 关闭动画走完(onDismiss)后才弹教务导入页,
    /// 避免与列表 sheet 的收起同帧抢着挂载下一个 sheet。见 DraftRestoreHandoff。
    @State private var pendingRestoreDraftId: String? = nil
    @State private var jwActiveImport = false
    @State private var jwReturn = JwImportReturnState(origin: .importMethods)
    @State private var textExpanded = false
    @State private var inputText = ""
    @State private var importInputHeight: CGFloat = 160
    @State private var inputRevealRequest = 0
    @FocusState private var fieldFocused: Bool
    @State private var editorFocused = false
    @State private var isLoading = false
    // 读文件与解析在后台进行; 单独记状态, 被新的投递作废时一并复位。
    @State private var isParsing = false
    @State private var topScrolled = false
    @State private var errorMsg: String? = nil
    @State private var previewSession = ImportPreviewSession()
    // v1.0.56 T9: 纯作息导入 — 解析结果只有作息表没课程时, 走独立确认框(只建作息表)
    @State private var purePeriodName = ""
    // ← 原版本 snackbar.showSnackbar(import_success): 导入成功提示(不再跳编辑页)
    @State private var successMsg: String? = nil
    @State private var showFilePicker = false
    @State private var detailFormat: ImportFormatKey? = nil
    @State private var showWakeUpShare = false
    @State private var wakeUpShareText = ""
    @State private var pendingWakeUpJSON: String?
    @State private var showExistingTables = false
    @SleepyNavigationState private var pendingSelection: ImportPreview? = nil
    @State private var selectedPreview: ImportPreview? = nil
    @State private var preparationId = UUID()
    @SleepyNavigationState private var manualEditor: ManualEditorSession? = nil
    @State private var cachedPeriodTables: [PeriodTableEntity] = []
    // 从其他应用打开/分享文件时, 已有课表就先问新建还是追加; 没有课表时跳过这步直接
    // 新建(← 对齐安卓 externalImport 状态)。应用内「从文件导入」按钮不走这个状态。
    @State private var externalImportChoice: ExternalImportChoice? = nil

    private var canImport: Bool {
        !isLoading && (targetTableId == nil || viewModel.state.tables.contains { $0.id == targetTableId })
    }

    var body: some View {
        let state = viewModel.state
        VStack(spacing: 0) {
        SettingsTopBar(title: L10n.format(targetTableId != nil ? "add_course_title" : "create_table_title"),
                       scrolled: topScrolled,
                       onBack: onDismiss) {
            ImportDraftsButton(onClick: { showDrafts = true })
        }
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if targetTableId != nil {
                    ImportMethodRow(id: "import_existing", icon: "doc.on.doc",
                                    label: L10n.format("add_course_from_existing")) {
                        errorMsg = nil
                        showExistingTables = true
                    }.disabled(!canImport)
                    if !state.tables.contains(where: { $0.id == targetTableId }) {
                        Text(L10n.format("manage_no_table_hint"))
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.onSurfaceVariant)
                            .padding(4)
                            .accessibilityIdentifier("import_invalid_target_hint")
                    }
                }

                // 行 1: 教务直连
                ImportMethodRow(id: "import_jw", icon: "qrcode", label: L10n.format("import_jw")) {
                    jwPresentation = JwImportPresentation()
                }.disabled(!canImport)
                // 行 2: 从文本导入(可折叠)
                ImportMethodRow(id: "import_text", icon: "doc.text",
                                label: L10n.format("import_paste"),
                                trailing: textExpanded ? "chevron.up" : "chevron.down") {
                    withAnimation { textExpanded.toggle() }
                }
                if textExpanded {
                    VStack(spacing: 12) {
                        importPasteCard
                        Button {
                            if WakeUpShareClient.looksLikeShareCode(inputText) {
                                presentWakeUpShare(inputText)
                                return
                            }
                            prepareImport(inputText, presentationDelay: true)
                        } label: {
                            Text(isParsing ? L10n.format("import_parsing") : L10n.format("import_preview"))
                                .font(SleepyTypography.labelLarge)
                                .foregroundColor(colors.onPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: style == .liquidGlass ? nil : 48)
                                .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.primary, prominent: true)
                        }
                        .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                        .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
                        .tint(colors.primary)
                        .accessibilityIdentifier("import_preview_btn")
                        .disabled(!canImport || inputText.isEmpty || isParsing)
                    }
                    .padding(.leading, 52)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
                    .id("import_paste_focus_target")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                ImportMethodRow(id: "import_ai", icon: "sparkles", label: L10n.format("ai_prompt_title")) {
                    UIPasteboard.general.string = ImportFormatKey.aiPromptText
                    showSuccess(L10n.format("copied"))
                }.disabled(!canImport)

                if targetTableId != nil {
                    ImportMethodRow(id: "import_manual", icon: "plus",
                                    label: L10n.format("add_course_manual"), onClick: beginManualCourse)
                        .disabled(!canImport)
                } else if canCreateNewTable {
                    ImportMethodRow(id: "manage_new_table", icon: "plus",
                                    label: L10n.format("manage_create_blank_table"), onClick: beginManualTable)
                        .disabled(!canImport)
                }

                // 行 3: 从文件导入
                ImportMethodRow(id: "import_file", icon: "square.and.arrow.up", label: L10n.format("import_file")) {
                    showFilePicker = true
                }.disabled(!canImport)

                Spacer().frame(height: 24)

                // 支持的导入类型
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.format("import_supported_formats"))
                        .font(SettingsLayout.cardTitleStyle)
                        .foregroundColor(colors.onSurface)
                        .padding(.bottom, SettingsLayout.headerGap)
                    FormatRow(id: "format_help_plain", name: L10n.format("format_plain"), desc: L10n.format("format_plain_desc")) {
                        detailFormat = .plain
                    }
                    FormatRow(id: "format_help_wakeup_share", name: L10n.format("format_wakeup_share"), desc: L10n.format("format_wakeup_desc")) {
                        detailFormat = .wakeupShare
                    }
                    FormatRow(id: "format_help_wakeup_json", name: L10n.format("format_wakeup_json"), desc: L10n.format("format_json_desc")) {
                        detailFormat = .wakeupJson
                    }
                    FormatRow(id: "format_help_ics", name: L10n.format("format_ics"), desc: L10n.format("format_ics_desc")) {
                        detailFormat = .ics
                    }
                    FormatRow(id: "format_help_csv", name: L10n.format("format_csv"), desc: L10n.format("format_csv_desc")) {
                        detailFormat = .csv
                    }
                    FormatRow(id: "format_help_html", name: L10n.format("format_html"), desc: L10n.format("format_html_desc")) {
                        detailFormat = .html
                    }
                }
                .padding(SettingsLayout.cardInset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceContainer)
                .cornerRadius(SleepyShapes.large)

                Spacer().frame(height: 24)
            }
            .padding(.horizontal, SettingsLayout.pageInset)
            .padding(.vertical, 8)
            .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
            .background {
                if #unavailable(iOS 16.0) {
                    ImportNativeKeyboardDismissal().frame(width: 0, height: 0)
                }
            }
        }
        .coordinateSpace(name: SettingsTopBarScrollProbe.space)
        .accessibilityIdentifier("import_methods_scroll")
        .modifier(ImportMethodsKeyboardDismissal())
        .background(colors.background)
        .background(GeometryReader { geometry in
            Color.clear
                .onAppear { updateImportInputViewport(geometry.size) }
                .onChange(of: geometry.size) { size in
                    updateImportInputViewport(size)
                }
        })
        .onChange(of: fieldFocused) { _ in requestImportInputReveal() }
        .onChange(of: editorFocused) { _ in requestImportInputReveal() }
        .onChange(of: textExpanded) { expanded in
            if !expanded { setPasteInputFocused(false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
            requestImportInputReveal()
        }
        .task(id: inputRevealRequest) {
            await revealImportInput(using: proxy)
        }
        // ← 原版本 SnackbarHost + LaunchedEffect(importJustApplied):
        //   导入成功提示(不再跳编辑课表页), 底部胶囊浮层, 复用 JwImportFlow statusMsg 同款
        // UI 测试态延到 6s(← ExportScreen/MineScreen 同款): 串行套件
        // 下确认 sheet dismiss + 快照延迟会错过较短的存活窗口。
        .sleepySnackbar($successMsg, identifier: "import_success_snackbar",
                        duration: ProcessInfo.processInfo.arguments.contains("-SLEEPY_UI_TEST_SEED") ? 6 : 4)
        // The window queues later deliveries until this presentation dismisses,
        // preserving the current input, preview, target and any nested JW flow.
        .onAppear { consumePendingImportText() }
        .fileImporter(isPresented: $showFilePicker,
                      allowedContentTypes: [.json, .plainText, .text, .html, .data],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                prepareImport(fileAt: url)
            case .failure(let e):
                errorMsg = L10n.format("read_failed", e.localizedDescription)
            }
        }
        // 错误反馈通道: 与应用内其余弹窗同款的居中弹窗, 只关窗不退页。
        .centeredDialog(isPresented: Binding(
            get: { errorMsg != nil && previewSession.preview == nil && !showExistingTables },
            set: { if !$0 { errorMsg = nil } }
        )) {
            ImportErrorDialog(message: errorMsg ?? "", onDismiss: { errorMsg = nil })
        }
        // 从其他应用打开/分享文件、已有课表可追加时的「新建或追加」选择
        // (← 对齐安卓 externalImport?.let { ExternalImportTargetDialog(...) })。
        .centeredDialog(isPresented: Binding(
            get: { externalImportChoice != nil },
            set: { if !$0 { externalImportChoice = nil } }
        )) {
            if let choice = externalImportChoice {
                ExternalImportTargetDialog(tableName: choice.target.name,
                    onNewTable: {
                        externalImportChoice = nil
                        acceptExternalNewTable(choice.preview)
                    },
                    onAppend: {
                        externalImportChoice = nil
                        acceptExternalAppend(choice.preview, target: choice.target)
                    },
                    onDismiss: { externalImportChoice = nil })
            }
        }
        .centeredDialog(isPresented: $showExistingTables) {
            existingTablesDialog
        }
        .sleepyNavigationPage(item: Binding(
            get: { pendingSelection.map { PreviewBox(preview: $0) } },
            set: { if $0 == nil { pendingSelection = nil } }
        ), changes: _pendingSelection.changes, onDismiss: {
            guard let selected = selectedPreview else { return }
            selectedPreview = nil
            previewSession.replacePreview(selected)
        }, canvas: { colors.background.ignoresSafeArea() }) { box in
            CourseSelectionSheet(parseResult: box.preview.parseResult, onConfirm: { keys in
                guard pendingSelection?.id == box.preview.id else { return }
                do {
                    let filtered = try AddCoursesImport.filtered(box.preview.parseResult, selectedKeys: keys)
                    selectedPreview = Self.buildImportPreview(filtered, targetTableId: box.preview.targetTableId,
                        sourceDraftId: box.preview.sourceDraftId)
                    pendingSelection = nil
                } catch { errorMsg = error.localizedDescription }
            }, onDismiss: { pendingSelection = nil })
        }
        // Keep the parsed document and every confirmation inside one modal presenter.
        .centeredDialog(isPresented: Binding(
            get: { previewSession.preview != nil },
            set: { if !$0 && !isLoading { previewSession.replacePreview(nil) } }
        )) {
            if let preparedPreview = previewSession.preview {
            let box = PreviewBox(preview: preparedPreview)
            Group {
            // v1.0.56 T9: 纯作息导入(只有 P 区块/节次, 零课程) — 不进课程确认框,
            // 弹独立命名框(预填全局唯一名, 用户可改), 确认只建作息表不建空课表。
            if box.preview.parseResult.courses.isEmpty, let pt = box.preview.parseResult.periodTable {
                PurePeriodImportDialog(
                    parsed: pt,
                    suggestUniqueName: { Self.suggestPurePeriodName(for: pt, state: state, viewModel: viewModel) },
                    courseTableNames: state.tables.map { $0.name },
                    periodTableNames: cachedPeriodTables.map { $0.name },
                    isApplying: isLoading,
                    onDismiss: {
                        guard !isLoading, previewSession.preview?.id == box.preview.id else { return }
                        previewSession.replacePreview(nil)
                    },
                    onConfirm: { candidate in
                        guard previewSession.preview?.id == box.preview.id else { return }
                        isLoading = true
                        let saved = previewSession.completeImportIfSaved {
                            ImportSheet.applyPurePeriodImport(name: candidate, parsed: pt,
                                                              onImported: onImported) { msg in errorMsg = msg }
                        }
                        isLoading = false
                        guard saved else { return }
                        // ← 原版本 importJustApplied=true → snackbar 明示已落库
                        showSuccess(L10n.format("import_success"))
                    })
            } else if canCreateNewTable && targetTableId == nil {
                confirmDialogContent
            } else {
            ImportPreviewDialog(preview: box.preview,
                                courseDecision: targetTableId != nil,
                                isApplying: isLoading,
                                onCourseApply: { decision in applyCourseImport(box.preview, decision: decision) },
                                showConfirm: previewSession.pendingMode != nil,
                                onConfirmDismiss: { previewSession.pendingMode = nil },
                                confirmContent: { AnyView(confirmDialogContent) },
                                onDismiss: {
                                    guard !isLoading, previewSession.preview?.id == box.preview.id else { return }
                                    previewSession.replacePreview(nil)
                                }) { mode in
                guard let currentPreview = previewSession.preview,
                      currentPreview.id == box.preview.id else { return }
                let existingTable = Self.effectiveTargetTable(currentPreview.targetTableId)
                if mode == .replaceCurrent, let existingTable {
                    // #571/undeclared: 覆盖已有课表时, 解析器没声明的名称/开学日期/
                    // 作息要沿用原课表, 不能写成解析器自己的占位文案和今天的日期
                    // (对齐安卓 ImportSheet.kt replacePrefill)。
                    let bound = existingTable.periodTableId.flatMap { id in
                        cachedPeriodTables.first { $0.id == id }
                    }
                    let prefill = replacePrefill(currentPreview.parseResult, table: existingTable, bound: bound)
                    previewSession.confirmedStartDate = prefill.startDate
                    previewSession.confirmedTableName = prefill.tableName
                    previewSession.confirmedTimeJson = prefill.timeJson
                    previewSession.confirmedBindPeriodTableId = prefill.bindPeriodTableId
                } else {
                previewSession.confirmedStartDate = currentPreview.parseResult.startDate.isEmpty
                    ? (existingTable?.startDate ?? Self.todayISO())
                    : currentPreview.parseResult.startDate
                previewSession.confirmedTableName = currentPreview.parseResult.tableName.isEmpty
                    ? (existingTable?.name ?? L10n.format("default_table_name"))
                    : currentPreview.parseResult.tableName
                // v7.10.16k 无损合并(用户 2026-09-03「哪个大用哪个, 最完整优先」):
                // 不再 ifBlank 单选 — 老表作息与导入作息逐节合并, 节次数取双方最大,
                // 并拓到导入课程实际到达的最大节。导入源 13 节绝不被老表 10 节压小。
                previewSession.confirmedTimeJson = TimeTableUtils.mergeMostComplete(
                    currentJson: existingTable?.timeJson ?? "",
                    incomingJson: currentPreview.parseResult.timeJson,
                    requiredNodeCount: currentPreview.parseResult.nodesPerDay)
                }
                // ★ 架构对齐 原版本 v1.0.62 (ImportSheet.kt: `if (preview != null &&
                //   pendingMode != null)` 同时组合 ImportPreviewDialog 与 ImportConfirmDialog):
                //   原版本 的预览**不关**, 确认框作为第二个 Dialog 叠在上面, 两者共存。
                //   iOS 早期把确认框做成宿主上的第二个 .sheet, 并靠"先 preview = nil 再延时
                //   0.45s 置 pendingMode"绕开同宿主双 sheet 冲突 —— 结果第二个 sheet 在预览
                //   dismiss 途中被丢弃, 用户看到"点了没反应"(ManageImportUITests
                //   testFullTextImportFlow 失败: 确认对话框未弹出)。
                //   现改为: 预览 sheet 保持打开, 确认框作为**预览 sheet 内部的一层 overlay**
                //   呈现(见 ImportPreviewDialog 的 showConfirm/confirmContent), 与原实现
                //   双对话框同构; 无延时, 无"先关预览"。
                // v7.10.13 追加模式: 追加到已存在的课表, 命名由目标课表自带, 不需要再问用户 —
                // 直接走 applyImportPreview, 跳过 ImportConfirmDialog(LaunchedEffect)。
                // ★ 无需延时: 追加分支不弹确认框, 预览 sheet 保持打开直到导入完成,
                //   不存在"第二个 presentation 被丢弃"的竞态。
                if mode == .appendNonConflict || mode == .appendAll {
                    let p = currentPreview
                    isLoading = true
                    let importedId = ImportSheet.applyImportPreview(
                        preview: p, mode: mode,
                        confirmedStartDateRaw: p.parseResult.startDate.isEmpty
                            ? (existingTable?.startDate ?? Self.todayISO())
                            : p.parseResult.startDate,
                        confirmedTableName: existingTable?.name ?? "",
                        confirmedTimeJson: TimeTableUtils.mergeMostComplete(
                            currentJson: existingTable?.timeJson ?? "",
                            incomingJson: p.parseResult.timeJson,
                            requiredNodeCount: p.parseResult.nodesPerDay),
                        onImported: { finishImported(p) }) { msg in errorMsg = msg }
                    isLoading = false
                    guard importedId != nil else { return }
                    previewSession.replacePreview(nil)
                    isLoading = false
                    // ← 原版本: 导入成功不再跳编辑课表页(假保存闸), snackbar 明示已落库
                    showSuccess(L10n.format("import_success"))
                    return
                }
                // ← 原版本: preview 保持非 nil, pendingMode 同步置位;
                //   确认框作为第二个 Dialog 叠在预览之上(见预览 sheet 内的 overlay)。
                previewSession.confirmedPreview = currentPreview
                refreshPeriodTablesCache()
                previewSession.pendingMode = mode
            }
            }
            }
            .id(box.id)
            .centeredDialog(isPresented: Binding(
                get: { errorMsg != nil },
                set: { if !$0 { errorMsg = nil } }
            )) {
                ImportErrorDialog(message: errorMsg ?? "", onDismiss: { errorMsg = nil })
            }
            }
        }
        .sheet(isPresented: $showWakeUpShare, onDismiss: {
            guard let json = pendingWakeUpJSON else { return }
            pendingWakeUpJSON = nil
            prepareImport(json)
        }) {
            WakeUpShareImportSheet(initialText: wakeUpShareText, onResolved: { json in
                pendingWakeUpJSON = json
                ImportSheet.dismissKeyboard()
                showWakeUpShare = false
            }, onCancel: {
                pendingWakeUpJSON = nil
                showWakeUpShare = false
            })
            .environment(\.localWakeUpColors, colors)
        }
        // 原生子 sheet 保留导入方式页及其输入；不拆父页、不用延时换 presentation。
        .sheet(item: $jwPresentation, onDismiss: handleJwDismissed) { presentation in
            JwImportFlow(onFinish: { outcome in
                jwReturn.record(outcome)
                jwPresentation = nil
            }, incomingDraftId: presentation.draftId,
               onActiveImportChanged: { jwActiveImport = $0 },
               targetTableId: targetTableId, newTableOnly: canCreateNewTable && targetTableId == nil)
                .environment(\.localWakeUpColors, colors)
                .environment(\.localCoursePalette, palette)
                .preferredColorScheme(colorScheme)
                .interactiveDismissDisabled(jwActiveImport)
                .sheetDragIndicator(.visible)
        }
        // 格式详情弹窗 ("支持格式"每行 ⓘ 点开)
        .centeredDialog(isPresented: Binding(get: { detailFormat != nil }, set: { if !$0 { detailFormat = nil } })) {
            if let fmt = detailFormat {
                FormatDetailDialog(format: fmt, onDismiss: { detailFormat = nil })
            }
        }
        // 草稿入口: 添加课表页/添加课程页返回栏右上角, 没有草稿时也显示(← 对齐安卓 #575)。
        // 恢复复用与「教务直连」入口同一套 jwPresentation 呈现 — 成功写入后自动关闭本页、
        // 取消或保留草稿仍停留, 行为与直接教务导入一致, 不需要另一套退出语义。
        .sheet(isPresented: $showDrafts, onDismiss: {
            guard let draftId = DraftRestoreHandoff.take(&pendingRestoreDraftId) else { return }
            jwPresentation = JwImportPresentation(draftId: draftId)
        }) {
            ImportDraftSheet(
                drafts: drafts,
                onRestore: { draftId in
                    pendingRestoreDraftId = draftId
                    showDrafts = false
                },
                onDelete: { onDeleteDraft($0) }
            )
            .environment(\.localWakeUpColors, colors)
            .preferredColorScheme(colorScheme)
        }
        }
        }
        .background(colors.background)
        // Cover the complete methods page, including its toolbar, while keeping
        // its paste/preview draft alive below the manual editor.
        .sleepyNavigationPage(item: Binding(
            get: { manualEditor },
            set: { if $0 == nil { dismissManualEditor() } }
        ), changes: _manualEditor.changes, canvas: { colors.background.ignoresSafeArea() }) { session in
            manualEditorContent(session)
                .environment(\.localWakeUpColors, colors)
                .environment(\.localCoursePalette, palette)
                .environment(\.sleepyUIStyle, style)
                .preferredColorScheme(colorScheme)
        }
    }

    @ViewBuilder
    private func manualEditorContent(_ session: ManualEditorSession) -> some View {
        switch session {
        case .newTable(let tableId, _):
            EditTableScreen(viewModel: viewModel,
                            tableId: tableId,
                            pendingNewTableId: tableId,
                            onDismiss: dismissManualEditor,
                            onDiscardPending: dismissManualEditor,
                            onSaved: finishManualEditor,
                            onDeleted: finishManualEditor)
        case .course(let tableId):
            AddCourseScreen(viewModel: viewModel,
                            onDismiss: dismissManualEditor,
                            onSaved: finishManualEditor,
                            targetTableId: tableId)
        }
    }

    private func beginManualTable() {
        guard manualEditor == nil, canCreateNewTable, targetTableId == nil, canImport else { return }
        setPasteInputFocused(false)
        Self.dismissKeyboard()
        let fallbackId = viewModel.state.currentTable?.id
        let tableId = viewModel.createEmptyTable(commitSelection: false)
        guard tableId != 0 else { return }
        manualEditor = .newTable(id: tableId, fallbackId: fallbackId)
    }

    private func beginManualCourse() {
        guard manualEditor == nil, let targetTableId, canImport else { return }
        setPasteInputFocused(false)
        Self.dismissKeyboard()
        manualEditor = .course(targetTableId: targetTableId)
    }

    private func dismissManualEditor() {
        guard let session = manualEditor else { return }
        manualEditor = nil
        if case .newTable(let tableId, let fallbackId) = session {
            viewModel.discardNewTable(tableId, fallbackId: fallbackId)
        }
    }

    private func finishManualEditor() {
        guard let session = manualEditor else { return }
        // Resolve the pending editor before SwiftUI dismisses its child sheet.
        manualEditor = nil
        if case .course = session { onManualCourseSaved() }
    }

    private func updateImportInputViewport(_ size: CGSize) {
        // A short landscape sheet still needs an editable line and room above
        // the keyboard. Publish only the clamped height used by the card, so
        // keyboard/rotation layout does not repeatedly change unrelated state.
        let height = min(160, max(44, floor(size.height - 80)))
        if importInputHeight != height { importInputHeight = height }
        requestImportInputReveal()
    }

    private var isPasteInputFocused: Bool {
        if #available(iOS 17.0, *) { return fieldFocused }
        return editorFocused
    }

    private func setPasteInputFocused(_ focused: Bool) {
        if #available(iOS 17.0, *) {
            fieldFocused = focused
        } else {
            editorFocused = focused
        }
    }

    @ViewBuilder
    private var importPasteCard: some View {
        // On iOS 16.4, wrapping SwiftUI TextField/TextEditor inside `.accessibilityElement(children: .contain)`
        // drops `import_paste_input` from AX when a pushed navigation child pops back to this sheet.
        // Keep the background viewport element sibling to a direct UIKit UITextView on < iOS 17.
        if #available(iOS 17.0, *) {
            TextField(L10n.format("import_paste_hint"), text: $inputText, axis: .vertical)
                .lineLimit(1...8)
                .focused($fieldFocused)
                .accessibilityIdentifier("import_paste_input")
                .padding(12)
                .frame(height: importInputHeight, alignment: .topLeading)
                .background(colors.surfaceContainerHighest)
                .cornerRadius(SleepyTheme.fieldShape)
                .contentShape(Rectangle())
                .onTapGesture { fieldFocused = true }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("import_paste_viewport")
        } else {
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { editorFocused = true }
                    .accessibilityElement()
                    .accessibilityIdentifier("import_paste_viewport")
                ImportPasteTextView(
                    text: $inputText,
                    isFocused: $editorFocused,
                    placeholder: L10n.format("import_paste_hint"),
                    textColor: UIColor(colors.onSurface),
                    placeholderColor: .placeholderText
                )
                .padding(12)
            }
            .frame(height: importInputHeight, alignment: .topLeading)
            .background(colors.surfaceContainerHighest)
            .cornerRadius(SleepyTheme.fieldShape)
        }
    }

    private func requestImportInputReveal() {
        guard textExpanded && isPasteInputFocused else { return }
        inputRevealRequest &+= 1
    }

    @MainActor
    private func revealImportInput(using proxy: ScrollViewProxy) async {
        guard textExpanded && isPasteInputFocused else { return }
        // Geometry and keyboard notifications arrive in a burst during rotation.
        // The view task cancels the previous request and waits for settled layout.
        do { try await Task.sleep(nanoseconds: 100_000_000) }
        catch { return }
        guard !Task.isCancelled && textExpanded && isPasteInputFocused else { return }
        // Reveal is part of keyboard layout, not another scroll animation racing
        // UIKit's rotation/caret positioning. Also discard inherited animation.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            proxy.scrollTo("import_paste_focus_target", anchor: .top)
        }
    }

    private func handleJwDismissed() {
        SchoolSelectStateStore.shared.resetForNewEntry()
        jwActiveImport = false
        onJwDismissed()
        // 下滑/取消留在原父页；成功仅在子 sheet 动画结束后关闭父页。
        if jwReturn.didDismiss() {
            onImported()
            onDismiss()
        }
    }

    /// ← 原版本: `if (preview != null && pendingMode != null)` 时把 ImportConfirmDialog
    ///   作为**第二个 Dialog** 叠在预览 Dialog 之上(两者共存, 预览不关)。
    ///   iOS 无"对话框叠对话框"这一层结构, 嵌套 .sheet(挂在预览 sheet 里的
    ///   NavigationView 根上)在 iOS 上会被静默丢弃 —— 表现为"点了导入模式没反应"。
    ///   对策: 确认框作为**预览 sheet 内部的一层 overlay**(同一 presented surface),
    ///   语义与 原版本 的双对话框叠放一致: 预览仍在下面, 确认框盖在上面。
    ///   ⚠️ overlay 必须落在**非** .accessibilityElement(children: .contain) 的
    ///   容器里, 否则确认框的标题会被预览层吞掉(XCUITest 找不到 import_confirm_title)。
    @ViewBuilder
    private var confirmDialogContent: some View {
        ImportConfirmDialog(
            startDate: previewSession.confirmedStartDate,
            tableName: previewSession.confirmedTableName,
            timeJson: previewSession.confirmedTimeJson,
            courses: previewSession.confirmedPreview?.parseResult.courses ?? [],
            droppedLines: previewSession.confirmedPreview?.parseResult.droppedLines ?? [],
            warnings: previewSession.confirmedPreview?.parseResult.warnings ?? [],
            isApplying: isLoading,
            // 从导入页直接新建时, 关掉确认框会丢弃本次解析; 其他入口回到预览。
            dismissTitle: L10n.format(canCreateNewTable && targetTableId == nil ? "cancel" : "back"),
            // 仅"创建新课表"或"追加为新课表"需要命名; 覆盖课表不强制重命名
            showTableName: previewSession.pendingMode == .importAsNew || previewSession.pendingMode == .appendAsNew,
            onTableNameChange: { previewSession.confirmedTableName = $0 },
            onStartDateChange: { previewSession.confirmedStartDate = $0 },
            onTimeJsonChange: { previewSession.confirmedTimeJson = $0 },
            onDismiss: {
                guard !isLoading else { return }
                if canCreateNewTable && targetTableId == nil { previewSession.replacePreview(nil) }
                else { previewSession.pendingMode = nil }
            },
            // v1.0.56 T6: 第三 Tab「作息表」
            periodTableOptions: cachedPeriodTables.map {
                PeriodTableOption(id: $0.id, name: $0.name, nodesPerDay: $0.nodesPerDay)
            },
            selectedPeriodTableId: previewSession.confirmedBindPeriodTableId,
            onSelectPeriodTable: { previewSession.confirmedBindPeriodTableId = $0 },
            periodTableTimeJsonById: Dictionary(
                uniqueKeysWithValues: cachedPeriodTables.map { ($0.id, $0.timeJson) }),
            // #571 补充: 只在「覆盖当前课表」显示备份开关, 默认开; 关闭时 applyImportPreview
            // 内部对 replaceTableWithImport 传 backupName: nil, 不产生备份表。
            showBackupToggle: previewSession.pendingMode == .replaceCurrent,
            backupOriginal: previewSession.confirmedBackupOriginal,
            onBackupOriginalChange: { previewSession.confirmedBackupOriginal = $0 },
            onConfirm: {
                guard let mode = previewSession.pendingMode, let currentPreview = previewSession.confirmedPreview,
                      currentPreview.id == previewSession.preview?.id else { return }
                isLoading = true
                // 「确认导入」= 唯一写库点, 点下即落库。之后不再跳编辑课表页 —
                // 那个页面有「保存」按钮, 会造成"没点保存数据也在"的假保存闸误导
                // (原版本 v1.0.56 已删跳转, 改 snackbar 明示 import_success)。
                let importedId = ImportSheet.applyImportPreview(
                    preview: currentPreview, mode: mode,
                    confirmedStartDateRaw: previewSession.confirmedStartDate,
                    confirmedTableName: previewSession.confirmedTableName,
                    confirmedTimeJson: previewSession.confirmedTimeJson,
                    backupOriginal: previewSession.confirmedBackupOriginal,
                    onImported: { finishImported(currentPreview) },
                    onError: { msg in errorMsg = msg },
                    bindPeriodTableId: previewSession.confirmedBindPeriodTableId)
                isLoading = false
                guard importedId != nil else { return }
                // ← 原版本: 导入成功预览一并关闭 (preview = null)
                previewSession.replacePreview(nil)
                isLoading = false
                showSuccess(L10n.format("import_success"))
            })
    }

    private static func todayISO() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// Consume the payload captured by this presentation exactly once. Later
    /// deliveries remain queued at the window and cannot change this target.
    private func consumePendingImportText() {
        guard !consumedInitialImport else { return }
        consumedInitialImport = true
        if let text = initialImportText,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // A new delivery invalidates every action and binding choice from the previous one,
            // including when this payload is invalid or must continue through the share flow.
            invalidatePreparedImport()
            errorMsg = nil
            if WakeUpShareClient.looksLikeShareCode(text) {
                presentWakeUpShare(text)
                return
            }
            prepareImport(text, isExternal: true)
        }
    }

    private func invalidatePreparedImport() {
        preparationId = UUID()
        isParsing = false
        pendingSelection = nil
        selectedPreview = nil
        previewSession.replacePreview(nil)
    }

    // isExternal: 这份文本是从其他应用打开/分享进来的(← 对齐安卓 acceptExternalPreview
    // 入口), 不是用户在本页粘贴框/文件选择器里自己给的 —— 只有这一种来源需要先问
    // 「新建还是追加到已有课表」。
    private func prepareImport(_ text: String, presentationDelay: Bool = false, isExternal: Bool = false) {
        invalidatePreparedImport()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMsg = L10n.format("import_content_empty")
            return
        }
        let deliveryId = preparationId
        let tableId = targetTableId ?? viewModel.state.selectedTableId ?? 0
        isParsing = true
        Task { @MainActor in
            let parsed = await Self.parseInBackground(text, defaultTableId: tableId)
            guard deliveryId == preparationId else { return }
            switch parsed {
            case .failure(let error):
                errorMsg = L10n.format("import_failed", error.localizedDescription)
            case .success(let result):
                if presentationDelay {
                    // 粘贴框仍占着键盘时弹预览, 预览底部按钮会落到屏幕外: 先收键盘再等一小拍。
                    ImportSheet.dismissKeyboard()
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard deliveryId == preparationId else { return }
                }
                let built = Self.buildImportPreview(result, targetTableId: tableId)
                if isExternal { acceptExternalPreview(built) } else { acceptPreview(built) }
            }
            isParsing = false
        }
    }

    private func prepareImport(fileAt url: URL) {
        invalidatePreparedImport()
        let deliveryId = preparationId
        isParsing = true
        Task { @MainActor in
            do {
                let text = try await Self.readInBackground(url)
                guard deliveryId == preparationId else { return }
                isParsing = false
                // 不要在这里 onDismiss() —— preview state 随 sheet 销毁, dialog 永远不弹
                if WakeUpShareClient.looksLikeShareCode(text) {
                    presentWakeUpShare(text)
                } else {
                    prepareImport(text)
                }
            } catch {
                guard deliveryId == preparationId else { return }
                isParsing = false
                errorMsg = L10n.format("read_failed", error.localizedDescription)
            }
        }
    }

    static func readInBackground(_ url: URL) async throws -> String {
        try await Task.detached(priority: .userInitiated) { () throws -> String in
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            return try ImportTextFile.read(url)
        }.value
    }

    static func parseInBackground(_ text: String, defaultTableId: Int64) async -> Result<ScheduleParser.ParseResult, Error> {
        await Task.detached(priority: .userInitiated) {
            ScheduleParser.parse(text, defaultTableId: defaultTableId)
        }.value
    }

    private func acceptPreview(_ preview: ImportPreview?) {
        guard let preview else { return }
        refreshPeriodTablesCache()
        do {
            if let targetTableId {
                _ = try AddCoursesImport.target(repository: ScheduleRepository(AppDatabase.getShared()), tableId: targetTableId)
                try AddCoursesImport.validate(preview.parseResult)
                pendingSelection = preview
            } else if parseResultShowableInPreview(preview.parseResult) {
                previewSession.replacePreview(preview)
                // Prepare before SwiftUI constructs the dialog's @State values.
                // An onAppear callback runs after its initial date/name were captured.
                if canCreateNewTable { configureNewTableConfirmation(preview) }
            } else {
                // 没有课程也没有作息表区块, 没什么可预览的, 直接报"内容为空",
                // 不进预览弹窗(← 对齐安卓 acceptPreview 的 courses.isEmpty 分支)。
                errorMsg = L10n.format("import_content_empty")
            }
        } catch { errorMsg = error.localizedDescription }
    }

    /// ← 对齐安卓 ImportSheet.kt acceptExternalPreview: 只在确实收到一份
    /// 带课程的预览、且至少有一张课表可以追加时才弹「新建或追加」选择; 没有课表、
    /// 或这份预览本身没有课程(例如纯作息导入), 一律照旧走普通 acceptPreview —— 后者
    /// 自己的分支已经分别处理了"没有课表直接新建"和"内容为空"两种情况。
    private func acceptExternalPreview(_ preview: ImportPreview?) {
        guard let preview, !preview.parseResult.courses.isEmpty else {
            acceptPreview(preview)
            return
        }
        let repo = ScheduleRepository(AppDatabase.getShared())
        let tables = (try? repo.getAllTables()) ?? []
        let target = externalAppendTarget(tables: tables,
            shownTableId: viewModel.state.selectedTableId, savedTableId: AppPrefs.shared.getCurrentTableId())
        guard let target else {
            acceptPreview(preview)
            return
        }
        externalImportChoice = ExternalImportChoice(preview: preview, target: target)
    }

    /// 选了「新建」: 丢掉已经解析出的目标课表(哪怕它原本是按首页选中课表算出来的),
    /// 强制按新课表(targetTableId=0)重建一份预览再走普通新建确认流程 ——
    /// 和应用内「创建新课表」入口完全同一条路径, 不另写一套。
    private func acceptExternalNewTable(_ preview: ImportPreview) {
        guard let retargeted = Self.buildImportPreview(preview.parseResult, targetTableId: 0) else { return }
        refreshPeriodTablesCache()
        previewSession.replacePreview(retargeted)
        if canCreateNewTable { configureNewTableConfirmation(retargeted) }
    }

    /// 选了「追加」: 按选好的目标课表重新跑一遍冲突检测(← 对齐安卓
    /// acceptPreview(buildImportPreview(value.parseResult, current.id, context))),
    /// 再复用"添加课程到指定课表"同一条验证/勾选流程(pendingSelection →
    /// CourseSelectionSheet → 普通 ImportPreviewDialog), 不另写一套导入。
    private func acceptExternalAppend(_ preview: ImportPreview, target: TimeTableEntity) {
        let repo = ScheduleRepository(AppDatabase.getShared())
        guard let retargeted = Self.buildImportPreview(preview.parseResult, targetTableId: target.id, repository: repo) else { return }
        do {
            _ = try AddCoursesImport.target(repository: repo, tableId: target.id)
            try AddCoursesImport.validate(retargeted.parseResult)
            refreshPeriodTablesCache()
            pendingSelection = retargeted
        } catch { errorMsg = error.localizedDescription }
    }

    private func configureNewTableConfirmation(_ preview: ImportPreview) {
        guard previewSession.preview?.id == preview.id else { return }
        refreshPeriodTablesCache()
        previewSession.confirmedPreview = preview
        previewSession.pendingMode = .importAsNew
        previewSession.confirmedStartDate = preview.parseResult.startDate.isEmpty ? Self.todayISO() : preview.parseResult.startDate
        previewSession.confirmedTableName = preview.parseResult.tableName.isEmpty ? L10n.format("default_table_name") : preview.parseResult.tableName
        previewSession.confirmedTimeJson = TimeTableUtils.mergeMostComplete(currentJson: "", incomingJson: preview.parseResult.timeJson,
            requiredNodeCount: max(preview.parseResult.nodesPerDay, preview.parseResult.courses.map { $0.startNode + $0.step - 1 }.max() ?? 0))
    }

    private func finishImported(_ preview: ImportPreview) {
        if let draftId = preview.sourceDraftId {
            try? ImportDraftRepository(AppDatabase.getShared()).delete(draftId)
        }
        onImported()
    }

    private func refreshPeriodTablesCache() {
        cachedPeriodTables = viewModel.loadAllPeriodTables()
    }

    private func applyCourseImport(_ displayed: ImportPreview, decision: CourseImportDecision) {
        guard !isLoading, let preview = previewSession.preview, preview.id == displayed.id,
              targetTableId == preview.targetTableId else { return }
        isLoading = true
        let saved = Self.applyCourseImport(preview: preview, decision: decision,
            onImported: { finishImported(preview) }, onError: { errorMsg = $0 })
        isLoading = false
        guard saved != nil else { return }
        previewSession.replacePreview(nil)
        showSuccess(L10n.format("import_success"))
    }

    private var existingTablesDialog: some View {
        CenteredPickerDialog(title: L10n.format("add_course_from_existing"), maxContentHeight: 320,
                             onDismiss: dismissExistingTables,
                             footer: AnyView(
            SleepyBlockActionButton(title: L10n.format("cancel"), secondary: true, action: dismissExistingTables)
                .accessibilityIdentifier("import_source_cancel")
        )) {
            VStack(alignment: .leading, spacing: 8) {
                let sources = viewModel.state.tables.filter { $0.id != targetTableId }
                if sources.isEmpty {
                    Text(L10n.format("add_course_no_source"))
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                        .accessibilityIdentifier("add_course_no_source")
                }
                ForEach(sources) { table in
                    Button {
                        guard canImport, let targetTableId else { return }
                        isLoading = true
                        defer { isLoading = false }
                        do {
                            let result = try AddCoursesImport.source(repository: ScheduleRepository(AppDatabase.getShared()),
                                sourceTableId: table.id, targetTableId: targetTableId)
                            invalidatePreparedImport()
                            showExistingTables = false
                            acceptPreview(Self.buildImportPreview(result, targetTableId: targetTableId))
                        } catch { errorMsg = error.localizedDescription }
                    } label: {
                        Text(table.name)
                            .font(SettingsLayout.itemStyle)
                            .foregroundColor(colors.primary)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(SleepyButtonStyle())
                    .disabled(!canImport)
                    .accessibilityIdentifier("import_source_\(table.id)")
                }
                if let errorMsg {
                    Text(errorMsg)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.error)
                        .accessibilityIdentifier("import_source_error")
                }
            }
        }
    }

    private func dismissExistingTables() {
        errorMsg = nil
        showExistingTables = false
    }

    private func presentWakeUpShare(_ text: String) {
        invalidatePreparedImport()
        pendingWakeUpJSON = nil
        wakeUpShareText = text
        ImportSheet.dismissKeyboard()
        showWakeUpShare = true
    }

    /// 成功提示(← snackbar.showSnackbar(importSuccessMessage)), 2.5s 自动消失由 overlay onAppear 管。
    /// onImported 由 applyImportPreview / applyPurePeriodImport 内部调用(同位)。
    private func showSuccess(_ msg: String) {
        withAnimation { successMsg = msg }
    }

    /// ← 原版本 LaunchedEffect 预填: 源名参与全局唯一名顺延(课程表∪作息表)
    static func suggestPurePeriodName(
        for pt: ScheduleParser.ParsedPeriodTable,
        state: ScheduleState,
        viewModel: ScheduleViewModel
    ) -> String {
        let courseNames = state.tables.map { $0.name }
        let periodNames = viewModel.loadAllPeriodTables().map { $0.name }
        return TimeTableUtils.suggestUniqueName(
            pt.name, courseTableNames: courseNames, periodTableNames: periodNames)
    }
}

/// Use the scroll view's own drag recognizer; a full-area SwiftUI drag competes
/// with UINavigationController's interactive return even when no keyboard is up.
private struct ImportMethodsKeyboardDismissal: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, *) {
            content.scrollDismissesKeyboard(.immediately)
        } else {
            content
        }
    }
}

/// The probe is inside the scroll content, so it configures only this ancestor.
private struct ImportNativeKeyboardDismissal: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) { view.configure() }
    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.restore() }

    final class Probe: UIView {
        private weak var scrollView: UIScrollView?
        private var previousMode: UIScrollView.KeyboardDismissMode?

        override func didMoveToWindow() { super.didMoveToWindow(); configure() }
        override func didMoveToSuperview() { super.didMoveToSuperview(); configure() }
        override func layoutSubviews() { super.layoutSubviews(); configure() }

        func configure() {
            var ancestor = superview
            while let view = ancestor {
                if let scroll = view as? UIScrollView {
                    guard scroll !== scrollView else { return }
                    restore()
                    scrollView = scroll
                    previousMode = scroll.keyboardDismissMode
                    scroll.keyboardDismissMode = .onDrag
                    return
                }
                ancestor = view.superview
            }
        }

        func restore() {
            if let scrollView, let previousMode, scrollView.keyboardDismissMode == .onDrag {
                scrollView.keyboardDismissMode = previousMode
            }
            scrollView = nil
            previousMode = nil
        }
    }
}

private enum ManualEditorSession: Identifiable {
    case newTable(id: Int64, fallbackId: Int64?)
    case course(targetTableId: Int64)

    var id: String {
        switch self {
        case .newTable(let id, _): return "table:\(id)"
        case .course(let targetTableId): return "course:\(targetTableId)"
        }
    }
}

// Identifiable 包装(sheet(item:) 需要)
// id 从解析后的预览实例读取，不能在 get 闭包里重新生成。
//   .sheet(item:) 的 get 闭包在每次父视图重绘时都会重新求值, 若 id 每次都是新的
//   UUID, SwiftUI 会认为"换了一个 item" → 旧 sheet 关闭 + 新 sheet 重新弹出。
//   点"导入模式"时父状态(pendingMode)一变就触发重绘 → 预览 sheet 被重新呈现,
//   呈现动画中容器停在起始位置(y=874), 模式按钮 frame 落到屏幕外
//   (y=1450…1594), XCUITest 报 "Activation point invalid"(ManageImportUITests
//   testFullTextImportFlow 失败)。稳定 id ⇒ 编辑只更新内容；新文档有独立 id，
//   即使名称、日期、课程数相同，也必须替换旧预览。
private struct PreviewBox: Identifiable {
    let preview: ImportPreview
    var id: UUID { preview.id }
}

// ← ImportMethodRow
private struct ImportMethodRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let id: String
    let icon: String
    let label: String
    var trailing: String? = nil
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 14) {
                Group {
                    if id == "import_manual" {
                        AndroidMaterialIcon(name: .add, size: 20)
                    } else if id == "import_existing" {
                        AndroidSettingsIcon(name: .contentCopy, size: 20)
                    } else if id == "import_jw" {
                        AndroidSettingsIcon(name: .qrCode2, size: 20)
                    } else if id == "import_text" {
                        AndroidSettingsIcon(name: .description, size: 20)
                    } else if id == "import_file" {
                        AndroidSettingsIcon(name: .fileUpload, size: 20)
                    } else {
                        Image(systemName: icon).font(.system(size: 20))
                    }
                }
                    .foregroundColor(colors.onPrimaryContainer)
                    .frame(width: 40, height: 40)
                    .background(colors.primaryContainer)
                    .cornerRadius(SleepyShapes.medium)
                Text(label)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                Spacer()
                if let trailing = trailing {
                    Group {
                        if trailing == "chevron.up" || trailing == "chevron.down" {
                            AndroidSettingsIcon(name: trailing == "chevron.up" ? .expandLess : .expandMore, size: 24)
                        } else {
                            Image(systemName: trailing).font(.system(size: 24))
                        }
                    }   // ← 原 无显式 size = 默认 24dp
                        .foregroundColor(colors.onSurfaceVariant)
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier(id)
    }
}

// ← FormatRow(每行带 ⓘ 详情入口)
private struct FormatRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let id: String
    let name: String
    let desc: String
    var onDetail: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("•")
                .font(SettingsLayout.descriptionStyle)
                .foregroundColor(colors.primary)
                .padding(.top, 2)
                .padding(.trailing, 8)
            Text(name)
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.onSurface)
                .frame(width: 110, alignment: .leading)
            Text(desc)
                .font(SettingsLayout.descriptionStyle)
                .foregroundColor(colors.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)   // ← 原 weight(1f)
            if let onDetail {
                Button(action: onDetail) {
                    AndroidSettingsIcon(name: .info, size: 20)   // ← Android 1.0.64 Info 20dp
                        .foregroundColor(colors.onSurfaceVariant)
                        .frame(width: style == .classic ? 48 : 34, height: style == .classic ? 48 : 34)
                }
                .sleepyPlatformButtonStyle(shape: .circle)
                .frame(width: 48, height: 48)
                .padding(.leading, 6)   // ← 原 icon padding(start = 6.dp)
                .accessibilityLabel(L10n.format("format_detail_content_desc"))
                .accessibilityIdentifier(id)
            }
        }
        .padding(.vertical, 3)
    }
}

// ← FormatDetailDialog(格式详情弹窗: 什么时候用 + 识别要求 + 示例; 纯文本独有 AI Prompt)
private struct FormatDetailDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let format: ImportFormatKey
    let onDismiss: () -> Void
    @State private var copiedPrompt = false

    var body: some View {
        CenteredPickerDialog(title: L10n.format("format_\(format.l10nKey)"), maxContentHeight: 440,
                             onDismiss: onDismiss, footer: AnyView(
            SleepyBlockActionButton(title: L10n.format("action_close"), action: onDismiss)
                .accessibilityIdentifier("format_help_close")
        )) {
            VStack(alignment: .leading, spacing: 16) {
                    Text(format.whenText)
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                        .accessibilityIdentifier("format_help_when")
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.format("format_help_spec")).font(SettingsLayout.cardTitleStyle)
                    ForEach(format.specItems, id: \.self) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Text("•")
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.primary)
                                .padding(.top, 2)
                            Text(item)
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.onSurface)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.format("format_help_example")).font(SettingsLayout.cardTitleStyle)
                    Text(format.exampleText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(colors.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(colors.surfaceContainer).cornerRadius(12)
                }
                if format == .plain {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.format("ai_prompt_title"))
                                .font(SettingsLayout.cardTitleStyle)
                                .foregroundColor(colors.onPrimaryContainer)
                            Text(L10n.format("ai_prompt_hint"))
                                .font(SettingsLayout.descriptionStyle)
                                .foregroundColor(colors.onPrimaryContainer)
                            Text(ImportFormatKey.aiPromptText)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(colors.onPrimaryContainer)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(colors.surfaceContainer)
                                .cornerRadius(SleepyShapes.medium)
                            Button {
                                UIPasteboard.general.string = ImportFormatKey.aiPromptText
                                copiedPrompt = true
                            } label: {
                                HStack(spacing: 6) {
                                    AndroidSettingsIcon(name: .contentCopy, size: 16)   // ← 原 ContentCopy 16dp
                                    Text(copiedPrompt ? L10n.format("copied") : L10n.format("copy_prompt"))
                                        .font(SleepyTypography.labelLarge)
                                }
                                .foregroundColor(colors.onPrimaryContainer)
                                .frame(maxWidth: .infinity)
                                .frame(height: style == .classic ? 48 : nil)
                                .sleepyControlSurface(cornerRadius: 24, tint: colors.primaryContainer)
                            }
                            .sleepyPlatformButtonStyle(prominent: true, cornerRadius: 24)
                            .tint(colors.primaryContainer)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .accessibilityIdentifier("import_copy_prompt")
                        }
                        .padding(12).background(colors.primaryContainer).cornerRadius(12)
                }
            }
            .foregroundColor(colors.onSurface)
        }
        .accessibilityIdentifier("format_help_dialog")
    }
}

// Preview details scroll independently from the import choices.
struct ImportPreviewDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let preview: ImportPreview
    var courseDecision = false
    var isApplying = false
    var diagnosticExport = JwDiagnosticExport()
    var onExportDiagnostics: (() -> Void)? = nil
    var onCourseApply: (CourseImportDecision) -> Void = { _ in }
    /// 教务导入的解析警告需要全量显示并用错误色强调。
    var prominentParserWarnings = false
    @State private var decision = CourseImportDecision()
    var showConfirm: Bool = false
    var onConfirmDismiss: () -> Void = {}
    var confirmContent: () -> AnyView = { AnyView(EmptyView()) }
    let onDismiss: () -> Void
    let onApply: (ImportApplyMode) -> Void

    /// 本次预览会让哪些星期新超过默认两层显示 —— 对齐安卓 newlyOverlappedDays。
    /// 安卓这份提示随 backupOriginal/appendConflicts/
    /// replaceCurrent 三个开关 + 同一个 Apply 按钮联动; 本端把同一张预览拆成五个各自
    /// 独立的按钮(新建/仅追加不冲突/连冲突追加/合并新建/整表覆盖), 预览阶段还没有
    /// "即将点哪个按钮"这个状态可绑定。这里取最常用的默认路径作代表:
    /// 没有可追加的目标课表(targetTableId == 0, 只有"新建"一个按钮)时按安卓
    /// comparesExisting=false 整表计算; 否则按安卓未碰开关前的默认值
    /// (appendConflicts=false)计算"仅追加不冲突"会新增哪些超层星期 —— 与
    /// import_append_only 按钮的真实写入结果一致。其余四个按钮各自的实际效果不尽相同,
    /// 但图层深度本就只是提示、从不作为写入闸门,
    /// 这里少数情形展示不完全精确不影响数据正确性。
    ///
    /// courseDecision=true(添加课程到指定课表, ← 对齐安卓 AddCourseScreen.kt 复用同一个
    /// ImportPreviewDialog, allowReplace=false, 恒有目标课表)时这里算的就是精确值 ——
    /// 该流程本身就只有 backupOriginal/appendConflicts 两个开关、没有"新建"或"整表覆盖",
    /// 与安卓 newlyOverlappedDays(preview, decision.appendConflicts, comparesExisting=true)
    /// 完全同构, 开关切换时下面这份提示跟着实时重算(decision 是 @State, SwiftUI 自动重渲染)。
    private var overlapDays: [Int] {
        let timeJson = preview.effectiveTimeJson
        guard preview.targetTableId != 0 else {
            return ConflictLayoutEngine.daysWithHiddenLayers(preview.parseResult.courses, timeJson: timeJson)
        }
        let existing = preview.existingCourses
        let added = decision.appendConflicts
            ? preview.parseResult.courses
            : ImportSheet.splitByConflict(preview.parseResult.courses, existing: existing, timeJson: timeJson).clean
        let before = Set(ConflictLayoutEngine.daysWithHiddenLayers(existing, timeJson: timeJson))
        let after = Set(ConflictLayoutEngine.daysWithHiddenLayers(existing + added, timeJson: timeJson))
        return after.subtracting(before).sorted()
    }

    var body: some View {
        ZStack {
            if showConfirm {
                confirmContent()
                    .accessibilityIdentifier("import_confirm_overlay")
            } else {
                CenteredPickerDialog(title: L10n.format("import_preview_title"), titleIdentifier: "import_preview_title", maxContentHeight: 440,
                                     onDismiss: { if !isApplying { onDismiss() } },
                                     footer: AnyView(previewActions.disabled(isApplying))) {
                VStack(alignment: .leading, spacing: 14) {
                    if prominentParserWarnings {
                        JwParserWarningCard(warnings: preview.parseResult.warnings)
                    }
                    Text(preview.targetTableId == 0
                         ? L10n.format("import_new_table_hint")
                         : L10n.format("import_target_table", preview.targetTableName))
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(preview.targetTableId == 0 ? colors.primary : colors.onSurfaceVariant)
                    HStack(spacing: 8) {
                        PreviewMetricCard(label: L10n.format("import_courses"), value: "\(preview.incomingCount)",
                                          bg: colors.primaryContainer, fg: colors.onPrimaryContainer)
                        if preview.targetTableId != 0 {
                            PreviewMetricCard(label: L10n.format("import_conflicts"), value: "\(preview.conflictCount)",
                                              bg: preview.conflictCount > 0 ? colors.errorContainer : colors.secondaryContainer,
                                              fg: preview.conflictCount > 0 ? colors.onErrorContainer : colors.onSecondaryContainer)
                            PreviewMetricCard(label: L10n.format("import_appendable"), value: "\(preview.cleanCount)",
                                              bg: colors.tertiaryContainer, fg: colors.onTertiaryContainer)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        PreviewInfoRow(label: L10n.format("import_table_name"), value: preview.parseResult.tableName)
                        PreviewInfoRow(label: L10n.format("import_start_date"), value: preview.parseResult.startDate)
                        if preview.targetTableId != 0 {
                            PreviewInfoRow(label: L10n.format("import_suggestion"),
                                           value: preview.conflictCount == 0 ? L10n.format("import_no_conflict")
                                               : L10n.format("import_conflict_count", preview.conflictCount))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(colors.surfaceContainer).cornerRadius(SleepyShapes.large)
                    if !preview.multiLocationWarnings.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.format("import_multi_location_warning")).font(SettingsLayout.cardTitleStyle)
                            ForEach(preview.multiLocationWarnings.prefix(5), id: \.self) { Text("• \($0)").font(SettingsLayout.descriptionStyle) }
                            if preview.multiLocationWarnings.count > 5 {
                                Text(L10n.format("more_unexpanded", preview.multiLocationWarnings.count - 5)).font(SleepyTypography.labelSmall)
                            }
                        }
                        .foregroundColor(colors.onSecondaryContainer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(colors.secondaryContainer).cornerRadius(SleepyShapes.large)
                    }
                    if !preview.conflicts.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.format("import_conflicts")).font(SettingsLayout.cardTitleStyle)
                            ForEach(preview.conflicts.prefix(3)) { conflict in
                                Text(L10n.format("import_conflict_line", conflict.incoming.courseName, conflict.existing.courseName,
                                                 DateUtils.localizedDay(conflict.incoming.day), conflict.incoming.nodeString(isShort: true)))
                                    .font(SettingsLayout.descriptionStyle)
                            }
                            if preview.conflicts.count > 3 {
                                Text(L10n.format("import_conflict_more", preview.conflicts.count - 3)).font(SleepyTypography.labelSmall)
                            }
                        }
                        .foregroundColor(colors.onSurfaceVariant)
                    }
                    if !preview.parseResult.droppedLines.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.format("import_dropped_title", preview.parseResult.droppedLines.count)).font(SettingsLayout.cardTitleStyle)
                            Text(L10n.format("import_dropped_hint")).font(SettingsLayout.descriptionStyle)
                            ForEach(preview.parseResult.droppedLines.prefix(3), id: \.self) {
                                Text("• \($0)").font(.system(size: 12, design: .monospaced))
                            }
                            if preview.parseResult.droppedLines.count > 3 {
                                Text(L10n.format("import_conflict_more", preview.parseResult.droppedLines.count - 3)).font(SleepyTypography.labelSmall)
                            }
                        }
                        .foregroundColor(colors.onErrorContainer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(colors.errorContainer).cornerRadius(SleepyShapes.large)
                    }
                    if !prominentParserWarnings && !preview.parseResult.warnings.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.format("import_warnings_title")).font(SettingsLayout.cardTitleStyle)
                            ForEach(preview.parseResult.warnings.prefix(4), id: \.self) { Text("• \($0)").font(SettingsLayout.descriptionStyle) }
                            if preview.parseResult.warnings.count > 4 {
                                Text(L10n.format("import_conflict_more", preview.parseResult.warnings.count - 4)).font(SleepyTypography.labelSmall)
                            }
                        }
                        .foregroundColor(colors.onSecondaryContainer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(colors.secondaryContainer).cornerRadius(SleepyShapes.large)
                    }
                    // 课程重叠超过两层的预告 —— 对齐安卓 ImportSheet.kt OverlapNoticeCard:
                    // 写入之前就在预览里列出会超过默认两层显示的星期,
                    // 课程都会保留, 课表上仍只直接显示两层, 其余的点「+N」查看。
                    if !overlapDays.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.format("import_overlap_title")).font(SettingsLayout.cardTitleStyle)
                            Text(L10n.format("import_overlap_body", ImportSheet.dayNames(overlapDays)))
                                .font(SettingsLayout.descriptionStyle)
                        }
                        .foregroundColor(colors.onSecondaryContainer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(colors.secondaryContainer).cornerRadius(SleepyShapes.large)
                    }
                    if let exportDiagnostics = onExportDiagnostics {
                        JwConfirmDiagnostics(idPrefix: "import_preview_diagnostics",
                                             exporting: diagnosticExport.isExporting,
                                             enabled: !isApplying,
                                             status: diagnosticExport.status,
                                             onExport: exportDiagnostics)
                    }
                }
                }
            }
        }
    }

    private var previewActions: some View {
        SleepyNativeGlassGroup(spacing: 8) {
            VStack(spacing: 12) {
            if courseDecision {
                Toggle(isOn: $decision.backupOriginal) {
                    VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                        Text(L10n.format("import_backup_original")).font(SettingsLayout.itemStyle)
                        Text(L10n.format("import_backup_original_sub")).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                    }
                }
                .toggleStyle(SleepyToggleStyle(showsLabel: true)).tint(colors.primary)
                .accessibilityIdentifier("import_preview_backup")
                Toggle(isOn: $decision.appendConflicts) {
                    VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                        Text(L10n.format("import_append_conflicts_option")).font(SettingsLayout.itemStyle)
                        Text(L10n.format("import_append_conflicts_option_sub")).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                    }
                }
                .toggleStyle(SleepyToggleStyle(showsLabel: true)).tint(colors.primary)
                .accessibilityIdentifier("import_preview_append")
                HStack(spacing: 8) {
                    cancelButton
                    PrimaryDialogButton(L10n.format("import_confirm"), identifier: "import_preview_apply") {
                        onCourseApply(decision)
                    }
                    .disabled(diagnosticExport.isExporting)
                }
            } else {
                VStack(spacing: 12) {
        HStack(spacing: 8) {
            if preview.targetTableId == 0 {
                PrimaryDialogButton(L10n.format("import_as_new"), identifier: "import_mode_as_new") {
                    onApply(.importAsNew)
                }
            } else {
                PrimaryDialogButton(L10n.format("import_append_only"), identifier: "import_mode_append_only") {
                    onApply(.appendNonConflict)
                }
                PrimaryDialogButton(L10n.format("import_as_new"), identifier: "import_mode_as_new") {
                    onApply(.importAsNew)
                }
            }
        }
        if preview.targetTableId != 0 {
            HStack(spacing: 8) {
                Button {
                    onApply(.appendAll)
                } label: {
                    Text(L10n.format("import_append_conflict"))
                        .font(SleepyTypography.labelLarge)
                        .lineLimit(1)   // ← 原 maxLines = 1
                        .foregroundColor(colors.onErrorContainer)
                        .frame(maxWidth: .infinity)
                        .frame(height: style == .liquidGlass ? nil : 48)
                        .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.errorContainer, prominent: true)
                }
                .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
                .tint(colors.errorContainer)
                .accessibilityIdentifier("import_mode_append_conflict")
                PrimaryDialogButton(L10n.format("import_append_as_new"), identifier: "import_mode_append_as_new") {
                    onApply(.appendAsNew)
                }
            }
            Button {
                onApply(.replaceCurrent)
            } label: {
                Text(L10n.format("import_overwrite"))
                    .font(SleepyTypography.labelLarge)
                    .foregroundColor(colors.onErrorContainer)
                    .frame(maxWidth: .infinity)
                    .frame(height: style == .liquidGlass ? nil : 48)
                    .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.errorContainer, prominent: true)
            }
            .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
            .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
            .tint(colors.errorContainer)
            .accessibilityIdentifier("import_mode_overwrite")
        }
                }
                .disabled(diagnosticExport.isExporting)
                cancelButton
            }
            }
        }
        .foregroundColor(colors.onSurface)
    }

    private var cancelButton: some View {
        SleepyBlockActionButton(title: L10n.format("cancel"), secondary: true, action: onDismiss)
            .accessibilityIdentifier("import_preview_cancel")
    }
}

extension CourseConflict: Identifiable {
    /// 预览阶段 incoming 课程还没有入库, CourseEntity.id 恒为 0, 只能靠内容摘要区分;
    /// 两行导入内容完全相同又撞上同一门已有课程时摘要也会相同, 所以再拼上 incomingIndex
    /// (该 incoming 在本次导入列表里的序号)兜底唯一。同一份预览重算时课程列表顺序不变,
    /// 序号和内容摘要都不变, id 因此保持稳定。
    var id: String {
        var hasher = Hasher()
        hasher.combine(incoming)
        return "\(existing.id)-\(incomingIndex)-\(hasher.finalize())"
    }
}

private struct PrimaryDialogButton: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var identifier: String? = nil
    let action: () -> Void

    init(_ title: String, identifier: String? = nil, _ action: @escaping () -> Void) {
        self.title = title
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(SleepyTypography.labelLarge)
                .foregroundColor(colors.onPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: style == .liquidGlass ? nil : 48)
                .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.primary, prominent: true)
        }
        .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
        .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
        .tint(colors.primary)
        .opacity(isEnabled ? 1 : SleepyTheme.Alpha.inactive)
        // 稳定标识: 预览底部按钮浮在 List 之上, XCUITest 按 label 找元素时偶发拿到
        // 无效 frame({inf, inf}/{0.0,0.0}) → "Failed to compute hit point"。给显式
        // identifier 后 UI 测试可按 id 精确定位, 不依赖本地化文案。
        .modifier(PrimaryDialogButtonIdentifier(identifier: identifier))
    }
}

/// 仅在 identifier 非空时挂 accessibilityIdentifier(空串会被 UIKit 当成有效 id, 反而误命中)
private struct PrimaryDialogButtonIdentifier: ViewModifier {
    let identifier: String?
    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

// ← PreviewMetricCard
private struct PreviewMetricCard: View {
    let label: String
    let value: String
    let bg: Color
    let fg: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(SleepyTypography.labelSmall)
                .foregroundColor(fg.opacity(SleepyTheme.Alpha.highContent))
            Text(value)
                .font(.system(size: 22, weight: .bold))   // ← titleLarge 22sp Bold
                .foregroundColor(fg)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
        .cornerRadius(SleepyShapes.large)
    }
}

// ← PreviewInfoRow
private struct PreviewInfoRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
            Text(label)
                .font(SleepyTypography.labelSmall)
                .foregroundColor(colors.onSurfaceVariant)
            Text(value)
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.onSurface)
                .accessibilityIdentifier("import_info_\(label)")
        }
    }
}

// ← ImportConfirmDialog
private struct ImportConfirmDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    @State var startDate: String
    @State var tableName: String
    @State var timeJson: String
    var courses: [CourseEntity] = []
    var droppedLines: [String] = []
    var warnings: [String] = []
    var isApplying = false
    let dismissTitle: String
    var showTableName: Bool = true
    let onTableNameChange: (String) -> Void
    let onStartDateChange: (String) -> Void
    let onTimeJsonChange: (String) -> Void
    let onDismiss: () -> Void
    // v1.0.56 T6: 第三 Tab「作息表」— 绑定现有作息表直接用; nil=未绑定(用解析出的节次)
    // (声明顺序 = 调用点实参顺序: Swift 成员初始化器强制按声明序传参, onConfirm 必须最后)
    var periodTableOptions: [PeriodTableOption] = []
    var selectedPeriodTableId: Int64? = nil
    var onSelectPeriodTable: (Int64?) -> Void = { _ in }
    // id -> timeJson, 绑表时确认校验/落库以表 timeJson 为真源 (用户反馈 2026-09-20 误报修复)
    var periodTableTimeJsonById: [Int64: String] = [:]
    // #571 补充: 「覆盖当前课表」是否先备份原课表, 只在该模式显示; 默认开(对齐安卓默认值)。
    var showBackupToggle: Bool = false
    @State var backupOriginal: Bool = true
    var onBackupOriginalChange: (Bool) -> Void = { _ in }
    let onConfirm: () -> Void

    @State private var rows: [TimeTableUtils.TimeSlotRow] = []
    @State private var rowsLoaded = false
    @State private var usedDefaultTimes = false
    @State private var localError: String? = nil
    // issue#28 P2: 自动模式状态必须真实持有并回传 — 旧代码没传 smartConfig/
    // onSmartConfigChange, 落到默认 no-op, "添加课间"点了没有任何反应。
    // issue#23 T5: 初值 = 共享推断从导入解析出的行播种(45 分钟主时长 + 混合时长组
    // 一并识别, 与 EditTableScreen/PeriodTableEditScreen 同规); 行不可推断
    // (缺时间/畸形/断号) → 最简默认兜底, TimeSlotEditor 保持手动模式 + 既有校验。
    @State private var smartConfig = SmartPeriodConfig()

    /// 绑了既有作息表时以表的 timeJson 为真源, 否则用本框正在编辑的 timeJson
    /// (← 对齐安卓 overlapTimeJson = selectedPeriodTableId?.let { periodTableTimeJsonById[it] } ?: timeJson)。
    private var overlapTimeJson: String {
        if let id = selectedPeriodTableId, let bound = periodTableTimeJsonById[id] { return bound }
        return timeJson
    }

    /// 课程重叠超过两层的预告 —— 对齐安卓 ImportConfirmDialog。
    private var overlapDays: [Int] {
        ConflictLayoutEngine.daysWithHiddenLayers(courses, timeJson: overlapTimeJson)
    }

    var body: some View {
        CenteredPickerDialog(title: L10n.format("import_confirm_title"), titleIdentifier: "import_confirm_title", maxContentHeight: 560,
                             onDismiss: { if !isApplying { onDismiss() } },
                             footer: AnyView(DialogActionButtons(
                                // ← 对齐安卓 #566: 弹窗标题已是"导入确认", 按钮文案改回通用确定, 不再重复说"导入"。
                                confirmText: L10n.format("ok"),
                                onConfirm: validateAndConfirm,
                                dismissText: dismissTitle,
                                onDismiss: { if !isApplying { onDismiss() } },
                                confirmEnabled: !isApplying,
                                confirmIdentifier: "import_dialog_confirm",
                                dismissIdentifier: "import_dialog_back"))) {
            VStack(alignment: .leading, spacing: 12) {
                // ← 对齐安卓 #566: 按课程名合并计数, 不是安排行数, 与我的页/导出页口径一致。
                Text(L10n.format("export_course_count", groupCoursesForList(courses).count))
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                    .accessibilityIdentifier("import_confirm_course_count")
                // ← 对齐安卓 #566 ImportNoticeCard: 丢弃行改走提示卡片, 超过上限额外报条数。
                if !droppedLines.isEmpty {
                    ImportNoticeCard(title: L10n.format("import_dropped_title", droppedLines.count),
                                      lines: droppedLines, limit: 3,
                                      container: colors.errorContainer, content: colors.onErrorContainer)
                        .accessibilityIdentifier("import_confirm_dropped")
                }
                if !overlapDays.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.format("import_overlap_title")).font(SettingsLayout.cardTitleStyle)
                        Text(L10n.format("import_overlap_body", ImportSheet.dayNames(overlapDays)))
                            .font(SettingsLayout.descriptionStyle)
                    }
                    .foregroundColor(colors.onSecondaryContainer)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(colors.secondaryContainer).cornerRadius(SleepyShapes.large)
                    .accessibilityIdentifier("import_confirm_overlap")
                }
                // ← 对齐安卓 #566 ImportNoticeCard: 提示信息同样改走标题+卡片, 上限 4 条。
                if !warnings.isEmpty {
                    ImportNoticeCard(title: L10n.format("import_warnings_title"),
                                      lines: warnings, limit: 4,
                                      container: colors.secondaryContainer, content: colors.onSecondaryContainer)
                        .accessibilityIdentifier("import_confirm_warnings")
                }
                Text(L10n.format("import_confirm_body"))
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurfaceVariant)

                if showBackupToggle {
                    Toggle(isOn: $backupOriginal) {
                        VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                            Text(L10n.format("import_backup_original")).font(SettingsLayout.itemStyle)
                            Text(L10n.format("import_backup_original_sub")).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                        }
                    }
                    .toggleStyle(SleepyToggleStyle(showsLabel: true)).tint(colors.primary)
                    .onChange(of: backupOriginal) { onBackupOriginalChange($0) }
                    .accessibilityIdentifier("import_confirm_backup")
                }

                if showTableName {
                    FieldTextField(text: $tableName, label: L10n.format("import_table_name"))
                        .onChange(of: tableName) { onTableNameChange($0) }
                }

                DatePickerField(value: startDate, onValueChange: { newValue in
                    startDate = newValue
                    onStartDateChange(newValue)
                }, label: L10n.format("import_week_start"),
                   // 只在日期错误时标红; 节次错误标到节次区(2026-09-20 反馈: 节次错也标日期框误导)
                   isError: localError != nil && (startDate.trimmingCharacters(in: .whitespaces).isEmpty ||
                       startDate.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) == nil),
                   fillsWidth: true)

                if let localError = localError {
                    Text(localError)
                        .font(SettingsLayout.descriptionStyle)
                        .foregroundColor(colors.error)
                }

                if rowsLoaded {
                    VStack(spacing: 0) {
                    TimeSlotEditor(rows: $rows, onRowsChange: { newRows in
                        rows = newRows
                        onTimeJsonChange(TimeTableUtils.buildTimeJsonFromRows(newRows))
                    }, usedDefaultTimes: usedDefaultTimes, smartConfig: smartConfig, onSmartConfigChange: { smartConfig = $0 },
                       // v1.0.56 T6: 第三 Tab「作息表」
                       periodTableOptions: periodTableOptions,
                       selectedPeriodTableId: selectedPeriodTableId,
                       onSelectPeriodTable: onSelectPeriodTable,
                       nestedInFixedScroll: true)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("import_confirm_periods_scroll")
                } else {
                    ProgressView()
                }
            }
            .disabled(isApplying)
        }
        .onAppear {
            guard !rowsLoaded else { return }
            let initialized = TimeTableUtils.initialManualRows(timeJson: timeJson)
            rows = initialized.rows
            usedDefaultTimes = initialized.usedDefaults || timeJson.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            timeJson = TimeTableUtils.buildTimeJsonFromRows(rows)
            onTimeJsonChange(timeJson)
            // issue#28 P2 + issue#23 T5 播种: 与 原 remember { resolveAutoPeriodConfig
            // (rows, null) ?: SmartPeriodConfig(totalPeriods=max(1,rows), startTime=首行或"08:00") } 同规
            smartConfig = resolveAutoPeriodConfig(rows: rows, stored: nil)
                ?? SmartPeriodConfig(
                    startTime: {
                        let s = rows.first?.start ?? ""
                        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "08:00" : s
                    }(),
                    totalPeriods: max(rows.count, 1))
            rowsLoaded = true
        }
    }

    // ← confirmButton 内校验链: 空日期/格式/空时间/非法时间
    private func validateAndConfirm() {
        guard !isApplying else { return }
        if startDate.trimmingCharacters(in: .whitespaces).isEmpty {
            localError = L10n.format("import_start_date_required")
            return
        }
        let dateRegex = "^\\d{4}-\\d{2}-\\d{2}$"
        if startDate.range(of: dateRegex, options: .regularExpression) == nil ||
            DateUtils.parseDate(startDate).map({ DateUtils.fullDate($0) != startDate }) != false {
            localError = L10n.format("start_date_format")
            return
        }
        // v1.0.56 T6 修正: 绑了作息表(id>0)时以表的 timeJson 为真源;
        // 旧代码无条件校验手动 rows, 解析源没回节次时间 → 误报「第 X 节时间不能为空」(用户反馈 2026-09-20)
        if let id = selectedPeriodTableId, id > 0,
           let boundJson = periodTableTimeJsonById[id] {
            if TimeTableUtils.strictPeriodRows(boundJson) == nil {
                localError = TimeTableUtils.PeriodValidationResult.invalidData.errorMessage
                return
            }
        }
        let effectiveRows = Self.effectiveRowsForConfirm(
            manualRows: rows, bindId: selectedPeriodTableId, tables: periodTableTimeJsonById)
        if let missing = TimeTableUtils.firstMissingCourseNode(courses: courses, rows: effectiveRows) {
            localError = L10n.format("slot_time_required", missing)
            return
        }
        let emptyRows = effectiveRows.filter { $0.start.isBlank || $0.end.isBlank }
        if let first = emptyRows.first {
            localError = L10n.format("slot_time_required", first.node)
            return
        }
        let validation = CourseImportPolicy.validateConfirmationRows(effectiveRows)
        if validation != .valid {
            localError = validation.errorMessage
            return
        }
        localError = nil
        onTimeJsonChange(TimeTableUtils.buildTimeJsonFromRows(effectiveRows))
        onConfirm()
    }

    /// ← TimeTableUtils.effectiveRowsForConfirm: 绑定作息表时校验/落库以表 timeJson 为真源
    static func effectiveRowsForConfirm(
        manualRows: [TimeTableUtils.TimeSlotRow],
        bindId: Int64?,
        tables: [Int64: String]
    ) -> [TimeTableUtils.TimeSlotRow] {
        guard let id = bindId, id > 0, let json = tables[id] else { return manualRows }
        return TimeTableUtils.parseTimeSlotRows(json)
    }
}

/// 弹窗提示列表的可见行与折叠条数 — 对齐安卓 ImportNoticeCard(lines.take(limit) / lines.size - limit)。
/// 抽成纯函数以便单测, 不依赖 SwiftUI 渲染。
struct ImportNoticeDisplay: Equatable {
    let visibleLines: [String]
    let overflowCount: Int

    init(lines: [String], limit: Int) {
        visibleLines = Array(lines.prefix(limit))
        overflowCount = max(0, lines.count - limit)
    }
}

/// 导入确认弹窗的提示卡片 — 对齐安卓 #566 ImportNoticeCard(title/lines/limit/container/content):
/// 丢弃行与提示信息共用同一块样式, 超过上限时额外报剩余条数(more_unexpanded)。
private struct ImportNoticeCard: View {
    let title: String
    let lines: [String]
    let limit: Int
    let container: Color
    let content: Color

    var body: some View {
        let display = ImportNoticeDisplay(lines: lines, limit: limit)
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(SettingsLayout.cardTitleStyle).foregroundColor(content)
            ForEach(display.visibleLines, id: \.self) {
                Text("• \($0)").font(SettingsLayout.descriptionStyle).foregroundColor(content)
            }
            if display.overflowCount > 0 {
                Text(L10n.format("more_unexpanded", display.overflowCount))
                    .font(SleepyTypography.labelSmall).foregroundColor(content)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(container)
        .cornerRadius(SleepyShapes.large)
    }
}

// ← v1.0.56 T9 纯作息导入命名确认框(行436-508)
// courses.isEmpty && periodTable != nil 时替代 ImportPreviewDialog: 预填全局唯一名
// (课程表∪作息表, 后缀 2/3 预览即可见), 查重红标, 确认只建作息表不建空课表。
private struct PurePeriodImportDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    let parsed: ScheduleParser.ParsedPeriodTable
    /// 预填唯一名 = 源名参与全局唯一名顺延; ← 原版本 LaunchedEffect(currentPreview) 一次性播种
    let suggestUniqueName: () -> String
    let courseTableNames: [String]
    let periodTableNames: [String]
    var isApplying = false
    let onDismiss: () -> Void
    /// 回调入参 = 已 trim 的候选名(非空且未撞名)
    let onConfirm: (String) -> Void

    @State private var name = ""
    @State private var seeded = false

    private var candidate: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameTaken: Bool {
        !candidate.isEmpty && TimeTableUtils.isTableNameTaken(
            candidate, courseTableNames: courseTableNames, periodTableNames: periodTableNames)
    }

    var body: some View {
        CenteredPickerDialog(title: L10n.format("period_table_import_title"),
                             titleIdentifier: "import_pure_period_title",
                             onDismiss: { if !isApplying { onDismiss() } },
                             footer: AnyView(DialogActionButtons(
                                confirmText: L10n.format("period_table_import_confirm"),
                                onConfirm: { if !isApplying { onConfirm(candidate) } },
                                dismissText: L10n.format("cancel"),
                                onDismiss: { if !isApplying { onDismiss() } },
                                confirmEnabled: !isApplying && !candidate.isEmpty && !nameTaken,
                                confirmIdentifier: "import_pure_period_confirm",
                                dismissIdentifier: "import_pure_period_dismiss"))) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.format("period_table_import_body"))
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurfaceVariant)
                VStack(alignment: .leading, spacing: 4) {
                    FieldTextField(text: $name, label: L10n.format("period_table_name_label"),
                                   identifier: "import_pure_period_field")
                        .overlay(RoundedRectangle(cornerRadius: SleepyTheme.fieldShape)
                            .strokeBorder(nameTaken ? colors.error : Color.clear, lineWidth: 1))
                    if nameTaken {
                        Text(L10n.format("period_table_name_taken"))
                            .font(SettingsLayout.descriptionStyle)
                            .foregroundColor(colors.error)
                    }
                }
            }
            .disabled(isApplying)
        }
        .onAppear {
            // ← 原版本 LaunchedEffect(currentPreview): 每个预览对象播一次预填名
            guard !seeded else { return }
            seeded = true
            name = suggestUniqueName()
        }
    }
}

// ==================== 业务逻辑(buildImportPreview / applyImportPreview / conflict) ====================

extension ImportSheet {

    /// 强制收走系统键盘(与 DateTimePickers 的做法同款)。
    /// 弹预览 sheet 前必须调用:粘贴框仍是 first responder 时键盘不收,
    /// UIKit 会把预览 sheet 的内容容器整体下移到屏幕之外。
    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                        to: nil, from: nil, for: nil)
    }

    static func effectiveTargetTable(_ tableId: Int64, repository: ScheduleRepository? = nil) -> TimeTableEntity? {
        let repo = repository ?? ScheduleRepository(AppDatabase.getShared())
        return try? AddCoursesImport.target(repository: repo, tableId: tableId)
    }

    static func buildImportPreview(
        _ text: String,
        _ state: ScheduleState,
        targetTableId: Int64? = nil,
        repository: ScheduleRepository? = nil,
        onError: (String) -> Void
    ) -> ImportPreview? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            onError(L10n.format("import_content_empty")); return nil
        }
        let tableId = targetTableId ?? state.selectedTableId ?? 0
        switch ScheduleParser.parse(text, defaultTableId: tableId) {
        case .success(let result):
            return buildImportPreview(result, targetTableId: tableId, repository: repository)
        case .failure(let error):
            onError(L10n.format("import_failed", error.localizedDescription)); return nil
        }
    }

    static func buildImportPreview(
        _ parseResult: ScheduleParser.ParseResult,
        targetTableId: Int64,
        repository: ScheduleRepository? = nil,
        sourceDraftId: String? = nil
    ) -> ImportPreview? {
        let repo = repository ?? ScheduleRepository(AppDatabase.getShared())
        let existingTable = effectiveTargetTable(targetTableId, repository: repo)
        let existingCourses = targetTableId == 0 ? [] : ((try? repo.getCourses(targetTableId)) ?? [])
        let effectiveTimeJson = CourseImportPolicy.timeJsonForAppend(current: existingTable?.timeJson ?? "",
            incoming: parseResult.timeJson, requiredNodes: max(parseResult.nodesPerDay,
                parseResult.courses.map { $0.startNode + $0.step - 1 }.max() ?? 0),
            bound: existingTable?.periodTableId != nil)
        let conflicts = parseResult.courses.enumerated().compactMap { index, incoming in
            existingCourses.first { CourseImportPolicy.conflicts(incoming, $0, timeJson: effectiveTimeJson) }
                .map { CourseConflict(incoming: incoming, incomingIndex: index, existing: $0) }
        }
        let warnings = Dictionary(grouping: parseResult.courses, by: \.groupId).compactMap { group, rows -> String? in
            guard !group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let rooms = Set(rows.map { $0.room.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            return rooms.count >= 2 ? L10n.format("import_multi_location_warning_detail", rows[0].courseName, rooms.count) : nil
        }
        return ImportPreview(targetTableId: targetTableId,
            targetTableName: existingTable?.name ?? L10n.format("manage_current_table"), parseResult: parseResult,
            existingCourses: existingCourses, conflicts: conflicts, multiLocationWarnings: warnings,
            effectiveTimeJson: effectiveTimeJson, sourceDraftId: sourceDraftId)
    }

    @discardableResult
    static func applyCourseImport(preview: ImportPreview, decision: CourseImportDecision,
                                  onImported: () -> Void, onError: (String) -> Void,
                                  repository: ScheduleRepository? = nil) -> Int64? {
        let repo = repository ?? ScheduleRepository(AppDatabase.getShared())
        do {
            try AddCoursesImport.validate(preview.parseResult)
            let count = try repo.appendImportedCoursesWithBackup(preview.targetTableId, courses: preview.parseResult.courses,
                incomingTimeJson: preview.parseResult.timeJson, requiredNodeCount: preview.parseResult.nodesPerDay,
                keepGroups: preview.parseResult.groupIdsAuthoritative, backupOriginal: decision.backupOriginal,
                appendConflicts: decision.appendConflicts)
            guard count > 0 else { onError(L10n.format("import_all_conflict")); return nil }
            onImported()
            return preview.targetTableId
        } catch { onError(L10n.format("read_failed", error.localizedDescription)); return nil }
    }

    // ← applyImportPreview: 五模式落地 (v1.0.61 全对齐)
    @discardableResult
    static func applyImportPreview(
        preview: ImportPreview,
        mode: ImportApplyMode,
        confirmedStartDateRaw: String,
        confirmedTableName: String,
        confirmedTimeJson: String,
        // #571 补充: 「覆盖当前课表」先备份原课表是可选开关, 默认开(← 对齐安卓默认值)。
        // 只在 .replaceCurrent 分支生效; 其余模式忽略此参数。
        backupOriginal: Bool = true,
        onImported: () -> Void,
        onError: (String) -> Void,
        // v1.0.56 T6: 第三 Tab「作息表」绑定 — 非 nil 且 ImportAsNew 时, 新建课表直接绑该表
        bindPeriodTableId: Int64? = nil,
        repository: ScheduleRepository? = nil
    ) -> Int64? {
        let repo = repository ?? ScheduleRepository(AppDatabase.getShared())
        // v7.10.16 撤回: 整个导入是一个动作 — 批内只保首快照, 撤回一次回退到导入前。
        // defer 收口(↔ 原版本 try/finally): 分支里的 early return 也要退出批边界。
        UndoManager.shared.beginBatch()
        defer { UndoManager.shared.endBatch() }
        // 应用约定 startDate=周一；用户在确认框可能手填非周一日期，落库前归一（issue #5）
        let confirmedStartDate = normalizeStartDate(confirmedStartDateRaw)
        do {
        switch mode {
        case .replaceCurrent:
            // 确认框打开期间目标课表可能已在别处被删除(多窗口/撤回等) —— 不写入, 提示用户,
            // 复用既有的"课表数据未找到"文案(5 语言已齐全, 行为同 EditTableScreen 空态)。
            guard let target = try repo.getTable(preview.targetTableId) else {
                onError(L10n.format("edit_table_not_found"))
                return nil
            }
            // repo.replaceTableWithImport 内部对空课程只抛 TableEditSaveError.invalidCourseDraft
            // (没有 LocalizedError 文案), 真走到那里会被最外层 catch 吐出一句本地化不到的系统
            // 错误; 这里提前给出和 acceptPreview 一致的提示(← 对齐安卓 acceptPreview 的
            // courses.isEmpty 分支), 同时防住任何绕过预览弹窗直接调用本函数的场景。
            guard !preview.parseResult.courses.isEmpty else {
                onError(L10n.format("import_content_empty"))
                return nil
            }
            let name = confirmedTableName.trimmingCharacters(in: .whitespacesAndNewlines)
            // #571: 覆盖当前课表改走 replaceTableWithImport —— 同一事务内先备份原表、
            // 失败整体回滚(对齐安卓); 旧的 replaceImportedTable 两者都不做, 且
            // 周数直接信了解析结果, 没有 replacedMaxWeek 的"只能变长不能变短"兜底。
            let nodesPerDay = max(TimeTableUtils.parseTimeSlotRows(confirmedTimeJson).count,
                                   preview.parseResult.nodesPerDay)
            var imported = target
            imported.name = name.isEmpty ? preview.parseResult.tableName : name
            imported.startDate = confirmedStartDate
            imported.maxWeek = replacedMaxWeek(preview.parseResult, currentMaxWeek: target.maxWeek)
            imported.nodesPerDay = nodesPerDay
            imported.timeJson = confirmedTimeJson
            imported.importSourceJson = preview.parseResult.importSourceJson
            imported.jwSchoolSourceJson = preview.parseResult.jwSchoolSourceJson
            imported.jwSchoolSourceVerified = false
            try repo.replaceTableWithImport(preview.targetTableId, imported: imported,
                courses: preview.parseResult.courses,
                bindPeriodTableId: bindPeriodTableId,
                keepGroups: preview.parseResult.groupIdsAuthoritative,
                // #571 补充: 备份开关关闭时传 nil —— replaceTableWithImport 的 backupName
                // 本就是 String? = nil 表示不备份, 仓库层无需改动。
                backupName: backupOriginal ? L10n.format("import_backup_name", target.name) : nil)
            onImported()
            return preview.targetTableId
        case .importAsNew:
            let base = try repo.getTable(preview.targetTableId)
            // issue#40 §6: 新格式带 P 区块 → 建 period_tables 并绑定(恢复共享关系);
            // v1.0.62 B7b 用户 2026-10-05(2a): 无 P 区块(旧格式/粘贴文本)不再"不建" — 恒以确认页
            // 最终 confirmedTimeJson 兜底建表并绑定, 三个入口作息表行为统一。
            // v1.0.56 T6: 用户在第三 Tab 显式选了作息表 → 绑定用户所选(优先于自动建表绑定);
            // v1.0.56 T10: 自动建表走全局唯一名顺延(撞名加后缀, 禁与既有课表/作息表同名)
            let courseNames = try repo.getAllTables().map { $0.name }
            let periodNames = try repo.getAllPeriodTables().map { $0.name }
            // ← 原版本 importedPeriodTableDraft: 选中既有作息表则共享, 否则确认行 owns 新表
            let importedPeriod = importedPeriodTableDraft(
                bindingId: bindPeriodTableId,
                name: TimeTableUtils.suggestUniqueName(
                    preview.parseResult.periodTable?.name ?? confirmedTableName.trimmingCharacters(in: .whitespacesAndNewlines),
                    courseTableNames: courseNames,
                    periodTableNames: periodNames,
                    defaultName: preview.parseResult.tableName),
                confirmedTimeJson: confirmedTimeJson)
            // v1.0.62 B7b ← repo.importNewTable: 表+作息表+课程+默认切换单事务原子提交
            let newTableId = try repo.importNewTable(
                table: TimeTableEntity(
                    name: uniqueImportedTableName(confirmedTableName, courseNames),
                    startDate: confirmedStartDate,
                    maxWeek: preview.parseResult.maxWeek > 0 ? preview.parseResult.maxWeek : (base?.maxWeek ?? 20),
                    nodesPerDay: max(TimeTableUtils.parseTimeSlotRows(confirmedTimeJson).count, 1),
                    timeJson: confirmedTimeJson,
                    color: base?.color ?? "#FF6750A4",
                    isDefault: false, importSourceJson: preview.parseResult.importSourceJson,
                    jwSchoolSourceJson: preview.parseResult.jwSchoolSourceJson),
                courses: preview.parseResult.courses,
                periodTable: importedPeriod,
                bindPeriodTableId: bindPeriodTableId,
                keepGroups: preview.parseResult.groupIdsAuthoritative)
            onImported()
            return newTableId
        case .appendNonConflict:
            let split = splitByConflict(preview.parseResult.courses, existing: preview.existingCourses,
                                        timeJson: preview.effectiveTimeJson)
            let cleanCourses = split.clean
            var notes = [conflictSkippedNote(split.conflicted)].compactMap { $0 }
            if cleanCourses.isEmpty {
                onError(L10n.format("import_all_conflict"))
                return nil
            }
            // 对齐安卓 v1.1.3: 冲突层数(同格超过两层)只在预览里提示, 从不作为写入闸门 ——
            // CourseImportPolicy.selectIncoming 只按"是否与现有课程时间冲突"过滤, 和图层
            // 深度无关, 不冲突的候选课一律全部写入, 超两层只提示不剔除。
            var courses = cleanCourses
            for i in courses.indices {
                courses[i].id = 0
                courses[i].tableId = preview.targetTableId
            }
            try repo.appendImportedCourses(preview.targetTableId, courses: courses,
                incomingTimeJson: preview.parseResult.timeJson,
                requiredNodeCount: preview.parseResult.nodesPerDay,
                keepGroups: preview.parseResult.groupIdsAuthoritative)
            if !notes.isEmpty { onError(notes.joined(separator: "\n")) }
            onImported()
            return preview.targetTableId
        case .appendAsNew:
            // 当前课表 + 导入数据合并 → 新课表(用户命名)
            let base = try repo.getTable(preview.targetTableId)
            let incoming = preview.parseResult
            // v7.10.16k: 时间表 = 用户确认框里的 confirmedTimeJson 优先(它本身就是
            // mergeMostComplete 的无损合并初值, 用户又可手拓); 万一为空白再兜底无损合并。
            // mergedRows 恒非空(mergeMostComplete 至少 1 行), nodesPerDay 恒取行数。
            let mergedTimeJson = confirmedTimeJson.isEmpty
                ? TimeTableUtils.mergeMostComplete(
                    currentJson: base?.timeJson ?? "",
                    incomingJson: incoming.timeJson,
                    requiredNodeCount: incoming.nodesPerDay)
                : confirmedTimeJson
            let mergedRows = TimeTableUtils.parseTimeSlotRows(mergedTimeJson)
            // v1.0.62 B7b 用户 2026-10-05(2a): 合并新建课表同样恒建+绑作息表(以 mergedTimeJson 为源)。
            let courseNames = try repo.getAllTables().map { $0.name }
            let periodNames = try repo.getAllPeriodTables().map { $0.name }
            let mergedName = uniqueImportedTableName(confirmedTableName, courseNames)
            let mergedPeriod = PeriodTableEntity(
                name: TimeTableUtils.suggestUniqueName(
                    mergedName, courseTableNames: courseNames, periodTableNames: periodNames),
                nodesPerDay: max(mergedRows.count, 1),
                timeJson: mergedTimeJson)
            // 当前课表原课 + 导入课程合并导入新课表
            // v7.10.16i: 老课全量保留。v7.10.16j(用户 2026-09-03「新课表=纯老表复制」):
            // 三层闸门改为**只拦新增冲突** — 候选违规判定只看新增候选本身是否比原表
            // 多出新层(before/after 对比); 原表已有超层不再连坐, 冲突课不进新课表(防重复入库)。
            let split = splitByConflict(incoming.courses, existing: preview.existingCourses,
                                        timeJson: preview.effectiveTimeJson)
            let cleanIncoming = split.clean
            var notes = [conflictSkippedNote(split.conflicted)].compactMap { $0 }
            let oldCourses: [CourseEntity]
            if let b = base {
                oldCourses = try repo.getCourses(b.id)
            } else {
                oldCourses = []
            }
            // 全量合并入库: 老课 + 全部非重复导入课(仅提示, 不再剔除 — 闸门只拦编辑恶化,
            // 合并是新建课表, 用户明确要的就是并集)
            // AppendAsNew 合并新老课: 导入侧 groupId 权威时仅对导入课保组, 老课照原样保组
            // v1.0.62 B7b ← repo.importNewTable: 表+作息表+课程+默认切换单事务原子提交
            // (id/tableId 重置在 importNewTable 内统一做, 调用方不再自行拷贝)
            let newTableId = try repo.importNewTable(
                table: TimeTableEntity(
                    name: mergedName,
                    startDate: confirmedStartDate,
                    maxWeek: incoming.maxWeek > 0 ? incoming.maxWeek : (base?.maxWeek ?? 20),
                    nodesPerDay: max(mergedRows.count, 1),
                    timeJson: mergedTimeJson,
                    color: base?.color ?? "#FF6750A4",
                    isDefault: false, importSourceJson: incoming.importSourceJson,
                    jwSchoolSourceJson: incoming.jwSchoolSourceJson),
                courses: oldCourses + cleanIncoming,
                periodTable: mergedPeriod,
                keepGroups: preview.parseResult.groupIdsAuthoritative)
            if !notes.isEmpty { onError(notes.joined(separator: "\n")) }
            onImported()
            return newTableId
        case .appendAll:
            // 连冲突课一起追加进当前课表 — 冲突/闸门全部放行, 仅提示(与整表新建同策略)。
            // 用户 2026-09-03: 该按钮的存在意义就是"冲突也要进来", 剔除即违背语义。
            let allCourses = preview.parseResult.courses
            if allCourses.isEmpty {
                onError(L10n.format("import_content_empty"))
                return nil
            }
            var courses = allCourses
            for i in courses.indices {
                courses[i].id = 0
                courses[i].tableId = preview.targetTableId
            }
            try repo.appendImportedCourses(preview.targetTableId, courses: courses,
                incomingTimeJson: preview.parseResult.timeJson,
                requiredNodeCount: preview.parseResult.nodesPerDay,
                keepGroups: preview.parseResult.groupIdsAuthoritative)
            onImported()
            return preview.targetTableId
        }
        } catch {
            onError(L10n.format("import_failed", error.localizedDescription))
            return nil
        }
    }

    // ← v1.0.56 T9 纯作息导入: 只建一张作息表, 不建空课表。
    // 名字已由确认框查重; 落库前再走 suggestUniqueName 兜底(同屏并发导入等边缘)。
    @discardableResult
    static func applyPurePeriodImport(
        name: String,
        parsed: ScheduleParser.ParsedPeriodTable,
        repository: ScheduleRepository? = nil,
        onImported: () -> Void,
        onError: (String) -> Void
    ) -> Bool {
        let repo = repository ?? ScheduleRepository(AppDatabase.getShared())
        UndoManager.shared.beginBatch()
        defer { UndoManager.shared.endBatch() }
        let courseNames = ((try? repo.getAllTables()) ?? []).map { $0.name }
        let periodNames = ((try? repo.getAllPeriodTables()) ?? []).map { $0.name }
        let unique = TimeTableUtils.suggestUniqueName(
            name, courseTableNames: courseNames, periodTableNames: periodNames)
        let entity = PeriodTableEntity(
            name: unique,
            nodesPerDay: max(parsed.nodesPerDay, 1),
            timeJson: parsed.timeJson)
        if (try? repo.insertPeriodTable(entity)) == nil {
            onError(L10n.format("import_failed", ""))
            return false
        }
        onImported()
        return true
    }

    /// v7.10.16k 节次无损延伸(行1644-1664/1741-1760): 插课后把老表作息∪导入作息
    /// 写回真实 owner(绑表写 period_tables, 未绑写兼容列 + nodesPerDay=延伸后最大节)。
    static func extendTimeDomain(
        repo: ScheduleRepository,
        tableId: Int64,
        incomingJson: String,
        requiredNodeCount: Int
    ) {
        guard let existingTable = (try? repo.getTable(tableId)) ?? nil else { return }
        let bound = existingTable.periodTableId.flatMap { (try? repo.getPeriodTable($0)) ?? nil }
        let extended = TimeTableUtils.mergeMostComplete(
            currentJson: bound?.timeJson ?? existingTable.timeJson,
            incomingJson: incomingJson,
            requiredNodeCount: requiredNodeCount)
        if let bound = bound {
            if extended != bound.timeJson {
                let newMaxNode = TimeTableUtils.parseTimeSlotRows(extended).map { $0.node }.max() ?? bound.nodesPerDay
                var updated = bound
                updated.timeJson = extended
                updated.nodesPerDay = newMaxNode
                _ = try? repo.savePeriodTable(updated)
            }
        } else if extended != existingTable.timeJson {
            let newMaxNode = TimeTableUtils.parseTimeSlotRows(extended).map { $0.node }.max() ?? existingTable.nodesPerDay
            var updated = existingTable
            updated.timeJson = extended
            updated.nodesPerDay = newMaxNode
            try? repo.updateTable(updated)
        }
    }

    /// ← DateUtils.kt normalizeStartDate(应用约定 startDate=周一, issue #5;
    /// 与 JwImportViewModel.normalizeStartDate 同一实现/同一严格语义):
    /// 非法/欠宽输入原样返回, 不许宽松顺延成别的日期。
    static func normalizeStartDate(_ startDate: String) -> String {
        guard let parsed = DateUtils.parseDate(startDate),
              DateUtils.fullDate(parsed) == startDate else { return startDate }
        return DateUtils.fullDate(DateUtils.mondayOf(parsed))
    }

    /// 若干 day 的本地化名拼接(dayNames: " / " join) —— 供"超过两层"提示等按 day 列举的场景复用。
    static func dayNames(_ days: [Int]) -> String {
        days.sorted().map { DateUtils.localizedDay($0) }.joined(separator: " / ")
    }

    /// 提交阶段与预览共用 CourseImportPolicy.conflicts(识别单双周与指定周次)。
    static func splitByConflict(_ incoming: [CourseEntity], existing: [CourseEntity],
                                timeJson: String) -> (clean: [CourseEntity], conflicted: [CourseEntity]) {
        var clean: [CourseEntity] = []
        var conflicted: [CourseEntity] = []
        for course in incoming {
            if existing.contains(where: { CourseImportPolicy.conflicts(course, $0, timeJson: timeJson) }) {
                conflicted.append(course)
            } else {
                clean.append(course)
            }
        }
        return (clean, conflicted)
    }

    /// 被跳过课程的提示, 课程名按出现顺序去重; 没有跳过返回 nil。
    static func conflictSkippedNote(_ courses: [CourseEntity]) -> String? {
        guard !courses.isEmpty else { return nil }
        var seen = Set<String>()
        let names = courses.map { $0.courseName }.filter { seen.insert($0).inserted }
        return L10n.format("import_conflict_skipped", names.joined(separator: " / "))
    }

    // ← uniqueImportedTableName
    static func uniqueImportedTableName(_ base: String, _ existingNames: [String]) -> String {
        let def = L10n.format("default_table_name")
        let effective = base.isEmpty ? def : base
        if !existingNames.contains(effective) {
            return effective.isEmpty ? "\(def)1" : effective
        }
        var index = 2
        while existingNames.contains("\(effective)\(index)") ||
              existingNames.contains("\(effective)(\(index))") {
            index += 1
        }
        return "\(effective)\(index)"
    }
}

// Optional.map 语义链(嵌套 optional 展平用)
extension Optional {
    func `let`<R>(_ transform: (Wrapped) -> R) -> R? {
        map(transform) ?? nil
    }
}

private struct ImportPasteTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    let textColor: UIColor
    let placeholderColor: UIColor

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .systemFont(ofSize: 16)
        view.textColor = textColor
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = true
        view.alwaysBounceVertical = false
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "import_paste_input"

        let label = context.coordinator.placeholderLabel
        label.font = view.font
        label.textColor = placeholderColor
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: view.topAnchor),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.frameLayoutGuide.trailingAnchor)
        ])
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text {
            view.text = text
        }
        view.textColor = textColor
        context.coordinator.placeholderLabel.text = placeholder
        context.coordinator.placeholderLabel.textColor = placeholderColor
        context.coordinator.placeholderLabel.isHidden = !text.isEmpty
        if isFocused && !view.isFirstResponder {
            DispatchQueue.main.async {
                if self.isFocused && !view.isFirstResponder && view.window != nil {
                    view.becomeFirstResponder()
                }
            }
        } else if !isFocused && view.isFirstResponder {
            DispatchQueue.main.async {
                if !self.isFocused && view.isFirstResponder {
                    view.resignFirstResponder()
                }
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ImportPasteTextView
        let placeholderLabel = UILabel()

        init(parent: ImportPasteTextView) {
            self.parent = parent
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            DispatchQueue.main.async { [weak self] in
                self?.parent.isFocused = true
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            DispatchQueue.main.async { [weak self] in
                self?.parent.isFocused = false
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            let value = textView.text ?? ""
            placeholderLabel.isHidden = !value.isEmpty
            if parent.text != value {
                parent.text = value
            }
        }
    }
}
