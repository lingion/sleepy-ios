import SwiftUI

struct CourseSelectionSheet: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let groups: [ImportCourseGroup]
    let onConfirm: (Set<String>) -> Void
    let onDismiss: () -> Void
    @State private var selected: Set<String>

    init(parseResult: ScheduleParser.ParseResult, onConfirm: @escaping (Set<String>) -> Void, onDismiss: @escaping () -> Void) {
        let groups = AddCoursesImport.groups(parseResult.courses)
        self.groups = groups
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        _selected = State(initialValue: Set(groups.map(\.id)))
    }

    var body: some View {
        VStack(spacing: 0) {
            selectionTopBar
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                        selectionRow(for: group)
                        .background(colors.surfaceContainer).cornerRadius(SleepyShapes.large)
                        .accessibilityIdentifier("select_course#\(index)")
                        .accessibilityValue(selected.contains(group.id) ? "1" : "0")
                        .accessibilityAddTraits(selected.contains(group.id) ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colors.background.ignoresSafeArea())
        .accessibilityAction(.escape, onDismiss)
    }

    private var selectionTopBar: some View {
        Group {
            if #available(iOS 16.0, *) {
                ViewThatFits(in: .horizontal) {
                    inlineSelectionTopBar
                    stackedSelectionTopBar
                }
            } else {
                stackedSelectionTopBar
            }
        }
        .padding(.horizontal, 4)
        .background(colors.background)
    }

    private var inlineSelectionTopBar: some View {
        HStack(spacing: 0) {
            selectionBackButton
            selectionHeading
                .fixedSize(horizontal: true, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 4)
            selectionActions
                .fixedSize(horizontal: true, vertical: true)
        }
        .frame(minHeight: 64)
    }

    private var stackedSelectionTopBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                selectionBackButton
                selectionHeading
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 4)
            }
            .frame(minHeight: 64)
            selectionActions
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var selectionBackButton: some View {
        Button(action: onDismiss) {
            AndroidSettingsIcon(name: .arrowBack, size: 24)
                .foregroundColor(colors.onBackground)
                .frame(width: style == .classic ? 48 : 44, height: style == .classic ? 48 : 44)
                .contentShape(Rectangle())
        }
        .sleepyPlatformButtonStyle(cornerRadius: 20, compact: true, shape: .circle)
        .frame(width: 48, height: 48)
        .accessibilityLabel(L10n.format("back"))
        .accessibilityIdentifier("import_select_cancel")
    }

    private var selectionHeading: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.format("select_courses_title"))
                .font(SleepyTypography.titleLarge)
                .foregroundColor(colors.onBackground)
                .accessibilityAddTraits(.isHeader)
            Text(L10n.format("select_courses_count", selected.count, groups.count))
                .font(SleepyTypography.labelSmall)
                .foregroundColor(colors.onSurfaceVariant)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var selectionActions: some View {
        HStack(spacing: 0) {
            Button {
                selected = selected.count == groups.count ? [] : Set(groups.map(\.id))
            } label: {
                Text(L10n.format(selected.count == groups.count ? "select_courses_none" : "select_courses_all"))
                    .font(SleepyTypography.labelLarge)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(SleepyButtonStyle())
            .foregroundColor(colors.primary)
            .accessibilityIdentifier("import_select_all")

            Button { onConfirm(selected) } label: {
                Text(L10n.format("import_confirm"))
                    .font(SleepyTypography.labelLarge)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(SleepyButtonStyle())
            .foregroundColor(selected.isEmpty ? colors.onSurface.opacity(SleepyTheme.Alpha.disabled) : colors.primary)
            .disabled(selected.isEmpty)
            .accessibilityIdentifier("import_select_confirm")
        }
    }

    @ViewBuilder
    private func selectionRow(for group: ImportCourseGroup) -> some View {
        if style == .liquidGlass {
            Toggle(isOn: Binding(
                get: { selected.contains(group.id) },
                set: { setSelected($0, for: group.id) }
            )) {
                courseDetails(for: group)
            }
            .toggleStyle(.switch)
            .tint(colors.primary)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        } else {
            Button { setSelected(!selected.contains(group.id), for: group.id) } label: {
                HStack(spacing: 0) {
                    MaterialSelectionIndicator(kind: .checkbox, selected: selected.contains(group.id))
                        .frame(width: 48, height: 48)
                    courseDetails(for: group)
                }
                .padding(.leading, 4)
                .padding(.trailing, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(SleepyButtonStyle())
        }
    }

    private func courseDetails(for group: ImportCourseGroup) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(group.courseName.isEmpty ? L10n.format("course_detail_title") : group.courseName)
                .font(SettingsLayout.contentNameStyle).foregroundColor(colors.onSurface)
            if !group.teacher.isEmpty {
                metadata(group.teacher, icon: .person)
            }
            ForEach(group.rooms, id: \.self) { metadata($0, icon: .locationOn) }
            Text(L10n.format("course_list_arrangements", group.rows.count)).font(SleepyTypography.labelSmall)
        }
        .foregroundColor(colors.onSurfaceVariant)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metadata(_ text: String, icon: AndroidSettingsIcon.Name) -> some View {
        HStack(spacing: 6) {
            AndroidSettingsIcon(name: icon, size: 14)
            Text(text).font(SettingsLayout.descriptionStyle)
        }
    }

    private func setSelected(_ isSelected: Bool, for id: String) {
        if isSelected { selected.insert(id) }
        else { selected.remove(id) }
    }
}
