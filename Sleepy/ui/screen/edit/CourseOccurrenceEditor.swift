import SwiftUI

/// 从长按课程菜单打开的单次编辑器。存储行、源日和展示日必须来自同一次解析。
struct CourseOccurrenceEditor: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let occurrence: CourseOccurrence
    let table: TimeTableEntity
    let repository: ScheduleRepository
    let onSaved: () -> Void
    let onDismiss: () -> Void
    private let startWithDelete: Bool

    @State private var editing: Bool
    @State private var date: Date
    @State private var node: Int
    @State private var step: Int
    @State private var custom: Bool
    @State private var start: String
    @State private var end: String
    @State private var room: String
    @State private var error: String?
    @State private var busy = false
    @State private var prompt: Prompt?
    @State private var pending: PendingSave?
    @State private var showDatePicker = false
    @State private var pickerDate = Date()
    @State private var didPrepareInitialDelete = false
    @FocusState private var focusedTime: String?
    @State private var timeRevealRequest: UInt = 0
    @State private var containerWidth: CGFloat = 0
    @State private var rotationWindowUntil = Date.distantPast
    @State private var lastFocusedKey: String? = nil
    @State private var focusRestoreKey: String? = nil
    @State private var focusRestoreToken: UInt = 0

    private enum Prompt: Equatable { case destination, hidden, outgoing, conflicts, delete }
    private struct PendingSave {
        var replacement: CourseEntity?
        let courses: [CourseEntity]
        let transfers: [HolidayTransferEntry]
        let table: TimeTableEntity
        var conflicts: [String] = []
    }

    init(occurrence: CourseOccurrence, table: TimeTableEntity, repository: ScheduleRepository,
         onSaved: @escaping () -> Void, onDismiss: @escaping () -> Void, startInEdit: Bool = false,
         startWithDelete: Bool = false) {
        self.occurrence = occurrence
        self.table = table
        self.repository = repository
        self.onSaved = onSaved
        self.onDismiss = onDismiss
        self.startWithDelete = startWithDelete
        _editing = State(initialValue: startInEdit)
        let row = occurrence.course
        let range = TimeTableUtils.effectiveCourseTime(isIrregularTime: row.ownTime || row.isIrregularTime,
            startTime: row.startTime, endTime: row.endTime, startNode: row.startNode, step: row.step, timeJson: table.timeJson)
        _date = State(initialValue: occurrence.displayDate)
        _node = State(initialValue: row.startNode)
        _step = State(initialValue: row.step)
        _custom = State(initialValue: row.ownTime || row.isIrregularTime)
        _start = State(initialValue: range?.0 ?? "08:00")
        _end = State(initialValue: range?.1 ?? "09:40")
        _room = State(initialValue: row.room)
    }

    var body: some View {
        Group {
            if editing {
                editForm.sheetDetents([.large])
            } else {
                actionMenu
            }
        }
        .background((editing ? colors.background : colors.surface).ignoresSafeArea())
        .accentColor(colors.primary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("occurrence_editor")
        .sleepyConfirmDialog(
            isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }),
            title: promptTitle,
            titleIdentifier: "occurrence_prompt_title",
            message: promptMessage,
            confirmText: promptConfirmText,
            cancelText: L10n.format("conflict_detail_go_back"),
            confirmIdentifier: prompt == .delete ? "occurrence_delete_confirm" : "confirm_dialog_confirm",
            dismissIdentifier: "occurrence_prompt_cancel",
            destructive: prompt == .hidden || prompt == .conflicts || prompt == .delete,
            thirdText: prompt == .destination ? L10n.format("occurrence_direct") : nil,
            onThird: { prompt = .hidden },
            onCancel: { pending = nil },
            // 弹窗关闭会先把 prompt 置空, 这里在构建弹窗时记下当前步骤
            onConfirm: { [current = prompt] in confirmPrompt(current) })
        .sheet(isPresented: $showDatePicker) { datePickerSheet }
        .onAppear {
            guard startWithDelete, !didPrepareInitialDelete else { return }
            didPrepareInitialDelete = true
            prepare(delete: true)
        }
    }

    private var actionMenu: some View {
        ContentFittingSheet {
            VStack(alignment: .leading, spacing: 12) {
                occurrenceHeading
                actionButton("occurrence_adjust",
                             container: colors.secondaryContainer, content: colors.onSecondaryContainer) {
                    editing = true
                }
                actionButton("occurrence_delete", container: colors.errorContainer, content: colors.onErrorContainer) {
                    prepare(delete: true)
                }
                if let error {
                    Text(error).foregroundColor(colors.error).accessibilityIdentifier("occurrence_error")
                }
                Spacer().frame(height: 16)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(busy)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("occurrence_menu")
        }
    }

    private var occurrenceHeading: some View {
        Group {
            Text(occurrence.course.courseName).font(SleepyTypography.titleLarge)
                .foregroundColor(colors.onSurface)
            Text("\(HolidayTransferOps.dayKey(occurrence.displayDate)) · \(occurrence.course.nodeString())")
                .font(SleepyTypography.bodyLarge)
                .foregroundColor(colors.onSurfaceVariant)
        }
    }

    private var editForm: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format("occurrence_title"), leadingStyle: .close,
                           backIdentifier: "occurrence_cancel", onBack: {
                lastFocusedKey = nil
                rotationWindowUntil = .distantPast
                onDismiss()
            })
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        occurrenceHeading
                        dateCard
                        if hasStandardRange {
                            let shown = IntSliderRange(start: node, end: node + max(step, 1) - 1,
                                                       minimum: 1, maximum: maximumStandardNode)
                            IntRangeSlider(summary: AddCourseScreen.nodeRangeSummary(shown),
                                minValue: 1, maxValue: maximumStandardNode, startValue: shown.start, endValue: shown.end,
                                onValueChange: { node = $0; step = $1 - $0 + 1 },
                                initialStart: occurrence.course.startNode,
                                initialEnd: occurrence.course.startNode + occurrence.course.step - 1,
                                identifier: "occurrence_nodes")
                        } else {
                            HStack(spacing: 12) {
                                nodeInput("start_node", value: $node, invalidValue: Int.min, identifier: "occurrence_node")
                                nodeInput("step_count", value: $step, invalidValue: 0, identifier: "occurrence_step")
                            }
                        }
                        Toggle(L10n.format("occurrence_custom_time"), isOn: Binding(
                            get: { custom }, set: { enabled in
                                if enabled, let range = TimeTableUtils.effectiveCourseTime(isIrregularTime: false,
                                    startTime: "", endTime: "", startNode: node, step: step, timeJson: table.timeJson) {
                                    start = range.0
                                    end = range.1
                                }
                                custom = enabled
                            }))
                            .toggleStyle(OccurrenceCheckboxStyle(identifier: "occurrence_custom_time"))
                        if custom {
                            HStack(spacing: 12) {
                                timeInput("occurrence_start_time", text: $start)
                                timeInput("occurrence_end_time", text: $end)
                            }
                        }
                        FieldTextField(text: $room, label: L10n.format("course_room"), identifier: "occurrence_room")
                            .focused($focusedTime, equals: "occurrence_room")
                            .id("occurrence_room")
                        if let error {
                            Text(error).foregroundColor(colors.error).accessibilityIdentifier("occurrence_error")
                        }
                        actionButton("occurrence_save", container: colors.primary, content: colors.onPrimary) { prepare(delete: false) }
                        Spacer().frame(height: 16)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .foregroundColor(colors.onSurface)
                .background(colors.background.ignoresSafeArea())
                .background(GeometryReader { geometry in
                    Color.clear
                        .onAppear { containerWidth = geometry.size.width }
                        .onChange(of: geometry.size) { newSize in
                            if abs(newSize.width - containerWidth) > 20 {
                                containerWidth = newSize.width
                                markRotationWindow()
                            }
                            timeRevealRequest &+= 1
                        }
                })
                .onChange(of: verticalSizeClass) { _ in
                    markRotationWindow()
                    timeRevealRequest &+= 1
                }
                .onChange(of: focusedTime) { value in
                    if let value {
                        lastFocusedKey = value
                    } else if Date() <= rotationWindowUntil, let key = lastFocusedKey,
                              !busy, !showDatePicker, prompt == nil {
                        focusRestoreKey = key
                        focusRestoreToken &+= 1
                    } else {
                        lastFocusedKey = nil
                    }
                    timeRevealRequest &+= 1
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
                    timeRevealRequest &+= 1
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    timeRevealRequest &+= 1
                }
                .task(id: focusRestoreToken) {
                    await restoreFocusAfterRotation()
                }
                .task(id: timeRevealRequest) {
                    await revealFocusedTime(using: proxy)
                }
                .disabled(busy)
            }
        }
    }
    private func markRotationWindow() {
        rotationWindowUntil = Date().addingTimeInterval(0.9)
        if focusedTime == nil, let key = lastFocusedKey, !busy, !showDatePicker, prompt == nil {
            focusRestoreKey = key
            focusRestoreToken &+= 1
        }
    }
    @MainActor
    private func restoreFocusAfterRotation() async {
        guard let key = focusRestoreKey else { return }
        // Keep the active time field focused when UIKit's sheet transition temporarily resigns it.
        do { try await Task.sleep(nanoseconds: 250_000_000) }
        catch { return }
        guard !Task.isCancelled, focusedTime == nil, Date() <= rotationWindowUntil,
              !busy, !showDatePicker, prompt == nil else { return }
        focusedTime = key
        focusRestoreKey = nil
        timeRevealRequest &+= 1
    }
    @MainActor
    private func revealFocusedTime(using proxy: ScrollViewProxy) async {
        guard let key = focusedTime else { return }
        // Wait for bursty rotation and keyboard frame animations to settle before scrolling.
        do { try await Task.sleep(nanoseconds: 150_000_000) }
        catch { return }
        guard !Task.isCancelled, focusedTime == key else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            proxy.scrollTo(key, anchor: .center)
        }
    }
    @ViewBuilder private var dateCard: some View {
        if style == .liquidGlass {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.format("occurrence_date"))
                    .sleepyScaledFont(12, relativeTo: .caption)
                    .foregroundColor(colors.onSurfaceVariant)
                Button {
                    pickerDate = date
                    showDatePicker = true
                } label: {
                    Label {
                        Text(date, formatter: dateFormatter)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        AndroidMaterialIcon(name: .calendarMonth, size: 24)
                    }
                }
                .sleepyPlatformButtonStyle()
                .controlSize(.large)
                .tint(colors.primary)
                .accessibilityIdentifier("occurrence_date")
            }
        } else {
            classicDateCard
        }
    }
    private var classicDateCard: some View {
        Button { pickerDate = date; showDatePicker = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(L10n.format("occurrence_date")).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                    Text(date, formatter: dateFormatter).font(SettingsLayout.itemStyle).foregroundColor(colors.onSurface)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AndroidMaterialIcon(name: .calendarMonth, size: 24).foregroundColor(colors.primary)
            }
            .padding(16)
            .overlay(RoundedRectangle(cornerRadius: SleepyShapes.medium).stroke(colors.outline, lineWidth: 1))
        }
        .sleepyPlatformButtonStyle()
        .accessibilityIdentifier("occurrence_date")
    }
    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = LocaleHelper.locale(for: AppPrefs.shared.getLanguage())
        formatter.dateStyle = .full
        formatter.timeZone = CourseOccurrences.calendar.timeZone
        return formatter
    }
    private var datePickerSheet: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text(L10n.format("select_date"))
                    .font(SleepyTypography.titleLarge)
                    .foregroundColor(colors.onSurface)
                DatePicker(L10n.format("occurrence_date"), selection: $pickerDate,
                           in: datePickerBounds, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden()
                    .environment(\.timeZone, CourseOccurrences.calendar.timeZone)
                    .environment(\.locale, LocaleHelper.locale(for: AppPrefs.shared.getLanguage()))
                DialogActionButtons(confirmText: L10n.format("ok"), onConfirm: {
                    guard isSelectableOccurrenceDate(pickerDate) else { return }
                    date = CourseOccurrences.calendar.startOfDay(for: pickerDate)
                    showDatePicker = false
                },
                    dismissText: L10n.format("cancel"), onDismiss: { showDatePicker = false },
                    confirmEnabled: isSelectableOccurrenceDate(pickerDate),
                    confirmIdentifier: "date_picker_confirm", dismissIdentifier: "date_picker_cancel")
            }.padding(16)
        }.tint(colors.primary).background(colors.surface.ignoresSafeArea()).sheetDetents([.large])
    }
    private var datePickerBounds: ClosedRange<Date> {
        let original = CourseOccurrences.calendar.startOfDay(for: occurrence.displayDate)
        guard let first = CourseOccurrences.date(startDate: table.startDate, week: 1, day: 1),
              let last = CourseOccurrences.date(startDate: table.startDate, week: table.maxWeek, day: 7),
              first <= last else { return original...original }
        // Native DatePicker supports one continuous range. If a transferred
        // occurrence lies outside the semester, retain that original day too;
        // the confirmation gate excludes every other day in the gap.
        return min(first, original)...max(last, original)
    }
    private func isSelectableOccurrenceDate(_ candidate: Date) -> Bool {
        let calendar = CourseOccurrences.calendar
        if calendar.isDate(candidate, inSameDayAs: occurrence.displayDate) { return true }
        guard let week = CourseOccurrences.week(startDate: table.startDate, date: candidate) else { return false }
        return week <= table.maxWeek
    }
    private func nodeInput(_ key: String, value: Binding<Int>, invalidValue: Int, identifier: String) -> some View {
        OccurrenceNodeInput(label: L10n.format(key), value: value, invalidValue: invalidValue, identifier: identifier)
    }
    private func timeInput(_ key: String, text: Binding<String>) -> some View {
        TextField("", text: text)
            .textFieldStyle(.plain).font(SleepyTypography.bodyLarge).keyboardType(.numbersAndPunctuation)
            .padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 56)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(colors.outline, lineWidth: 1))
            .overlay(alignment: .topLeading) {
                Text(L10n.format(key)).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                    .padding(.horizontal, 4).background(colors.background).padding(.leading, 12).offset(y: -7).accessibilityHidden(true)
            }
            .focused($focusedTime, equals: key)
            .accessibilityLabel(L10n.format(key)).accessibilityIdentifier(key).id(key)
    }
    @ViewBuilder
    private func actionButton(_ key: String, identifier: String? = nil, container: Color, content: Color, action: @escaping () -> Void) -> some View {
        if style == .liquidGlass {
            Button(role: key == "occurrence_delete" ? .destructive : nil, action: action) {
                Text(L10n.format(key)).foregroundColor(content).frame(maxWidth: .infinity)
            }
            .sleepyPlatformButtonStyle(prominent: key == "occurrence_save")
            .controlSize(.large)
            .tint(key == "occurrence_delete" ? colors.error : key == "occurrence_adjust" ? colors.secondary : colors.primary)
            .accessibilityIdentifier(identifier ?? key)
        } else {
            Button(action: action) {
                Text(L10n.format(key)).font(SleepyTypography.labelLarge).foregroundColor(content)
                    .frame(maxWidth: .infinity).frame(height: 48).background(container).clipShape(Capsule())
            }.buttonStyle(SleepyButtonStyle()).accessibilityIdentifier(identifier ?? key)
        }
    }

    private var maximumStandardNode: Int { TimeTableUtils.maxStandardNode(table.timeJson) }
    private var hasStandardRange: Bool {
        (1...max(1, maximumStandardNode)).contains(occurrence.course.startNode) && !occurrence.course.isIrregularNode
    }
    private var promptTitle: String {
        switch prompt {
        case .destination: return L10n.format("occurrence_destination_title")
        case .hidden: return L10n.format("occurrence_hidden_title")
        case .outgoing: return L10n.format("occurrence_outgoing_title")
        case .conflicts: return L10n.format("conflict_detail_title")
        case .delete: return L10n.format("occurrence_delete_title")
        case nil: return ""
        }
    }
    private var promptMessage: String {
        switch prompt {
        case .destination, .hidden:
            let selectedDay = HolidayTransferOps.dayKey(date)
            let source = pending?.transfers.last { HolidayTransferOps.dayKey($0.targetDate) == selectedDay }?.sourceDate
            return L10n.format(prompt == .destination ? "occurrence_destination_message" : "occurrence_hidden_message",
                               occurrence.course.courseName, selectedDay, source.map(HolidayTransferOps.dayKey) ?? "")
        case .outgoing:
            let target = pending?.transfers.last { HolidayTransferOps.dayKey($0.sourceDate) == HolidayTransferOps.dayKey(date) }?.targetDate
            return L10n.format("occurrence_outgoing_message", occurrence.course.courseName, HolidayTransferOps.dayKey(date),
                               target.map(HolidayTransferOps.dayKey) ?? L10n.format("occurrence_transfer_day"))
        case .conflicts: return pending?.conflicts.joined(separator: "\n") ?? ""
        case .delete: return "\(occurrence.course.courseName)\n\(HolidayTransferOps.dayKey(occurrence.displayDate)) · \(occurrence.course.nodeString())"
        case nil: return ""
        }
    }
    private var promptConfirmText: String {
        switch prompt {
        case .destination: return L10n.format("occurrence_follow_transfer")
        case .hidden: return L10n.format("occurrence_direct_anyway")
        case .outgoing: return L10n.format("occurrence_continue")
        case .conflicts: return L10n.format("conflict_detail_save_anyway")
        case .delete: return L10n.format("occurrence_delete")
        case nil: return ""
        }
    }
    private func confirmPrompt(_ current: Prompt?) {
        switch current {
        case .destination: chooseDestination(follow: true)
        case .hidden, .outgoing: checkConflicts()
        case .conflicts, .delete: commit()
        case nil: break
        }
    }

    private func prepare(delete: Bool) {
        guard !busy else { return }
        error = nil
        do {
            guard let storedTable = try repository.getTable(table.id) else { throw CourseOccurrences.ValidationError.invalidOccurrence }
            let effective = storedTable.hydratedWith(try repository.effectivePeriodTable(tableId: table.id))
            let courses = try repository.getCourses(table.id)
            let transfers = AppPrefs.shared.getHolidayTransfers(table.id)
            guard courses.contains(occurrence.course),
                  let resolved = CourseOccurrences.resolve(course: occurrence.course, displayDate: occurrence.displayDate,
                                                           table: effective, transfers: transfers),
                  HolidayTransferOps.dayKey(resolved.sourceDate) == HolidayTransferOps.dayKey(occurrence.sourceDate) else {
                throw CourseOccurrences.ValidationError.invalidOccurrence
            }
            var replacement: CourseEntity?
            if !delete {
                var edited = occurrence.course
                edited.startNode = node
                edited.step = step
                edited.room = room == occurrence.course.room ? room : room.trimmingCharacters(in: .whitespacesAndNewlines)
                edited.ownTime = custom
                edited.isIrregularTime = custom
                edited.isIrregularNode = TimeTableUtils.parseTimeSlotRows(effective.timeJson).contains { $0.node == node && $0.edgeClass != nil }
                edited.startTime = custom ? start.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                edited.endTime = custom ? end.trimmingCharacters(in: .whitespacesAndNewlines) : ""
                try CourseOccurrences.validateTime(edited, table: effective)
                edited = edited.normalizeNode(timeJson: effective.timeJson)
                replacement = try CourseOccurrences.replacementForEdit(edited, occurrence: occurrence,
                    selectedDate: date, table: effective)
            }
            pending = PendingSave(replacement: replacement, courses: courses, transfers: transfers, table: effective)
            if delete { prompt = .delete; return }
            switch CourseOccurrences.dateApproval(originalDate: occurrence.displayDate, selectedDate: date, transfers: transfers) {
            case .destination: prompt = .destination; return
            case .outgoing: prompt = .outgoing; return
            case .none: break
            }
            checkConflicts()
        } catch { self.error = error.localizedDescription }
    }

    private func chooseDestination(follow: Bool) {
        guard var draft = pending, let replacement = draft.replacement else { return }
        do {
            if follow, let source = HolidayTransferOps.courseDateForDate(date, draft.transfers) {
                draft.replacement = try CourseOccurrences.atDate(replacement, date: source, table: draft.table, fixed: false)
            }
            pending = draft
            checkConflicts()
        } catch { self.error = error.localizedDescription; pending = nil }
    }

    private func checkConflicts() {
        guard var draft = pending, let replacement = draft.replacement else { return }
        do {
            let remaining = try CourseOccurrences.without(occurrence.course, sourceDate: occurrence.sourceDate, startDate: draft.table.startDate)
            draft.conflicts = CourseOccurrences.conflictDetails(drafts: [replacement],
                stored: draft.courses.filter { $0.id != occurrence.course.id } + remaining,
                table: draft.table, transfers: draft.transfers)
            pending = draft
            if draft.conflicts.isEmpty { commit() } else { prompt = .conflicts }
        } catch { self.error = error.localizedDescription; pending = nil }
    }

    private func commit() {
        guard let draft = pending, !busy else { return }
        busy = true
        defer { busy = false; pending = nil }
        do {
            if try repository.saveOccurrence(occurrence, replacement: draft.replacement, expectedCourses: draft.courses,
                                             expectedTable: draft.table, expectedTransfers: draft.transfers) {
                onSaved()
                onDismiss()
            } else { error = L10n.format("occurrence_stale") }
        } catch { self.error = error.localizedDescription }
    }
}

