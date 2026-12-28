// CourseDetailSheet.swift — ← ui/component/CourseDetailSheet.kt
// 课程详情 Bottom Sheet — 仿 switchable.html .modal-backdrop
// 结构: Header(课程名) → TimeChip(secondaryContainer pill) → 字段行 → 编辑按钮。

import SwiftUI

/// Kotlin `String.isBlank()` 语义: 纯空白(含换行/制表符)也算空 — iOS 侧 .isEmpty 会把
/// "  " 当非空, 与 原版本 ifBlank/isNotBlank 分叉 (← CourseDetailSheet.kt:98/112/113/192)。
private func isNotBlank(_ text: String) -> Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

private func orBlank(_ text: String, _ fallback: String) -> String {
    isNotBlank(text) ? text : fallback
}

struct CourseDetailSheet: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @Environment(\.dismiss) private var dismiss
    let course: CourseEntity?
    var timeString: String? = nil
    var allCourses: [CourseEntity] = []
    var onEdit: ((CourseEntity) -> Void)? = nil
    /// 用户报障 2026-09-10: 非网格面(详情页)聚簇必须与网格同一时间域 —
    /// ownTime 课落库的 startNode/step 是表单占位值, 节点域聚簇会把时间零交集的
    /// 两门 ownTime 课(节点区间恰好相同)误判成冲突簇。nil = 旧行为(节点域)。
    var timeJson: String? = nil
    var displayDate: Date? = nil
    var occurrenceTable: TimeTableEntity? = nil
    var occurrenceRepository: ScheduleRepository? = nil
    var onOccurrenceSaved: () -> Void = {}

    @ObservedObject private var defaultTopStore = ConflictDefaultTopStore.shared

    var body: some View {
        if let course = course {
            // 冲突簇上下文(仅当 day 下 ≥2 课区间相交时才存在) — ← ConflictLayoutEngine.findClusters
            let clusterInfo = clusterOf(course)

            // Android's expanded state still wraps short content. Cap long content
            // at the native sheet's available height and keep all actions scrollable.
            ContentFittingSheet {
                VStack(alignment: .leading, spacing: 0) {
                    // 有意差异: 原版本 无关闭按钮(下滑手势/点遮罩关闭), iOS 补充 ✕
                    // ← 对齐安卓 #574「课程详情完整显示超长课名」: maxLines 传 nil 不截断
                    SheetHeader(title: orBlank(course.courseName, L10n.format("course_detail_title")),
                                closeIdentifier: "detail_close", maxLines: nil) { onDismiss() }

                    // Body
                    VStack(alignment: .leading, spacing: 12) {
                        if let timeString = timeString {
                            TimeChip(text: timeString)
                        }

                        // ← 对齐安卓 #574: 课名已经是标题, 这里的课名详情行是重复说明, 已删除。
                        if isNotBlank(course.teacher) {
                            DetailRow(key: L10n.format("course_field_teacher"), value: course.teacher)
                        }
                        if isNotBlank(course.room) {
                            DetailRow(key: L10n.format("course_field_room"), value: course.room)
                        }
                        DetailRow(key: L10n.format("course_field_week"),
                                  value: L10n.format("course_week_range", course.nodeString(isShort: true),
                                                     course.startWeek, course.endWeek))
                        if isNotBlank(course.note) {
                            DetailRow(key: L10n.format("course_field_note"), value: course.note)
                        }

                        if let cluster = clusterInfo {
                            DefaultTopPickerSection(cluster: cluster,
                                                    selectedCourseId: course.id)
                        }

                        if let onEdit = onEdit {
                            Button {
                                onEdit(course)
                            } label: {
                                Text(L10n.format("course_detail_edit_course"))
                                    .font(SleepyTypography.labelLarge)
                                    .foregroundColor(colors.onPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: style == .liquidGlass ? nil : 44)
                                    .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: colors.primary, prominent: true)
                            }
                            .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .tint(colors.primary)
                            .accessibilityIdentifier("detail_edit")
                        }
                    }
                    // ← 对齐安卓 #574: 去掉正文自己的上下 12dp, 与标题的间距改由标题自身的
                    //   下内距承担(SheetHeader 自带 bottom=12), 底部 24dp 保持不变。
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            // The native sheet retains its rounded corners, grabber and swipe dismissal.
        }
    }

    private func onDismiss() {
        dismiss()
    }

    /// 找出 course 所在冲突簇(仅当 day 下 ≥2 课区间相交时才返回)。
    /// 带 timeJson 走分钟域(与网格一致), ownTime 课先归一化。
    private func clusterOf(_ course: CourseEntity) -> ConflictCluster? {
        let sameDay = allCourses.filter { $0.day == course.day }
            .map { timeJson == nil ? $0 : $0.normalizeNode(timeJson: timeJson!) }
        return ConflictLayoutEngine.findClusters(sameDay, timeJson: timeJson)
            .first { $0.courses.contains { $0.id == course.id } }
            .flatMap { $0.courses.count >= 2 ? $0 : nil }
    }
}

