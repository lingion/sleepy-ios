// DialogActionButtons.swift — ← ui/component/DialogActionButtons.kt
// [intentional custom] 官方弹窗的 textButton 槽 = 裸文字按钮; 用户 2026-09-16
// 明确「裸 TextButton 无背景看不出可点」→ 色块按钮 + 宽度自适应换行是 Sleepy 领域需求,
// 官方无等价组合件, 保留薄层。内部消费官方 Button, 全部官方 token。
//
// 弹窗动作按钮行 — 全 app 弹窗 confirm/dismiss/third 唯一入口。
//
// 视觉 = 与全屏按钮同语言 (SleepyTheme.Buttons 高度/圆角): 确认键 primary 色块,
// 取消/第三键 secondaryContainer 色块; 危险确认传 destructive=true 确认键变
// errorContainer; 第三键破坏性传 thirdDestructive=true 第三键变 errorContainer
// (教务导入退出确认: 继续/留草稿=secondary, 退出并删除草稿=error)。
//
// 布局自适应 (2026-09-16 用户第二轮: "文字完整 > 一排"): 先按可用宽度估行内总需求
// (DialogButtonsLayoutPolicy), 放得下 → 一行按必需宽比例分权重; 放不下 → 整组降级
// 竖排全宽按钮, 任何情况下不截断文字。
// 2026-09-18 用户: "一行能搞定的就一行" — 横排等分会把长标签键压到必需宽以下 →
// Text 自动换行。权重必须按各键必需宽比例分配, 短键(「知道了」)少占,
// 长键(「导出排查全量包」)多占, 每键 ≥ 必需宽。
//
// 可用宽度 = 容器实际宽度 (↔ 原版本 BoxWithConstraints maxWidth.value; iOS 以
// GeometryReader 测量, 首帧未测得前按屏幕宽 - 弹窗左右 padding(24×2) 估计兜底),
// 因此也可独立用于 BottomSheet 等非 AlertDialog 容器。

import SwiftUI

