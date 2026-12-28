// AlignmentV113NavDockTests.swift — 安卓 #536(悬浮导航加厚 70pt + 设置页分隔线)、
// #535(开关纵向滑动让位)对齐契约。手法沿用 AlignmentV110SmallTests。
// 条目编号对应 docs/parity/android-v1.1.3.md。

import XCTest
@testable import Sleepy

final class AlignmentV113NavDockTests: XCTestCase {

    private var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func sourceText(_ relativePath: String) throws -> String {
        let url = projectRoot.appendingPathComponent(relativePath)
        guard (try? String(contentsOf: url, encoding: .utf8)) != nil else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 契约测试需在模拟器/主机构建运行: \(url.path)")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    // ==== #536 悬浮导航加厚 70pt + 设置页多余分隔线 ====

    func testFloatingDockCapsuleThickenedTo70WithCenteredThumb() throws {
        let source = try sourceText("Sleepy/ui/component/PillNavigationBar.swift")
        XCTAssertTrue(source.contains("static let capsuleHeight: CGFloat = 70"),
                      "胶囊本体高需随安卓 #536 统一加厚到 70pt")
        XCTAssertTrue(source.contains("static let thumbHeight: CGFloat = 56"),
                      "thumb 高需跟随 capsuleHeight 64→70 同步调整为 56pt, 维持座位内容居中")
        XCTAssertTrue(source.contains("static let thumbYOffset: CGFloat = 7"),
                      "thumb y 偏移需同步调整为 7pt (70pt 胶囊垂直居中 56pt thumb)")
    }

    func testWidgetGlobalAppearanceCardHasNoRedundantDividerAboveSeparatorRow() throws {
        let source = try sourceText("Sleepy/ui/screen/mine/WidgetSettingsScreen.swift")
        XCTAssertFalse(source.contains("if style == .classic {\n                            SettingsRowDivider()\n                        }"),
                       "安卓 #536 去掉了小组件外观卡里 colorless 行与 separator 行之间的多余分隔线, iOS 不应再画")
    }

    // ==== #535 开关纵向滑动让位 — 核对: iOS 从未复刻该手势抢占缺陷 ====

    func testSwitchStyleNeverWrapsSystemSwitchInCustomDragGesture() throws {
        let source = try sourceText("Sleepy/ui/component/SleepyControls.swift")
        XCTAssertTrue(source.contains(".toggleStyle(.switch)"),
                      "液态玻璃开关必须直接用系统 Toggle(.switch) 样式 — 它天然把纵向滑动让给祖先 ScrollView, " +
                      "不会像安卓修复前的 GlassSwitch 那样抢占整段手势 (#535 的缺陷在 iOS 架构上不存在)")
        XCTAssertFalse(source.contains("DragGesture") && source.contains("struct SleepyToggleStyle"),
                       "经典开关是纯点按 Button, 不应给 SleepyToggleStyle/ClassicSleepyToggleButtonStyle 加自定义 DragGesture")
    }

    // ==== 导出页分享/日历分组分隔线仅玻璃样式保留(本轮补齐 #574 遗留的导出页分隔线差异) ====

    func testExportScreenSharingAndCalendarGroupDividersAreGlassOnly() throws {
        let source = try sourceText("Sleepy/ui/screen/mine/ExportScreen.swift")
        // 对齐安卓 ExportScreen.kt 的 ExportItem(约 551-595 行): 经典 Material 分支完全不画分隔线
        // (行间只靠纵向 12dp 内距分隔), 只有玻璃(Glasmio)分支靠 SettingsPreferenceEntry 的内置顶分隔线。
        XCTAssertEqual(source.components(separatedBy: "if style == .liquidGlass {").count - 1, 5,
                       "网页链接/原生文件/分享文本/JSON 间三条 + 日历导入/ICS/小爱间两条, 共 5 处分隔线必须只在液态玻璃样式下画")
        XCTAssertEqual(source.components(separatedBy: "SettingsRowDivider()").count - 1, 6,
                       "5 处样式分支分隔线 + 作息表原生→JSON 既有的无条件分隔线, 一共 6 处调用")
        XCTAssertTrue(source.contains("@Environment(\\.sleepyUIStyle) private var style"),
                      "需要接入 sleepyUIStyle 才能判断经典/玻璃两态")
    }

}