/// 课程详情与分享两个底部弹层共用的头部: 标题、关闭按钮与头部底色。
struct SheetHeader: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let title: String
    let closeIdentifier: String
    // ← 对齐安卓 #574 SleepySheetTitle(maxLines): 默认仍是 3 行(分享弹层等调用方不传);
    //   courseName 可能很长, 课程详情页传 nil 显示不截断。
    var maxLines: Int? = 3
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Text(title)
                .font(SleepyTypography.titleLarge)
                .foregroundColor(colors.onSurface)
                .lineLimit(maxLines)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .foregroundColor(colors.onSurfaceVariant)
                    .frame(width: style == .classic ? 48 : 44, height: style == .classic ? 48 : 44)
                    .contentShape(Rectangle())
            }
            .sleepyPlatformButtonStyle(cornerRadius: 24, compact: true, shape: .circle)
            .frame(width: 48, height: 48)
            .accessibilityLabel(L10n.format("action_close"))
            .accessibilityIdentifier(closeIdentifier)
        }
        .padding(.horizontal, 16)
        // ← 对齐安卓 #574 SleepySheetTitle: 顶部内距由 16 改 0, 上方留白改由弹层自身的
        //   拖动条区域承担(ContentFittingSheet 已有 top=24, 不再双重叠加)。
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
    }
}

// 默认置顶选择区(v7.9 设计):按图层一行,每行 = radio + 该图层全部课程名(顿号/、分隔);
// 默认无勾选(系统按 primaryComparator 自动);选中 → 写 AppPrefs(持久化);再点同一项 = 取消。
private struct DefaultTopPickerSection: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    @ObservedObject private var defaultTopStore = ConflictDefaultTopStore.shared
    let cluster: ConflictCluster
    let selectedCourseId: Int64

    var body: some View {
        // 簇键:公式唯一真值在引擎 — 与 ConflictClusterCard / topOverrides 同源 (← conflictClusterKey)
        let layers = ConflictLayoutEngine.chainGroups(cluster.courses)
        let clusterKey = ConflictLayoutEngine.conflictClusterKey(cluster)
        let savedRepId: Int64? = defaultTopStore.map[clusterKey]

        // v7.10.16p: 单图层(全部课并排无真重叠, 链组把它们串成一条链而已)没有"谁压谁",
        // 选择置顶无意义 — ← 原 `if (layers.size < 2) return`(用户报障「没有冲突的课也弹默认置顶」)
        Group {
            if layers.count >= 2 {
                // ← 对齐安卓 #574: 组内行距 2 改 4, 标题下内距去掉(只留 top=4)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.format("conflict_default_top_title"))
                        .font(SettingsLayout.cardTitleStyle)
                        .foregroundColor(colors.onSurface)
                        .padding(.top, 4)

                    if style == .liquidGlass {
                        Picker(L10n.format("conflict_default_top_title"), selection: Binding<Int64?>(
                            get: { layers.contains { $0.first?.id == savedRepId } ? savedRepId : nil },
                            set: { AppPrefs.shared.putConflictDefaultTop(clusterKey, $0) }
                        )) {
                            Text(L10n.format("color_auto")).tag(Optional<Int64>.none)
                            ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in
                                Text(layer.map { orBlank($0.courseName, "—") }.joined(separator: "、"))
                                    .tag(Optional(layer.first!.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .tint(colors.primary)
                        .accessibilityIdentifier("conflict_default_top_picker")
                    } else {
                        ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in
                            let layerRepId = layer.first!.id
                            // ← 原版本 kt:192 `it.courseName.ifBlank { "—" }` — 纯空白名同样兜底 "—"
                            let label = layer.map { orBlank($0.courseName, "—") }.joined(separator: "、")
                            let selected = savedRepId == layerRepId
                            Button {
                                AppPrefs.shared.putConflictDefaultTop(clusterKey, selected ? nil : layerRepId)
                            } label: {
                                HStack(spacing: 4) {
                                    MaterialSelectionIndicator(kind: .radio, selected: selected)
                                    Text(label)
                                        .font(SettingsLayout.itemStyle)
                                        .foregroundColor(colors.onSurface)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SleepyButtonStyle())
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
        }
    }
}

// ← TimeChip
private struct TimeChip: View {
    @Environment(\.localWakeUpColors) private var colors
    let text: String

    var body: some View {
        Text(text)
            .sleepyScaledFont(12, weight: .medium, relativeTo: .caption)
            .foregroundColor(colors.onSecondaryContainer)
            // ← 对齐安卓 #574: 垂直内距 6 改 4
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(colors.secondaryContainer)
            .cornerRadius(SleepyShapes.medium)
    }
}

// ← DetailRow
private struct DetailRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let key: String
    let value: String
    @ScaledMetric(relativeTo: .body) private var keyWidth: CGFloat = 54

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(key)
                .sleepyScaledFont(14, relativeTo: .body)
                .foregroundColor(colors.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: keyWidth, alignment: .leading)
            Text(value)
                .sleepyScaledFont(14, relativeTo: .body)
                .foregroundColor(colors.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
