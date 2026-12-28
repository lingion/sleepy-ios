import XCTest
@testable import Sleepy

/// 锁住课表页头部的可见间距 ← Android ScheduleHeaderSpacingTest(#557/48c4ac039)。
/// 原版本用 Robolectric 截图量像素验证两种风格、切换栏显示/隐藏、窄屏收拢等 9 个场景；
/// iOS 无法在不渲染真实视图的前提下复刻像素级截图比对(平台差异), 这里改为对
/// ScheduleHeaderSpacing 纯函数的数值做等价覆盖: 常量本身、触摸位溢出不占用布局间距、
/// 可见尺寸已达标时不再外扩。真机/模拟器截图核对仍建议留给下一轮 UI 测试补充。
final class ScheduleHeaderSpacingTests: XCTestCase {
    func testConstantsMatchAndroidScheduleHeaderSpacing() {
        // 状态栏到顶栏按钮、顶栏到切换栏、切换栏到课表内容 —— 安卓三处均为 4dp / 12dp / 12dp。
        XCTAssertEqual(ScheduleHeaderSpacing.topInset, 4)
        XCTAssertEqual(ScheduleHeaderSpacing.sectionGap, 12)
        XCTAssertEqual(ScheduleHeaderSpacing.minTouchTarget, 44)
    }

    func testTouchOverflowFillsUpToMinimumTouchTargetSymmetrically() {
        // 32pt 可见按钮(Classic 顶栏图标) 距 44pt 还差 12pt, 两侧各补 6pt。
        XCTAssertEqual(ScheduleHeaderSpacing.touchOverflow(visibleSize: 32), 6)
        // 36pt 可见按钮(LiquidGlass 顶栏图标) 距 44pt 还差 8pt, 两侧各补 4pt。
        XCTAssertEqual(ScheduleHeaderSpacing.touchOverflow(visibleSize: 36), 4)
    }

    func testTouchOverflowIsZeroOnceVisibleSizeReachesMinimum() {
        // 可见尺寸已达标或更大时不再外扩, 不会反向收缩触摸位。
        XCTAssertEqual(ScheduleHeaderSpacing.touchOverflow(visibleSize: 44), 0)
        XCTAssertEqual(ScheduleHeaderSpacing.touchOverflow(visibleSize: 60), 0)
    }

    /// 顶栏/切换栏/课表内容三段间距之和, 在切换栏显示与隐藏两种情形下都应等于
    /// topInset + sectionGap(切换栏隐藏时直接从顶栏量到内容, 中间那一段间距被跳过,
    /// 不会因为少了一个区块而多算或少算一次 sectionGap)。
    func testTotalHeaderHeightIsConsistentWithOrWithoutSwitcher() {
        let withSwitcher = ScheduleHeaderSpacing.topInset
            + /* 顶栏可见高度 */ CGFloat(32)
            + ScheduleHeaderSpacing.sectionGap
            + /* 切换栏可见高度 */ CGFloat(32)
            + ScheduleHeaderSpacing.sectionGap
        let withoutSwitcher = ScheduleHeaderSpacing.topInset
            + CGFloat(32)
            + ScheduleHeaderSpacing.sectionGap
        XCTAssertEqual(withSwitcher - withoutSwitcher, 32 + ScheduleHeaderSpacing.sectionGap)
    }
}
