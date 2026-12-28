// ExternalImportTarget.swift — ← ui/screen/imports/ImportSheet.kt externalAppendTarget
// (第 2132 行起) / ExternalImportTargetDialog (第 2140 行起), GPL-3.0。
//
// 从其他应用分享或打开课表文件进来时(与应用内「从文件导入」按钮不同, 那条路径
// 不弹这个选择, 直接沿用打开这个导入页时的目标): 已有课表就先问新建还是追加到
// 已有课表, 一张课表都没有就跳过这个选择直接新建。

import Foundation
import SwiftUI

/// 「追加到已有课表」的候选目标 —— 对齐安卓 externalAppendTarget:
/// 1) 首页当前正在看的课表(shownTableId, 实时, 优先);
/// 2) 没有 1) 时退回上次保存的选择(savedTableId);
/// 3) 以上两个 id 指向的课表都不存在(例如已删除)时, 退到默认课表;
/// 4) 一张课表都没有(默认课表也找不到)时返回 nil —— 调用方据此跳过选择直接新建。
///
/// 纯函数: 只看传入的课表列表和两个 id, 不读仓库、不碰 UI 状态, 可直接单测。
func externalAppendTarget(tables: [TimeTableEntity], shownTableId: Int64?, savedTableId: Int64?) -> TimeTableEntity? {
    if let shownTableId, let table = tables.first(where: { $0.id == shownTableId }) { return table }
    if let savedTableId, let table = tables.first(where: { $0.id == savedTableId }) { return table }
    return tables.first(where: \.isDefault)
}

/// 「导入到哪张课表」三选一: 新建 / 追加到 tableName / 取消。
/// 对齐安卓 ExternalImportTargetDialog —— 按钮语义: 确认键=新建(create_table_title,
/// 和应用内「创建新课表」同一句文案, 不重复定义), 第三键=追加(import_external_append),
/// 取消键=cancel, 三者共用全 app 弹窗动作行组件 DialogActionButtons。
struct ExternalImportTargetDialog: View {
    @Environment(\.localWakeUpColors) private var colors
    let tableName: String
    let onNewTable: () -> Void
    let onAppend: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        CenteredPickerDialog(title: L10n.format("import_external_title"), titleIdentifier: "import_external_title",
                             maxContentHeight: 160, onDismiss: onDismiss,
                             footer: AnyView(DialogActionButtons(
                                confirmText: L10n.format("create_table_title"),
                                onConfirm: onNewTable,
                                dismissText: L10n.format("cancel"),
                                onDismiss: onDismiss,
                                thirdText: L10n.format("import_external_append"),
                                onThird: onAppend,
                                confirmIdentifier: "import_external_confirm",
                                dismissIdentifier: "import_external_dismiss",
                                thirdIdentifier: "import_external_third"))) {
            Text(L10n.format("import_external_body", tableName))
                .font(SettingsLayout.itemStyle)
                .foregroundColor(colors.onSurfaceVariant)
                .accessibilityIdentifier("import_external_body")
        }
    }
}
