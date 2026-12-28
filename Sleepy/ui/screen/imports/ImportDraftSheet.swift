// ImportDraftSheet.swift — ← ui/screen/imports/ImportDraftSheet.kt
// 导入草稿的展示模型、添加课表页返回栏右上角的入口图标、以及点开后的底部草稿列表。
// 持久化与教务流程的实际恢复由调用方(ImportSheet/SleepyApp)负责; 本文件只管呈现与交互。
//
// 平台差异: 安卓用 Icons.Outlined/Rounded.Inventory2 + Restore + Delete(本仓矢量图标库
// AndroidMaterialIcon 未收录这三枚), 这里取语义最接近的 SF Symbol 代替
// (archivebox / arrow.counterclockwise / trash), 不影响交互与可访问性标识。

import SwiftUI

/// UI-only representation of an import draft; persistence belongs to the caller.
/// ← 原 data class ImportDraft(savedAt: String? = nil) — explicit init keeps the default.
struct ImportDraftRowModel: Identifiable, Equatable {
    let id: String
    let name: String
    let details: String
    let savedAt: String?

    init(id: String, name: String, details: String, savedAt: String? = nil) {
        self.id = id
        self.name = name
        self.details = details
        self.savedAt = savedAt
    }

    /// 草稿列表一行的映射: 名称优先用草稿里改过的课表名, 否则回退学校名。
    /// 解码失败的草稿由调用方 compactMap 跳过, 不在这里处理。
    /// ← 对齐安卓 ImportDraftEntity.toDraftItem()。
    static func from(_ entity: ImportDraftEntity, snapshot: JwImportDraftSnapshot) -> ImportDraftRowModel {
        ImportDraftRowModel(
            id: entity.id,
            name: snapshot.tableName.isEmpty ? snapshot.school.name : snapshot.tableName,
            details: L10n.format("export_course_count", snapshot.courses.count))
    }
}

/// 添加课表页返回栏右上角的草稿入口, 没有草稿时也显示(← Android ImportDraftsButton)。
/// 导入页选了「保留草稿」后, 只能从这里继续或删除, 不能当成无用代码移除。
struct ImportDraftsButton: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            Image(systemName: "archivebox")
                .font(.system(size: 20))
                .frame(width: uiStyle == .classic ? 48 : 34, height: uiStyle == .classic ? 48 : 34)
                .foregroundColor(uiStyle == .liquidGlass ? colors.onSurfaceVariant : colors.onBackground)
                .contentShape(Rectangle())
        }
        .sleepyPlatformButtonStyle(cornerRadius: 20, compact: true, shape: .circle)
        .frame(width: 48, height: 48)
        .accessibilityIdentifier("import_drafts")
        .accessibilityLabel(L10n.t("import_drafts"))
    }
}

/// 草稿列表。[onRestore] 收到要继续的草稿编号, 由调用方打开导入页;
/// [onDelete] 收到确认删除后的草稿编号。
struct ImportDraftSheet: View {
    @Environment(\.localWakeUpColors) private var colors
    let drafts: [ImportDraftRowModel]
    let onRestore: (String) -> Void
    let onDelete: (String) -> Void

    @State private var pendingDeleteId: String? = nil

    var body: some View {
        ContentFittingSheet {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.t("import_drafts"))
                    .font(SleepyTypography.titleLarge)
                    .foregroundColor(colors.onSurface)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("import_drafts_title")
                if drafts.isEmpty {
                    Text(L10n.t("import_drafts_empty"))
                        .font(SettingsLayout.itemStyle)
                        .foregroundColor(colors.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .accessibilityIdentifier("import_drafts_empty")
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(drafts.enumerated()), id: \.element.id) { index, draft in
                            ImportDraftRow(
                                draft: draft, index: index,
                                onRestore: { onRestore(draft.id) },
                                onDelete: { pendingDeleteId = draft.id })
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.bottom, 24)
        }
        .background(colors.surfaceContainerLow)
        .centeredDialog(isPresented: Binding(
            get: { pendingDeleteId != nil },
            set: { if !$0 { pendingDeleteId = nil } }
        )) {
            if let draft = drafts.first(where: { $0.id == pendingDeleteId }) {
                deleteConfirmDialog(draft)
            }
        }
    }

    private func deleteConfirmDialog(_ draft: ImportDraftRowModel) -> some View {
        CenteredPickerDialog(
            title: L10n.t("import_draft_delete"),
            onDismiss: { pendingDeleteId = nil },
            footer: AnyView(
                DialogActionButtons(
                    confirmText: L10n.t("delete"),
                    onConfirm: {
                        pendingDeleteId = nil
                        onDelete(draft.id)
                    },
                    dismissText: L10n.t("cancel"),
                    onDismiss: { pendingDeleteId = nil },
                    destructive: true,
                    confirmIdentifier: "import_draft_delete_confirm",
                    dismissIdentifier: "import_draft_delete_cancel")
            )
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.name)
                Text(draft.savedAt ?? draft.details)
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
        }
    }
}

private struct ImportDraftRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let draft: ImportDraftRowModel
    let index: Int
    let onRestore: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                Text(draft.name)
                    .font(SettingsLayout.itemStyle)
                    .foregroundColor(colors.onSurface)
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text(draft.savedAt ?? draft.details)
                    .font(SettingsLayout.descriptionStyle)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onRestore)
            .padding(.leading, 16)
            .padding(.vertical, 4)
            rowAction(systemName: "arrow.counterclockwise", label: L10n.t("import_draft_restore"),
                      identifier: "import_draft_restore#\(index)", action: onRestore)
            rowAction(systemName: "trash", label: L10n.t("import_draft_delete"),
                      identifier: "import_draft_delete#\(index)", action: onDelete)
        }
        .padding(.trailing, 8)
        .padding(.vertical, 4)
    }

    private func rowAction(systemName: String, label: String, identifier: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18))
                .foregroundColor(colors.onSurfaceVariant)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(label)
    }
}