private struct OccurrenceNodeInput: View {
    @Environment(\.localWakeUpColors) private var colors
    let label: String
    @Binding var value: Int
    let invalidValue: Int
    let identifier: String
    @State private var text: String

    init(label: String, value: Binding<Int>, invalidValue: Int, identifier: String) {
        self.label = label
        self._value = value
        self.invalidValue = invalidValue
        self.identifier = identifier
        self._text = State(initialValue: String(value.wrappedValue))
    }

    private func parsedValue(_ input: String) -> Int {
        // Android keeps the raw node/step text and validates Int on save.
        // Preserve invalid input visibly while making the existing save
        // validation reject it instead of silently saving an older value.
        Int32(input).map { Int($0) } ?? invalidValue
    }

    var body: some View {
        TextField("", text: Binding(get: { text }, set: {
            text = $0
            value = parsedValue($0)
        }))
        .textFieldStyle(.plain).font(SleepyTypography.bodyLarge).keyboardType(.numbersAndPunctuation)
        .padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 56)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(colors.outline, lineWidth: 1))
        .overlay(alignment: .topLeading) {
            Text(label).font(SettingsLayout.descriptionStyle).foregroundColor(colors.onSurfaceVariant)
                .padding(.horizontal, 4).background(colors.background).padding(.leading, 12).offset(y: -7)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(label).accessibilityIdentifier(identifier)
        .onChange(of: value) { updated in
            if parsedValue(text) != updated { text = String(updated) }
        }
    }
}

