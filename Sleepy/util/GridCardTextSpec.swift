// GridCardTextSpec.swift — ← util/GridCardTextSpec.kt 逐行翻译 (GPL-3.0)
// 网格卡片两段文字(课程名 / 副信息)的外观设置: 字号、行数、位置。

import Foundation

/// 网格卡片里一段文字的外观。
///
/// - scale: 字号系数, 叠加在网格整体缩放之上
/// - maxLines: 最多显示几行, 超出以省略号收尾
/// - x: 水平位置, 0 = 贴左, 0.5 = 居中, 1 = 贴右
/// - y: 垂直位置, 0 = 贴顶, 0.5 = 居中, 1 = 贴底
struct GridTextSpec: Equatable {
    var scale: CGFloat
    var maxLines: Int
    var x: CGFloat
    var y: CGFloat
}

/// 网格卡片两段文字的外观: 课程名与副信息(教室或教师)。默认值即改动前的固定样式。
struct GridCardTextSpec: Equatable {
    var name: GridTextSpec = GridTextSpec(scale: 1, maxLines: 6, x: 0.5, y: 0.5)
    var sub: GridTextSpec = GridTextSpec(scale: 1, maxLines: 2, x: 0.5, y: 1)
}