struct DialogActionButtons: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style
    let confirmText: String
    let onConfirm: () -> Void
    var dismissText: String? = nil
    var onDismiss: () -> Void = {}
    var thirdText: String? = nil
    var onThird: () -> Void = {}
    var destructive: Bool = false
    var thirdDestructive: Bool = false
    var confirmEnabled: Bool = true
    var thirdEnabled: Bool = true
    // XCUITest 锚点 (G5): 调用方可给确认/取消键挂 identifier
    // (提醒页 reminder_time_confirm / reminder_time_cancel)。默认 nil = 其他调用方零变化。
    var confirmIdentifier: String? = nil
    var dismissIdentifier: String? = nil
    // 第三键(third)此前没有专门的锚点, 只有确认/取消两键能挂 identifier —— 三选一弹窗
    // (如 ExternalImportTargetDialog 的「新建/追加/取消」)需要能单独点到中间那颗第三键。
    // 默认 nil = 其他调用方零变化, 同 confirmIdentifier/dismissIdentifier 的既有约定。
    var thirdIdentifier: String? = nil

    @State private var measuredWidth: CGFloat = 0

    var body: some View {
        // 可用宽度 = 容器实际宽度; 仅首帧测得前用屏幕宽 - 弹窗左右 padding(24×2) 估计兜底
        let availableWidth = measuredWidth > 0 ? measuredWidth : UIScreen.main.bounds.width - 48
        // 顺序 = 取消 → 第三 → 确认(动作在末位), 与 原 labels 一致
        let labels = [dismissText, thirdText, confirmText].compactMap { $0 }
        let horizontal = DialogActionsLayoutPolicyBridge.fit(labels: labels, availableWidthDp: availableWidth)
        // 横排按各键必需宽比例分配权重(每键 ≥ 必需宽), 不等分
        let weights = DialogButtonsLayoutPolicy.normalizedWeights(
            labels: labels,
            fontDpPerChar: DialogActionsLayoutPolicyBridge.LABEL_LARGE_FONT_DP_PER_CJK_CHAR)
        let gap = DialogButtonsLayoutPolicy.ROW_GAP_DP
        // 权重作用于扣除键间距后的剩余宽 (↔ Compose Row.weight 对剩余空间分配)
        let remainingWidth = horizontal
            ? max(availableWidth - gap * CGFloat(max(labels.count - 1, 0)), 0)
            : availableWidth
        // labels 顺序恒为 [取消?, 第三?, 确认], 索引直取
        let dismissWeight = dismissText != nil ? weights.first ?? 1 : 0
        let thirdWeight = thirdText != nil ? weights[weights.count - 2] : 0
        let confirmWeight = weights.last ?? 1

        Group {
            if horizontal {
                SleepyNativeGlassGroup(spacing: gap) {
                    HStack(spacing: gap) {
                    if let dismissText = dismissText {
                        blockButton(text: dismissText, onClick: onDismiss,
                                    container: colors.secondaryContainer,
                                    content: colors.onSecondaryContainer,
                                    enabled: true,
                                    width: remainingWidth * dismissWeight,
                                    identifier: dismissIdentifier)
                    }
                    if let thirdText = thirdText {
                        blockButton(text: thirdText, onClick: onThird,
                                    container: thirdDestructive ? colors.errorContainer : colors.secondaryContainer,
                                    content: thirdDestructive ? colors.onErrorContainer : colors.onSecondaryContainer,
                                    enabled: thirdEnabled,
                                    width: remainingWidth * thirdWeight,
                                    identifier: thirdIdentifier)
                    }
                    blockButton(text: confirmText, onClick: onConfirm,
                                container: destructive ? colors.errorContainer : colors.primary,
                                content: destructive ? colors.onErrorContainer : colors.onPrimary,
                                enabled: confirmEnabled,
                                width: remainingWidth * confirmWeight,
                                identifier: confirmIdentifier)
                    }
                }
            } else {
                // 竖排降级: 全宽按钮上下堆叠, 文字必然完整。顺序 = 取消 → 第三 → 确认(动作在末位)。
                SleepyNativeGlassGroup(spacing: gap) {
                    VStack(spacing: gap) {
                    if let dismissText = dismissText {
                        blockButton(text: dismissText, onClick: onDismiss,
                                    container: colors.secondaryContainer,
                                    content: colors.onSecondaryContainer,
                                    enabled: true,
                                    width: nil,
                                    identifier: dismissIdentifier)
                    }
                    if let thirdText = thirdText {
                        blockButton(text: thirdText, onClick: onThird,
                                    container: thirdDestructive ? colors.errorContainer : colors.secondaryContainer,
                                    content: thirdDestructive ? colors.onErrorContainer : colors.onSecondaryContainer,
                                    enabled: thirdEnabled,
                                    width: nil,
                                    identifier: thirdIdentifier)
                    }
                    blockButton(text: confirmText, onClick: onConfirm,
                                container: destructive ? colors.errorContainer : colors.primary,
                                content: destructive ? colors.onErrorContainer : colors.onPrimary,
                                enabled: confirmEnabled,
                                width: nil,
                                identifier: confirmIdentifier)
                    }
                }
            }
        }
        // ↔ 原版本 BoxWithConstraints(modifier.fillMaxWidth()): 先填满容器给出的宽度,
        // 再经 background 测得自身 = 容器实际宽度(非贪心时测到的是键总宽, 不收敛)
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { updateWidth(geo.size.width) }
                    .onChange(of: geo.size.width, perform: updateWidth)
            }
        )
    }

    private func updateWidth(_ width: CGFloat) {
        guard width.isFinite, width > 0, abs(width - measuredWidth) > 0.5 else { return }
        measuredWidth = width
    }

    // 2026-09-18 用户: 文字必须完整展示 — 横排按必需宽比例分配(每键 ≥ 文字宽),
    // 竖排全宽更装得下, 两者都不截断。width=nil → 全宽 (fillMaxWidth)。
    // identifier: 调用方传的 XCUITest 锚点, nil = 不挂(其他调用方零变化)。
    @ViewBuilder
    private func blockButton(text: String, onClick: @escaping () -> Void,
                             container: Color, content: Color,
                             enabled: Bool, width: CGFloat?,
                             identifier: String? = nil) -> some View {
        Button(action: onClick) {
            Text(text)
                .font(SleepyTypography.labelLarge)
                .foregroundColor(content)
                .lineLimit(1)
                .frame(minWidth: style == .liquidGlass ? nil : width,
                       maxWidth: style == .liquidGlass ? .infinity : width ?? .infinity,
                       minHeight: style == .liquidGlass ? nil : 48,
                       maxHeight: style == .liquidGlass ? nil : 48)   // 48 ← SleepyTheme.Buttons.regularHeight
                .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: container, prominent: true)
        }
        .sleepyPlatformButtonStyle(prominent: true, cornerRadius: SleepyShapes.large)
        .frame(minWidth: width, maxWidth: width ?? .infinity,
               minHeight: style == .liquidGlass ? 48 : nil)
        .tint(container)
        .disabled(!enabled)
        .opacity(enabled ? 1 : SleepyTheme.Alpha.disabled)
        .modifier(OptionalBlockButtonId(id: identifier))
    }
}