private struct OccurrenceCheckboxStyle: ToggleStyle {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    let identifier: String

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if style == .liquidGlass {
            HStack {
                configuration.label
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 12)
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(colors.primary)
                    .accessibilityIdentifier(identifier)
            }
            .contentShape(Rectangle())
            .onTapGesture { configuration.isOn.toggle() }
        } else {
            classicCheckbox(configuration: configuration)
        }
    }

    private func classicCheckbox(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 0) {
                MaterialSelectionIndicator(kind: .checkbox, selected: configuration.isOn)
                    .frame(width: 48, height: 48)
                configuration.label.font(SettingsLayout.itemStyle).foregroundColor(colors.onSurface).multilineTextAlignment(.leading)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier(identifier)
        .accessibilityValue(configuration.isOn ? "1" : "0")
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// 供详情页接入的完整入口；先按 id 取原行，拒绝使用网格投影副本进行写入。
struct CourseOccurrenceActions: View {
    @Environment(\.localWakeUpColors) private var colors
    let courseId: Int64
    let displayDate: Date
    let table: TimeTableEntity
    let repository: ScheduleRepository
    let onSaved: () -> Void
    @State private var target: EditorTarget?
    @State private var error: String?
    private struct EditorTarget: Identifiable { let id = UUID(); let occurrence: CourseOccurrence; let table: TimeTableEntity }

    var body: some View {
        VStack {
            Button(L10n.format("occurrence_actions")) {
                do {
                    guard let course = try repository.getCourse(courseId),
                          let stored = try repository.getTable(table.id) else { throw CourseOccurrences.ValidationError.invalidOccurrence }
                    let effective = stored.hydratedWith(try repository.effectivePeriodTable(tableId: stored.id))
                    guard let occurrence = CourseOccurrences.resolve(course: course, displayDate: displayDate, table: effective,
                        transfers: AppPrefs.shared.getHolidayTransfers(stored.id)) else { throw CourseOccurrences.ValidationError.invalidOccurrence }
                    target = EditorTarget(occurrence: occurrence, table: effective)
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
            .accessibilityIdentifier("course_occurrence_actions")
            if let error { Text(error).foregroundColor(colors.error) }
        }
        .sheet(item: $target) { item in
            CourseOccurrenceEditor(occurrence: item.occurrence, table: item.table, repository: repository,
                                   onSaved: onSaved, onDismiss: { target = nil })
        }
    }
}
