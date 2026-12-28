// AppearanceNavigationRow.swift — ← ui/screen/mine/AppearanceNavigationRow.kt
// 外观页二级入口行(节次表头/课表显示等), 单行纯标题 + 右侧 chevron。
// 视觉对齐 M3 ListItem: surfaceContainer 底, 12dp 圆角, 16dp 内外边距。
//
// 调用方现状: 组件本体与 原版本 1:1; iOS AppearanceScreen Section④「节次表头」入口
// 已落地(AppearanceScreen.swift 分组④ ← AppearanceScreen.kt:213-222), AppearanceScreen
// 已带 onOpenPeriodHeaderSettings 参数(默认 no-op)。剩余接线均在共享文件(SleepyApp /
// SleepyRoutes / SleepyNavHost / SleepyNavigator): 在 SleepyApp 的 PresentOverlay .theme
// 分支给 AppearanceScreen 传 onOpenPeriodHeaderSettings = { root.overlayScreen =
// .periodHeaderSettings } 并分发该屏(需新增 OverlayScreen/PresentOverlay 承接),
// SleepyRoutes/SleepyNavHost 放行该路由 — 完整清单见交付 needs_shared_wiring。

import SwiftUI

struct AppearanceNavigationRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.sleepyUIStyle) private var uiStyle
    let title: String
    let onClick: () -> Void

    var body: some View {
        // ← v1.1.0 glasmio 分支: SettingsGroupedList + SettingsListRow(showTopSeparator=false);
        //   classic 保持既有 M3 ListItem 形态(16sp/chevron 24/padding 16/medium 圆角)。
        if uiStyle == .liquidGlass {
            SettingsGroupedList {
                SettingsListRow(title: title, showTopSeparator: false, onClick: onClick)
            }
        } else {
            Button(action: onClick) {
                HStack(spacing: SettingsLayout.controlGap) {
                    Text(title)
                        .font(SettingsLayout.itemStyle)    // 行标题 14 常规
                        .foregroundColor(colors.onSurface)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    AndroidMaterialIcon(name: .chevronRight, size: 24)
                        .foregroundColor(colors.onSurfaceVariant)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: SettingsLayout.minRowHeight)
            }
            .buttonStyle(SleepyButtonStyle())
            .frame(maxWidth: .infinity)
            .background(colors.surfaceContainer)
            .cornerRadius(SleepyShapes.medium)
        }
    }
}