// identifier=nil 时不挂 accessibilityIdentifier(避免空锚点), 其他调用方行为不变。
private struct OptionalBlockButtonId: ViewModifier {
    let id: String?
    @ViewBuilder
    func body(content: Content) -> some View {
        if let id = id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

/// 底部提示条: 停留时长和圆角全应用一致。duration 传 nil 表示进度类提示, 不自动消失。
struct SleepySnackbar: View {
    let message: String
    var duration: Double? = 4
    var onExpire: () -> Void = {}

    @Environment(\.localWakeUpColors) private var colors

    var body: some View {
        Text(message)
            .font(.system(size: 14))
            .foregroundColor(colors.onSurface)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(colors.surfaceContainerHighest)
            .cornerRadius(SleepyShapes.small)
            // 提示条是纯视觉浮层, 读屏需要单独播报; 稍等片刻避免被刚点击按钮的朗读打断。
            .task(id: message) {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled else { return }
                UIAccessibility.post(notification: .announcement, argument: message)
            }
            .task(id: message) {
                guard let duration else { return }
                try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation { onExpire() }
            }
    }
}

extension View {
    /// 页面底部提示条的统一挂载: 位置、转场与停留时长一致。restartToken 变化时重新计时(同文案重复提示)。
    func sleepySnackbar(_ message: Binding<String?>, identifier: String, restartToken: Int = 0,
                        duration: Double = 4, bottomPadding: CGFloat = 16) -> some View {
        modifier(SleepySnackbarOverlay(message: message, identifier: identifier, restartToken: restartToken,
                                       duration: duration, bottomPadding: bottomPadding))
    }
}

private struct SleepySnackbarOverlay: ViewModifier {
    @Binding var message: String?
    let identifier: String
    let restartToken: Int
    let duration: Double
    let bottomPadding: CGFloat

    /// 一级页要让开悬浮底栏; 下级页该值为 0。
    @Environment(\.localNavExtraBottomPadding) private var navExtra

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let msg = message {
                SleepySnackbar(message: msg, duration: duration) { message = nil }
                    .accessibilityIdentifier(identifier)
                    .id(restartToken)
                    .padding(.horizontal, 16)
                    .padding(.bottom, bottomPadding + navExtra)
                    .transition(.opacity)
            }
        }
    }
}

/// 页面级状态卡: 空、失败等状态共用的图标、标题、说明与可选操作按钮。
struct SleepyStateCard<Actions: View>: View {
    var icon: AndroidSettingsIcon.Name? = nil
    let title: String
    var message: String? = nil
    @ViewBuilder var actions: () -> Actions

    @Environment(\.localWakeUpColors) private var colors

    var body: some View {
        VStack(spacing: 12) {
            if let icon {
                AndroidSettingsIcon(name: icon, size: 48)
                    .foregroundColor(colors.onSurfaceVariant)
                    .accessibilityHidden(true)
            }
            Text(title)
                .sleepyScaledFont(16, weight: .medium, relativeTo: .body)
                .foregroundColor(colors.onSurface)
            if let message {
                Text(message)
                    .sleepyScaledFont(14, relativeTo: .body)
                    .foregroundColor(colors.onSurfaceVariant)
            }
            actions()
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(colors.surfaceContainer)
        .cornerRadius(SleepyShapes.large)
    }
}

extension SleepyStateCard where Actions == EmptyView {
    init(icon: AndroidSettingsIcon.Name? = nil, title: String, message: String? = nil) {
        self.init(icon: icon, title: title, message: message) { EmptyView() }
    }
}

/// 页面内的整宽色块按钮, 与添加课程页的保存按钮同款。secondary 用于取消等次级操作。
struct SleepyBlockActionButton: View {
    let title: String
    var secondary = false
    var enabled = true
    let action: () -> Void

    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var style

    var body: some View {
        let container = secondary ? colors.secondaryContainer : colors.primary
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(secondary ? colors.onSecondaryContainer : colors.onPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: style == .liquidGlass ? nil : 48)
                .sleepyControlSurface(cornerRadius: SleepyShapes.large, tint: container, prominent: !secondary)
        }
        .sleepyPlatformButtonStyle(prominent: !secondary, cornerRadius: SleepyShapes.large)
        .frame(maxWidth: .infinity, minHeight: style == .liquidGlass ? 48 : nil)
        .tint(container)
        .disabled(!enabled)
        .opacity(enabled ? 1 : SleepyTheme.Alpha.disabled)
    }
}
