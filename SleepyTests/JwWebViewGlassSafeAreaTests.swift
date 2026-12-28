// JwWebViewGlassSafeAreaTests.swift — 回归锁：教务网页顶部不得绘入状态栏安全区。
//
// 背景：安卓 43e56822c 修复了玻璃主题下教务网页从屏幕最顶端开始绘制、网页自己的
// 顶部菜单落在系统状态栏内点不到的问题（取样层与网页下移到状态栏下沿）。
//
// 读本端 JwWebViewLoginScreen.swift 的 body/webArea 后确认：classic 分支
// （topBar + webArea + captureBar 的 VStack）与 liquidGlass 分支（webArea 叠
// glassFloatingTopBar/glassFloatingCaptureBar 的 ZStack）均未对 webArea 或其内部
// JwWebView 调用 ignoresSafeArea()；SwiftUI 默认布局规则下未显式忽略安全区的内容
// 本就停在安全区（状态栏）以下。即本端大概率不复现安卓那个缺陷，因此这里只补一个
// 直接挂载生产视图的回归测试锁定这条不变量，不改动布局代码——如果以后有人往
// webArea/JwWebView 的 modifier 链上加 ignoresSafeArea()，这个测试会先变红。
//
// school.url 用 "about:blank"：JwWebView 对非空 url 直接加载它，不发真实网络请求。

import XCTest
import SwiftUI
import WebKit
@testable import Sleepy

final class JwWebViewGlassSafeAreaTests: XCTestCase {

    private let school = JwSchoolInfo(sortKey: "T", name: "SafeAreaRegressionTestSchool",
        url: "about:blank", type: nil, status: JwSchoolInfo.STATUS_SUPPORTED)

    @MainActor
    private func hostedScreen(style: SleepyUIStyle) throws -> (window: UIWindow, controller: UIViewController) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let bounds = scene.screen.bounds
        let content = JwWebViewLoginScreen(school: school, onHtmlCaptured: { _, _, _, _ in }, onDismiss: {})
            .environment(\.sleepyUIStyle, style)
        let controller = UIHostingController(rootView: content)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.frame = bounds
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        controller.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        return (window, controller)
    }

    @MainActor
    private func descendants<T: UIView>(_ view: UIView) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants($0) }
    }

    @MainActor
    private func assertWebViewStaysBelowStatusBar(_ style: SleepyUIStyle) throws {
        let (window, controller) = try hostedScreen(style: style)
        defer { window.isHidden = true }
        let webViews: [WKWebView] = descendants(controller.view)
        let webView = try XCTUnwrap(webViews.first, "\(style): 登录页应挂载出 WKWebView")
        let frameInWindow = webView.convert(webView.bounds, to: window)
        let topInset = window.safeAreaInsets.top
        XCTAssertGreaterThan(topInset, 0, "测试机型应有状态栏安全区，否则本断言没有意义")
        XCTAssertGreaterThanOrEqual(frameInWindow.minY, topInset - 0.5,
            "\(style): WKWebView 顶边 y=\(frameInWindow.minY) 不应绘入状态栏安全区（安全区下沿 y=\(topInset)）")
    }

    @MainActor
    func testClassicThemeWebViewStaysBelowStatusBar() throws {
        try assertWebViewStaysBelowStatusBar(.classic)
    }

    @MainActor
    func testLiquidGlassThemeWebViewStaysBelowStatusBar() throws {
        try assertWebViewStaysBelowStatusBar(.liquidGlass)
    }
}
