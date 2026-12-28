import Foundation

/// 课表页头部各区块之间的竖直间距 ← Android ScheduleHeaderSpacing(ScheduleScreen.kt/
/// ScheduleToolbarLayout.kt, #557/48c4ac039)。两种界面风格(Classic/LiquidGlass)
/// 共用同一套数值, 不随切换栏(周视图/网格 Tab)显示与否改变:
///   安全区(状态栏) → 顶栏可见控件:  topInset
///   顶栏 → 切换栏 / 顶栏(隐藏切换栏时) → 课表内容 / 切换栏 → 课表内容:  sectionGap
/// 这些数值只描述"可见边缘"之间的距离 —— 控件自身比可见尺寸更大的触摸位(不足
/// minTouchTarget 时向外补的那部分)不计入, 允许溢出到相邻留白, 不占用布局间距
/// (对应 原版本 commit 原文"顶栏行高只按可见控件计算, 触摸位居中并溢出到相邻留白")。
enum ScheduleHeaderSpacing {
    /// 安全区(状态栏)到顶栏可见控件顶部的间距。
    static let topInset: CGFloat = 4
    /// 顶栏、切换栏、课表内容互相之间的间距, 两种界面风格共用、不随切换栏显示与否改变。
    static let sectionGap: CGFloat = 12
    /// iOS 人机界面指南建议的最小可点击尺寸; 顶栏按钮可见尺寸小于它时, 触摸位
    /// 向外溢出补足, 不改变可见间距的计算。
    static let minTouchTarget: CGFloat = 44

    /// 控件可见尺寸小于 `minTouchTarget` 时, 每侧应向外扩出的触摸位半径
    /// (配合 `.contentShape(Rectangle().inset(by: -touchOverflow(...)))` 使用;
    /// `inset` 恒为偶数距离的一半, 两侧对称扩出, 不改变控件自身的布局尺寸)。
    static func touchOverflow(visibleSize: CGFloat) -> CGFloat {
        max(0, minTouchTarget - visibleSize) / 2
    }
}
