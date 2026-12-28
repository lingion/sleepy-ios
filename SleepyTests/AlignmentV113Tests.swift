// AlignmentV113Tests.swift — 安卓 v1.1.0→v1.1.3 全量用户可感知改动对齐契约总表。
// 手法沿用 AlignmentV110SmallTests: #filePath 相对定位工程内源文件, 源文件缺失(真机宿主)
// 时 XCTSkip; 本地无法编译运行 UI, 断言落在"源码里是否存在该行为的具体写法"这一层。
// 条目编号对应 docs/parity/android-v1.1.3.md 的安卓 PR 号。按 PR 拆到专题文件:
// AlignmentV113NavDockTests(#536/#535)。本文件收 #544 及后续条目。

import XCTest
@testable import Sleepy

final class AlignmentV113Tests: XCTestCase {

    private var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SleepyTests/
            .deletingLastPathComponent()   // 工程根
    }

    private func sourceText(_ relativePath: String) throws -> String {
        let url = projectRoot.appendingPathComponent(relativePath)
        guard (try? String(contentsOf: url, encoding: .utf8)) != nil else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 契约测试需在模拟器/主机构建运行: \(url.path)")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    // ==== #544 底栏按住动效: 课表逐格缩放 / 今日弧线往返 / 我的头部轻晃 ====

    func testDockIconsAnimateContinuouslyWhileHeldNotOnlyGear() throws {
        let source = try sourceText("Sleepy/ui/component/AnimatedNavigationIcon.swift")
        XCTAssertTrue(source.contains("guard id == \"schedule\" || id == \"today\" || id == \"mine\" else { return }"),
                      "#544: 课表/今日/我的三个图标也要接入按住连续动效, 不再只有齿轮(manage)响应")
        XCTAssertTrue(source.contains("case loopingSchedule(loopStart: CFTimeInterval)")
                      && source.contains("case loopingWobble(loopStart: CFTimeInterval)"),
                      "按住动效需要课表(格子序号循环)和今日/我的(往复位移循环)两套独立相位")
        XCTAssertTrue(source.contains("6 * (tp / pressLoopPeriod)"),
                      "课表按住幅度须在 0..6 间线性往复(对应 kt pressMotion.animateTo(6f, infiniteRepeatable(tween(1200, Linear))))")
        XCTAssertTrue(source.contains("pressRepressSettleDuration: Double = 0.06")
                      && source.contains("pressScheduleReleaseDuration: Double = 0.10")
                      && source.contains("pressOtherReleaseDuration: Double = 0.12"),
                      "复按先收到最近静止位 60ms, 课表松手收尾 100ms, 其余图标松手收尾 120ms, 需与安卓 kt 常量一致")
    }

    func testScheduleIconCellsScaleInReadingOrderWhilePressed() throws {
        let source = try sourceText("Sleepy/ui/component/AnimatedNavigationIcon.swift")
        XCTAssertTrue(source.contains("let progress = press - CGFloat(index)")
                      && source.contains("return (1 + 0.75 * sin(progress * .pi), 1)"),
                      "课表六格按阅读顺序(index 0..5)依次放大再缩小, 幅度公式须与安卓 calStaggeredDot 按住分支 1:1")
    }

    func testTodayIconArcsAndMineIconWobblesWhilePressed() throws {
        let source = try sourceText("Sleepy/ui/component/AnimatedNavigationIcon.swift")
        XCTAssertTrue(source.contains("let todayArc = pulse <= 0 ? spin * spin : 0")
                      && source.contains(".offset(x: 5 * todayArc * unit, y: -4 * todayArc * (1 - todayArc) * unit)"),
                      "今日方块按住时须沿 x=press², (5x, -4x(1-x)) 的小弧线往返, 与安卓 todayCenterSquareMotion 按住分支 1:1")
        XCTAssertTrue(source.contains("let pressWobble = pulse <= 0 ? spin : 0")
                      && source.contains("18 * wave + 14 * pressWobble")
                      && source.contains("1.2 * wave + 1.3 * pressWobble"),
                      "我的头像按住时须左右轻晃 rotationZ=14·press、x=1.3·press, 与安卓 personHeadMotion 按住分支 1:1")
    }

}
