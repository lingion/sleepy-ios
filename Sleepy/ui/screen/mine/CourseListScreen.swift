// CourseListScreen.swift — ← ui/screen/mine/CourseListScreen.kt
// 2026-09-21 用户令: 我的页「课程数」卡 → 新页, 列出当前课表所有课程(按课程名聚合)。
// 与管理页不同: 这里以「课程组」为单位, 一个名字出现多次(同一课程多次上课安排)聚合为
// 一张卡显示, 副标题注明「X 个上课安排」; 字段: 课程名 / 老师 / 教室 / 全部周次段。

import SwiftUI

/// 课程组 — 按课程名聚合；组内所有行共享同一老师和地点时只展示一次，否则按安排逐行展示。
struct CourseGroup: Identifiable {
    let name: String
    let rows: [CourseEntity]

    var id: String { name }

    var hasSharedTeacherAndRoom: Bool {
        guard let first = rows.first else { return true }
        let t = first.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = first.room.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.allSatisfy {
            $0.teacher.trimmingCharacters(in: .whitespacesAndNewlines) == t &&
            $0.room.trimmingCharacters(in: .whitespacesAndNewlines) == r
        }
    }
}

func groupCoursesForList(_ courses: [CourseEntity]) -> [CourseGroup] {
    var dict: [String: [CourseEntity]] = [:]
    for row in courses {
        let key = row.courseName.isBlank ? row.groupId : row.courseName
        dict[key, default: []].append(row)
    }
    return dict.map { name, rows in CourseGroup(name: name, rows: rows) }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

struct CourseListScreen: View {
    @Environment(\.localWakeUpColors) private var colors
    let onBack: () -> Void

    @EnvironmentObject var viewModel: ScheduleViewModel
    @State private var topScrolled = false

    private var grouped: [CourseGroup] {
        groupCoursesForList(viewModel.state.courses)
    }

    var body: some View {
        VStack(spacing: 0) {
            // ← 原版本 TopAppBar(containerColor=background, titleContentColor/navigationIconContentColor
            //   =onBackground, titleLarge 22 左对齐, 高度 64): 复用兄弟页同款 SettingsTopBar
            SettingsTopBar(title: L10n.t("course_list_title"), scrolled: topScrolled, onBack: onBack)
            if grouped.isEmpty {
                Spacer()
                Text(L10n.t("course_list_empty"))
                    .font(SleepyTypography.bodyLarge) // ← bodyLarge(16sp)
                    .foregroundColor(colors.onSurfaceVariant)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(grouped) { group in
                            CourseGroupCard(group: group)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .background(SettingsTopBarScrollProbe(scrolled: $topScrolled))
                }
                .coordinateSpace(name: SettingsTopBarScrollProbe.space)
            }
        }
        .background(colors.background) // ← 原 Scaffold containerColor = colors.background
        .navigationBarHidden(true)
    }
}

private struct CourseGroupCard: View {
    @Environment(\.localWakeUpColors) private var colors
    let group: CourseGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group.name.isBlank ? L10n.t("course_detail_title") : group.name)
                .font(SettingsLayout.contentNameStyle) // 内容主名 16 半粗
                .foregroundColor(colors.onSurface)
            if group.hasSharedTeacherAndRoom, let first = group.rows.first {
                TeacherAndRoomView(row: first)
            }
            Text(L10n.format("course_list_arrangements", group.rows.count))
                .font(SleepyTypography.labelSmall) // ← labelSmall(11sp Medium)
                .foregroundColor(colors.onSurfaceVariant)
            VStack(alignment: .leading, spacing: group.hasSharedTeacherAndRoom ? 2 : 8) {
                ForEach(group.rows, id: \.id) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        ArrangementRowView(row: row)
                        if !group.hasSharedTeacherAndRoom {
                            TeacherAndRoomView(row: row)
                                .padding(.leading, 16)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large) // ← 16, 对齐原实现 shapes.large 及兄弟文件惯例
    }
}

private struct TeacherAndRoomView: View {
    let row: CourseEntity

    var body: some View {
        let teacher = row.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        let room = row.room.trimmingCharacters(in: .whitespacesAndNewlines)
        if !teacher.isEmpty {
            MetaRow(icon: .person, text: teacher)
        }
        if !room.isEmpty {
            MetaRow(icon: .locationOn, text: room)
        }
    }
}

private struct MetaRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let icon: AndroidSettingsIcon.Name
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            AndroidSettingsIcon(name: icon, size: 14) // ← 原 Modifier.size(14.dp)
                .foregroundColor(colors.onSurfaceVariant)
            Text(text)
                .font(SettingsLayout.descriptionStyle) // ← bodySmall(12sp)
                .foregroundColor(colors.onSurface) // ← 原 显式 onSurface
        }
    }
}

private struct ArrangementRowView: View {
    @Environment(\.localWakeUpColors) private var colors
    let row: CourseEntity

    var body: some View {
        // ← 原版本 when(row.day) 1..7 else 回落 day_short_1(非法 day 不显示键名)
        let dayNum = (1...7).contains(row.day) ? row.day : 1
        let dayLabel = L10n.t("day_short_\(dayNum)")
        let nodeLabel = row.nodeString(isShort: true)
        let weekRangeLabel = L10n.format("course_week_range", nodeLabel, row.startWeek, row.endWeek)
        return HStack(spacing: 4) {
            AndroidSettingsIcon(name: .classroom, size: 12) // ← 原 Modifier.size(12.dp)
                .foregroundColor(colors.onSurfaceVariant)
            Text("\(dayLabel) · \(weekRangeLabel)")
                .font(SettingsLayout.descriptionStyle) // ← bodySmall(12sp)
                .foregroundColor(colors.onSurfaceVariant)
        }
    }
}
