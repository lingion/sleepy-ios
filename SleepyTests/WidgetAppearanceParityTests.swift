// WidgetAppearanceParityTests.swift — v1.1.0 #510 + #533 外观契约锁
// Core 纯逻辑逐条对齐安卓 TodayWidgetAppearanceCore; Store 与 WidgetBindingStore
// 并存互不影响 (升级安全锚); 作用域/alpha 公式/配色派生语义锁。
import XCTest
import SwiftUI
import UIKit
@testable import Sleepy

final class WidgetAppearanceParityTests: XCTestCase {
    private let kind = "appearance-parity-test"
    private var previousAppearance: Data?
    private var previousBindings: Data?

    override func setUpWithError() throws {
        try super.setUpWithError()
        let appearanceURL = fileURL("widget_appearance")
        let bindingsURL = fileURL("widget_bindings")
        if FileManager.default.fileExists(atPath: appearanceURL.path) {
            previousAppearance = try Data(contentsOf: appearanceURL)
            try FileManager.default.removeItem(at: appearanceURL)
        }
        if FileManager.default.fileExists(atPath: bindingsURL.path) {
            previousBindings = try Data(contentsOf: bindingsURL)
            try FileManager.default.removeItem(at: bindingsURL)
        }
    }

    override func tearDownWithError() throws {
        for (name, previous) in [("widget_appearance", previousAppearance),
                                 ("widget_bindings", previousBindings)] {
            let url = fileURL(name)
            if let previous { try previous.write(to: url, options: .atomic) }
            else if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
        previousAppearance = nil
        previousBindings = nil
        try super.tearDownWithError()
    }

    private func fileURL(_ name: String) -> URL {
        AppGroupResolver.sharedDirectory().appendingPathComponent(name + ".json")
    }

    // MARK: - Core: hex 解析 / 规范化 / 非法值

    func testParseHexRgbAcceptsBothFormsAndForcesOpaque() {
        XCTAssertEqual(WidgetAppearanceCore.parseHexRgb("#FF6750A4"), 0xFF67_50A4, "8 位 ARGB 原样")
        XCTAssertEqual(WidgetAppearanceCore.parseHexRgb("#6750A4"), 0xFF67_50A4)
        XCTAssertEqual(WidgetAppearanceCore.parseHexRgb("#006750A4"), 0xFF67_50A4, "8 位 alpha 被丢弃, 强不透明")
        XCTAssertEqual(WidgetAppearanceCore.parseHexRgb("  #fff6ec  "), 0xFFFF_F6EC, "trim + 小写")
    }

    func testParseHexRgbRejectsInvalid() {
        for bad in [nil, "", "#", "#FFF", "#FFFFF", "#GGGGGG", "#1234567", "6750A4", "#123456789"] as [String?] {
            XCTAssertNil(WidgetAppearanceCore.parseHexRgb(bad), "非法输入 \(bad ?? "nil")")
        }
    }

    func testNormalizeAndFormatAreUppercaseSixDigit() {
        // 8 位输入 = #AARRGGBB: 丢 alpha 保低 24 位 RGB (安卓 parseHexRgb and 0xFFFFFF)。
        // "#FFFF6750" 的 RGB 是 FF6750; "#FF6750A4" 的 RGB 是 6750A4 (课程色 ARGB 串)。
        XCTAssertEqual(WidgetAppearanceCore.normalizeHex("#ffff6750"), "#FF6750")
        XCTAssertEqual(WidgetAppearanceCore.normalizeHex("#FF6750A4"), "#6750A4", "课程色 ARGB 的 RGB=6750A4")
        XCTAssertEqual(WidgetAppearanceCore.normalizeHex("#80ff6750"), "#FF6750")
        XCTAssertEqual(WidgetAppearanceCore.formatRgbHex(0x1234_5678), "#345678")
        XCTAssertNil(WidgetAppearanceCore.normalizeHex("not a color"))
        XCTAssertNil(WidgetAppearanceCore.normalizeHex(nil))
    }

    // MARK: - Core: blendRgb 端点与中点

    func testBlendRgbEndpointsAndMidpoint() {
        let black: UInt32 = 0xFF00_0000, white: UInt32 = 0xFFFF_FFFF
        XCTAssertEqual(UInt32(truncatingIfNeeded: WidgetAppearanceCore.blendRgb(from: black, to: white, ratio: 0)), black)
        XCTAssertEqual(UInt32(truncatingIfNeeded: WidgetAppearanceCore.blendRgb(from: black, to: white, ratio: 1)), white)
        // 255*0.5 = 127.5 → round 128 (半值向上, 非 toNearestOrEven)
        XCTAssertEqual(UInt32(truncatingIfNeeded: WidgetAppearanceCore.blendRgb(from: black, to: white, ratio: 0.5)),
                       0xFF80_8080)
        // ratio 越界 clamp
        XCTAssertEqual(UInt32(truncatingIfNeeded: WidgetAppearanceCore.blendRgb(from: black, to: white, ratio: -1)), black)
        XCTAssertEqual(UInt32(truncatingIfNeeded: WidgetAppearanceCore.blendRgb(from: black, to: white, ratio: 2)), white)
    }

    // MARK: - Core: 自定义色板 上限/去重/排除预设/takeLast/移除忽略大小写

    func testParseCustomColorsNormalizeDistinctTake12() {
        let raw = (["#ffff6750", "#FFFF6750", "#00897b"] + (0..<15).map { String(format: "#%06X", $0 + 0x110000) })
            .joined(separator: ",")
        let parsed = WidgetAppearanceCore.parseCustomColors(raw)
        XCTAssertEqual(parsed.count, 12)
        XCTAssertEqual(parsed[0], "#FF6750")
        XCTAssertEqual(parsed[1], "#00897B")
        XCTAssertEqual(Set(parsed).count, parsed.count, "去重")
        XCTAssertEqual(WidgetAppearanceCore.parseCustomColors(nil), [])
        XCTAssertEqual(WidgetAppearanceCore.parseCustomColors("  "), [])
        XCTAssertEqual(WidgetAppearanceCore.parseCustomColors("bad,,#FFF6EC"), ["#FFF6EC"])
    }

    func testSerializeCustomColorsRoundTrips() {
        let colors = ["#ffff6750", "#FFFF6750", "#00897b"]
        XCTAssertEqual(WidgetAppearanceCore.serializeCustomColors(colors), "#FF6750,#00897B")
        XCTAssertEqual(WidgetAppearanceCore.parseCustomColors(
            WidgetAppearanceCore.serializeCustomColors(colors)), ["#FF6750", "#00897B"])
    }

    func testAddCustomColorExcludesExistingAndPresetsAndTakesLast12() {
        XCTAssertEqual(WidgetAppearanceCore.addCustomColor(["#FF6750"], hex: "#ffff6750"), ["#FF6750"])
        XCTAssertEqual(WidgetAppearanceCore.addCustomColor([], hex: "#FFF6EC"), [], "预设不入自定义板")
        XCTAssertEqual(WidgetAppearanceCore.addCustomColor(["#FF6750"], hex: "bad"), ["#FF6750"])
        let twelve = (0..<12).map { String(format: "#%06X", $0 + 0x110000) }
        let added = WidgetAppearanceCore.addCustomColor(twelve, hex: "#ABCDEF")
        XCTAssertEqual(added.count, 12)
        XCTAssertEqual(added.last, "#ABCDEF")
        XCTAssertEqual(added.first, twelve[1], "takeLast: 最旧的被挤出")
    }

    func testRemoveCustomColorIgnoresCase() {
        XCTAssertEqual(WidgetAppearanceCore.removeCustomColor(["#FF6750", "#00897B"], hex: "#ffff6750"),
                       ["#00897B"])
        XCTAssertEqual(WidgetAppearanceCore.removeCustomColor(["#FF6750"], hex: "bad"), ["#FF6750"])
    }

    // MARK: - alpha 公式 (0→0, 50→128, 100→255)

    func testBackgroundAlphaFormula() {
        XCTAssertEqual(WidgetAppearance(opacity: 0).backgroundAlpha, 0)
        XCTAssertEqual(WidgetAppearance(opacity: 50).backgroundAlpha, 128)
        XCTAssertEqual(WidgetAppearance(opacity: 100).backgroundAlpha, 255)
        XCTAssertEqual(WidgetAppearance(opacity: -5).backgroundAlpha, 0, "clamp 下界")
        XCTAssertEqual(WidgetAppearance(opacity: 150).backgroundAlpha, 255, "clamp 上界")
        XCTAssertEqual(WidgetAppearance().backgroundAlpha, 255, "默认 100")
    }

    // MARK: - Store: 默认值 / 写读往返 / 坏 JSON / remove / 与绑定并存

    func testStoreDefaultsWhenAbsent() {
        let a = WidgetAppearanceStore.read(kind)
        XCTAssertEqual(a, WidgetAppearance())
        XCTAssertEqual(a.opacity, 100)
        XCTAssertFalse(a.courseColorMarker)
        XCTAssertTrue(a.showRemainingCourseCapsule)
        XCTAssertNil(a.backgroundColorHex)
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), [])
    }

    func testStoreWriteReadRoundTripAndClamp() {
        let a = WidgetAppearance(opacity: 42, courseColorMarker: true,
                                 showRemainingCourseCapsule: false, backgroundColorHex: "#ffff6750")
        WidgetAppearanceStore.write(kind, a)
        var expected = a
        expected.backgroundColorHex = "#FF6750"
        XCTAssertEqual(WidgetAppearanceStore.read(kind), expected)

        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 250, backgroundColorHex: "bad"))
        let clamped = WidgetAppearanceStore.read(kind)
        XCTAssertEqual(clamped.opacity, 100, "写时 clamp")
        XCTAssertNil(clamped.backgroundColorHex, "非法底色 → nil")
    }

    func testStoreToleratesCorruptFile() throws {
        try Data("broken JSON".utf8).write(to: fileURL("widget_appearance"), options: .atomic)
        XCTAssertEqual(WidgetAppearanceStore.read(kind), WidgetAppearance(), "坏文件 = 空默认")
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), [])
        // 坏文件上继续写 → 恢复正常 (覆盖坏文件)
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 10))
        XCTAssertEqual(WidgetAppearanceStore.read(kind).opacity, 10)
    }

    func testStoreRemoveClearsOnlyThatKind() {
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 10))
        WidgetAppearanceStore.write("other-kind", WidgetAppearance(opacity: 20))
        WidgetAppearanceStore.addCustomColor("#123456")
        WidgetAppearanceStore.remove(kind)
        XCTAssertEqual(WidgetAppearanceStore.read(kind), WidgetAppearance())
        XCTAssertEqual(WidgetAppearanceStore.read("other-kind").opacity, 20)
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), ["#123456"], "色板全局共享, 不随 kind 清理")
    }

    func testStoreCustomColorsAddRemovePersist() {
        XCTAssertEqual(WidgetAppearanceStore.addCustomColor("#ffff6750"), ["#FF6750"])
        XCTAssertEqual(WidgetAppearanceStore.addCustomColor("#FFF6EC"), ["#FF6750"], "预设排除")
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), ["#FF6750"])
        XCTAssertEqual(WidgetAppearanceStore.removeCustomColor("#FFFF6750"), [], "移除忽略大小写")
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), [])
    }

    func testAppearanceAndBindingStoresCoexist() {
        // 升级安全锚: 新存储只增不改, widget_bindings.json 键语义不动。
        WidgetBindingStore.put(kind, tableId: 42)
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 30, courseColorMarker: true))
        XCTAssertEqual(WidgetBindingStore.get(kind), 42)
        XCTAssertEqual(WidgetAppearanceStore.read(kind).opacity, 30)
        WidgetAppearanceStore.remove(kind)
        XCTAssertEqual(WidgetBindingStore.get(kind), 42, "外观清理不触碰绑定")
        WidgetBindingStore.remove(kind)
        XCTAssertNil(WidgetBindingStore.get(kind))
    }

    // MARK: - 作用域: 7 kind 全部 appliesTo; 色标/胶囊仅 Today/TwoDay

    func testScopeCoversAllRegisteredKinds() {
        XCTAssertEqual(allWidgetVariants.count, 7)
        for variant in allWidgetVariants {
            XCTAssertTrue(WidgetAppearanceScope.appliesTo(kind: variant.kind), variant.kind)
            XCTAssertTrue(WidgetEditAppearanceSection.appliesTo(kind: variant.kind), variant.kind)
        }
        XCTAssertFalse(WidgetAppearanceScope.appliesTo(kind: "LockScreenCourseWidget"))
        XCTAssertFalse(WidgetAppearanceScope.appliesTo(kind: "unknown"))
    }

    func testStyleTogglesOnlyTodayAndTwoDay() {
        for variant in allWidgetVariants {
            let expected = variant.kind == "TodayWidgetRV" || variant.kind == "TwoDayWidgetRV"
            XCTAssertEqual(WidgetAppearanceScope.supportsStyleToggles(kind: variant.kind), expected,
                           variant.kind)
        }
    }

    // MARK: - 配色派生语义 (← resolveTodayScheme; 纯逻辑断言, 不依赖像素)

    private func baseScheme(dark: Bool = false) -> WidgetScheme {
        resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: dark, renderingMode: .fullColor)
    }

    func testNilAppearanceKeepsSchemeUntouched() {
        let base = baseScheme()
        let applied = base.applyingAppearance(nil)
        XCTAssertEqual(applied.bg, base.bg)
        XCTAssertEqual(applied.onSurface, base.onSurface)
        XCTAssertFalse(applied.minimal)
        XCTAssertNil(applied.courseFillAlpha)
    }

    func testDefaultAppearanceIsVisualNoOp() {
        // 默认外观 (100% 不透明, 无自定义色) = 与不接外观完全同视觉 (升级零回归锚)。
        let base = baseScheme()
        let applied = base.applyingAppearance(WidgetAppearance())
        XCTAssertEqual(applied.bg, base.bg.opacity(1))
        XCTAssertEqual(applied.primary, base.primary)
        XCTAssertEqual(applied.onSurface, base.onSurface)
        XCTAssertEqual(applied.surfaceVariant, base.surfaceVariant.opacity(1))
        XCTAssertNil(applied.courseFillAlpha)
        XCTAssertFalse(applied.minimal)
    }

    func testZeroOpacityGoesMinimalWithWarmInk() {
        let applied = baseScheme().applyingAppearance(WidgetAppearance(opacity: 0))
        XCTAssertTrue(applied.minimal)
        XCTAssertEqual(applied.courseFillAlpha, 0)
        XCTAssertEqual(applied.onSurface, WidgetAppearanceCore.color(0xFFFF_F8EB))
        XCTAssertEqual(applied.primary, applied.onSurface)
        XCTAssertEqual(applied.onSurfaceVariant, applied.onSurface)
        XCTAssertEqual(applied.surfaceVariant, Color.clear)
    }

    func testPartialOpacityScalesBackgroundAndCourseFill() {
        let applied = baseScheme().applyingAppearance(WidgetAppearance(opacity: 50))
        XCTAssertFalse(applied.minimal)
        XCTAssertEqual(applied.courseFillAlpha, 128)
        XCTAssertEqual(applied.bg, baseScheme().bg.opacity(128.0 / 255))
    }

    func testCustomDarkBackgroundAdaptsForeground() {
        let applied = baseScheme().applyingAppearance(
            WidgetAppearance(opacity: 100, backgroundColorHex: "#141619"))
        XCTAssertTrue(applied.isDark, "深底 → isDark")
        // ink = blend(#141619, white, 0.92)
        let expectedInk = WidgetAppearanceCore.color(WidgetAppearanceCore.argb(
            WidgetAppearanceCore.blendRgb(from: 0xFF14_1619, to: 0xFFFF_FFFF, ratio: 0.92)))
        XCTAssertEqual(applied.onSurface, expectedInk)
        XCTAssertEqual(applied.onPrimaryContainer, expectedInk)
        XCTAssertNil(applied.courseFillAlpha, "100% 不透明 → 课程卡底原样")
    }

    func testCustomLightBackgroundAdaptsForeground() {
        let applied = baseScheme().applyingAppearance(
            WidgetAppearance(opacity: 100, backgroundColorHex: "#FFF6EC"))
        XCTAssertFalse(applied.isDark)
        let expectedInk = WidgetAppearanceCore.color(WidgetAppearanceCore.argb(
            WidgetAppearanceCore.blendRgb(from: 0xFFFF_F6EC, to: 0xFF00_0000, ratio: 0.86)))
        XCTAssertEqual(applied.onSurface, expectedInk)
    }

    func testColumnContainersFollowCustomBackgroundAndOpacity() {
        // 周列表/周视图的列底色必须与自定义底色、不透明度一致, 否则派生出的浅色文字落在浅色卡上
        let custom = baseScheme().applyingAppearance(
            WidgetAppearance(opacity: 100, backgroundColorHex: "#141619"))
        let column = WidgetAppearanceCore.color(WidgetAppearanceCore.argb(
            WidgetAppearanceCore.blendRgb(from: 0xFF14_1619, to: 0xFFFF_FFFF, ratio: 0.08)))
        XCTAssertEqual(custom.surfaceContainer, column.opacity(1))
        XCTAssertNotEqual(custom.primaryContainer, baseScheme().primaryContainer)

        let half = baseScheme().applyingAppearance(WidgetAppearance(opacity: 50))
        XCTAssertEqual(half.surfaceContainer, baseScheme().surfaceContainer.opacity(128.0 / 255))
        XCTAssertEqual(half.primaryContainer, baseScheme().primaryContainer.opacity(128.0 / 255))
    }

    func testMarkerFlagFlowsIntoScheme() {
        let applied = baseScheme().applyingAppearance(WidgetAppearance(courseColorMarker: true))
        XCTAssertTrue(applied.courseColorMarker)
        let off = baseScheme().applyingAppearance(WidgetAppearance(courseColorMarker: false))
        XCTAssertFalse(off.courseColorMarker)
    }

    func testGlassRenderingModeIgnoresAppearance() {
        // 系统锁屏/着色材质自管, 外观不覆盖 (LockScreenCourseWidget 不接外观同口径)。
        let glass = resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: false,
                                        renderingMode: .accented)
        let applied = glass.applyingAppearance(WidgetAppearance(opacity: 0, backgroundColorHex: "#141619"))
        XCTAssertEqual(applied.bg, glass.bg)
        XCTAssertFalse(applied.minimal)
    }

    // MARK: - 课程色块取色 (系统透明/着色外观下保留课程色)

    private func paintCourse(_ groupId: String, color: String = "#FF6750A4") -> CourseEntity {
        CourseEntity(groupId: groupId, tableId: 1, courseName: groupId, day: 1,
                     startNode: 1, step: 2, startWeek: 1, endWeek: 16, color: color)
    }

    @MainActor
    private func paint(_ course: CourseEntity, mode: SleepyWidgetRenderingMode,
                       colorless: Bool = false, supports: Bool = true) -> WidgetCoursePaint {
        let scheme = resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: false,
                                         renderingMode: mode)
        return WidgetCoursePaint.resolve(course: course, groupRows: [course], scheme: scheme,
                                         colorless: colorless, supportsFullColorImage: supports)
    }

    private func rgba(_ color: UIColor) -> [CGFloat] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a]
    }

    private func contrastWithWhite(_ color: UIColor) -> Double {
        let linear = rgba(color).prefix(3).map { component -> Double in
            let v = Double(component)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 1.05 / (0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2] + 0.05)
    }

    @MainActor
    func testAccentedPaintKeepsDistinctDarkColors() {
        // 浅黄与浅蓝是白字看不清的自定义色, 必须被压暗; 两个默认色课程走派生色相。
        let pairs = [
            (paintCourse("paint-yellow", color: "#FFF2C94C"), paintCourse("paint-blue", color: "#FF9FD3F5")),
            (paintCourse("paint-math"), paintCourse("paint-english"))
        ]
        for (first, second) in pairs {
            let a = paint(first, mode: .accented)
            let b = paint(second, mode: .accented)
            XCTAssertNotEqual(rgba(a.fill), rgba(b.fill), "不同色相课程底色必须不同")
            for item in [a, b] {
                let c = rgba(item.fill)
                XCTAssertTrue(item.keepsColorWhenAccented)
                XCTAssertGreaterThan(c[0..<3].max()! - c[0..<3].min()!, 0.05, "不能是白色或灰色")
                XCTAssertEqual(c[3], 1, accuracy: 0.001)
                XCTAssertGreaterThanOrEqual(contrastWithWhite(item.fill), 4.5)
            }
        }
    }

    @MainActor
    func testAccentedPaintFallsBackToAlphaLadder() {
        let course = paintCourse("paint-ladder", color: "#FFF2C94C")
        let expected = CourseColorUtil.glassAlphaWithGroupRows(course, groupRows: [course])
        let cases: [(WidgetCoursePaint, Double)] = [
            (paint(course, mode: .accented, supports: false), expected),
            (paint(course, mode: .accented, colorless: true),
             CourseColorUtil.glassAlphaWithGroupRows(course, groupRows: [course], colorless: true)),
            (paint(course, mode: .vibrant), expected)
        ]
        for (item, alpha) in cases {
            let c = rgba(item.fill)
            XCTAssertFalse(item.keepsColorWhenAccented)
            XCTAssertEqual(Array(c[0..<3]), [1, 1, 1])
            XCTAssertEqual(Double(c[3]), alpha, accuracy: 0.001)
        }
    }

    @MainActor
    func testFullColorPaintKeepsCourseColor() {
        let course = paintCourse("paint-full", color: "#FFF2C94C")
        let item = paint(course, mode: .fullColor)
        XCTAssertFalse(item.keepsColorWhenAccented)
        for (actual, expected) in zip(rgba(item.fill), [242.0 / 255, 201.0 / 255, 76.0 / 255, 1]) {
            XCTAssertEqual(Double(actual), expected, accuracy: 0.005)
        }
    }

    @MainActor
    func testCourseMarkerHeightFollowsCardHeight() {
        XCTAssertEqual(WidgetCourseMarker.height(cardHeight: 20), 13, accuracy: 0.001)
        XCTAssertEqual(WidgetCourseMarker.height(cardHeight: 60), 20, accuracy: 0.001)
    }

    func testAccentedAppearanceOnlyPassesCourseMarker() {
        let appearance = WidgetAppearance(opacity: 0, courseColorMarker: true,
                                          backgroundColorHex: "#141619")
        let base = resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: false,
                                       renderingMode: .accented)
        let applied = base.applyingAppearance(appearance)
        XCTAssertTrue(applied.courseColorMarker)
        XCTAssertEqual(applied.bg, base.bg)
        XCTAssertEqual(applied.onSurface, base.onSurface)
        XCTAssertEqual(applied.surfaceContainer, base.surfaceContainer)
        XCTAssertEqual(applied.surfaceVariant, base.surfaceVariant)
        XCTAssertEqual(applied.renderingMode, .accented)
        XCTAssertFalse(applied.minimal)
        XCTAssertNil(applied.courseFillAlpha)

        let vibrant = resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: false,
                                          renderingMode: .vibrant)
        XCTAssertFalse(vibrant.applyingAppearance(appearance).courseColorMarker)
    }

    func testOnlyCourseCardPicksCourseColorInsideWidgetSources() throws {
        // 色块绘制点绕过统一入口, 就会在系统透明/着色外观下再次丢色。
        let directory = repoRoot.appendingPathComponent("Sleepy/widget")
        guard let enumerator = FileManager.default.enumerator(at: directory,
                                                              includingPropertiesForKeys: nil) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 源码契约需在模拟器/主机构建运行: \(directory.path)")
        }
        var scanned = 0
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            scanned += 1
            if url.lastPathComponent == "WidgetCourseCard.swift" { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for call in ["glassAlphaWithGroupRows(", "pickCourseColorSwiftUIWithGroupRows("] {
                XCTAssertFalse(text.contains(call), "\(url.lastPathComponent) 应改用 WidgetCoursePaint: \(call)")
            }
        }
        if scanned == 0 {
            throw XCTSkip("源文件不在盘(真机宿主?) — 源码契约需在模拟器/主机构建运行: \(directory.path)")
        }
    }

    // MARK: - 课程卡底透明度 (← drawCourse 的 courseFillAlpha)

    /// 实际画到屏幕上的卡底 alpha
    @MainActor
    private func drawnAlpha(_ item: WidgetCoursePaint, opacity: Double = 1) -> Double {
        Double(rgba(WidgetCourseFill(paint: item, cornerRadius: 4, opacity: opacity).color)[3])
    }

    @MainActor
    private func fullColorPaint(opacity: Int?, marker: Bool = false) -> WidgetCoursePaint {
        let course = paintCourse("paint-alpha", color: "#FFF2C94C")
        let scheme = baseScheme().applyingAppearance(
            opacity.map { WidgetAppearance(opacity: $0, courseColorMarker: marker) })
        return WidgetCoursePaint.resolve(course: course, groupRows: [course], scheme: scheme,
                                         colorless: false)
    }

    @MainActor
    func testCourseFillAlphaReachesDrawnCard() {
        // nil (未设置外观 / 100%) 不变; 中间值 50% → 128; 0% 全透明。
        let cases: [(Int?, Double)] = [(nil, 1), (100, 1), (50, 128.0 / 255), (0, 0)]
        for (opacity, expected) in cases {
            let item = fullColorPaint(opacity: opacity)
            let ctx = "opacity=\(String(describing: opacity))"
            XCTAssertEqual(drawnAlpha(item), expected, accuracy: 0.003, ctx)
            // 灰显与卡底透明度相乘 ← (fillAlpha * greyAlpha + 127) / 255
            XCTAssertEqual(drawnAlpha(item, opacity: 0.6), expected * 0.6, accuracy: 0.003, ctx)
            // 课程原色不被透明度污染: 文字对比与小色标都靠它
            XCTAssertEqual(Double(rgba(item.fill)[3]), 1, accuracy: 0.001, ctx)
        }
    }

    @MainActor
    func testCourseMarkerIgnoresCourseFillAlpha() {
        for opacity in [0, 50, 100] {
            let item = fullColorPaint(opacity: opacity, marker: true)
            let marker = WidgetCourseMarker(paint: item).markerPaint
            XCTAssertEqual(drawnAlpha(marker), 1, accuracy: 0.001, "色标恒为课程原色, opacity=\(opacity)")
        }
    }

    @MainActor
    func testTransparentCardUsesAppearanceInk() {
        // 卡底全透明后文字直接压在背景上, 不能再按课程色算对比
        XCTAssertEqual(fullColorPaint(opacity: 0).text, WidgetAppearanceCore.color(0xFFFF_F8EB))
        XCTAssertEqual(fullColorPaint(opacity: 50).text, fullColorPaint(opacity: nil).text)
    }

    @MainActor
    func testSystemRenderingModesIgnoreCourseFillAlpha() {
        let course = paintCourse("paint-system", color: "#FFF2C94C")
        for mode in [SleepyWidgetRenderingMode.accented, .vibrant] {
            var scheme = resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: false,
                                             renderingMode: mode)
            let before = WidgetCoursePaint.resolve(course: course, groupRows: [course], scheme: scheme,
                                                   colorless: false)
            scheme.courseFillAlpha = 0
            let after = WidgetCoursePaint.resolve(course: course, groupRows: [course], scheme: scheme,
                                                  colorless: false)
            XCTAssertEqual(drawnAlpha(after), drawnAlpha(before), accuracy: 0.001, "\(mode)")
        }
    }

    func testGridCourseSchemeOnlyFollowsCourseFill() {
        // 网格取色用主题原值, 自定义底色不得改变课程取色依据。
        let base = baseScheme()
        for opacity in [100, 50, 0] {
            let applied = base.applyingAppearance(
                WidgetAppearance(opacity: opacity, backgroundColorHex: "#141619"))
            let scheme = base.followingCourseFill(of: applied)
            XCTAssertEqual(scheme.courseFillAlpha, applied.courseFillAlpha)
            XCTAssertEqual(scheme.minimal, opacity == 0)
            XCTAssertEqual(scheme.isDark, base.isDark)
            XCTAssertEqual(scheme.secondaryContainer, base.secondaryContainer)
            XCTAssertEqual(scheme.onSurface, opacity == 0 ? applied.onSurface : base.onSurface)
        }
    }

    /// 样例课都是自定义色, 统一底色不覆盖自定义色; 清掉后卡底才是可预期的 secondaryContainer。
    private func unifiedColorWeek(_ week: WeekData) -> WeekData {
        var result = week
        result.days = week.days.map { day in
            DayData(date: day.date, dayOfWeek: day.dayOfWeek, courses: day.courses.map { course in
                var copy = course
                copy.color = ""
                copy.colorMode = CourseColorMode.GROUP
                return copy
            }, timeJson: day.timeJson)
        }
        return result
    }

    /// 真实渲染六个小组件: 统一底色档下数不透明的卡底像素。
    /// 只测取色函数不够 — 视图若仍传未套外观的配色, 设置照样不生效。
    @available(iOS 16.0, *)
    @MainActor
    func testCourseFillAlphaReachesEveryProductionWidgetFace() throws {
        let sample = WidgetGallerySampleData.make()
        var week = unifiedColorWeek(sample.week)
        week.themeMode = "light"
        week.themeKey = ThemePresets.KEY_DEFAULT
        let now = sample.today.date.addingTimeInterval(7 * 3600)
        let today = WidgetData(date: sample.today.date, courses: week.days[1].courses,
                               timeJson: sample.today.timeJson, hasTable: true,
                               themeKey: week.themeKey, themeMode: "light", isToday: true)
        let twoDay = TwoDayData(days: Array(week.days[1...2]), hasTable: true,
                                themeKey: week.themeKey, themeMode: "light")
        func wide(_ mode: WeekGridWideMode) -> AnyView {
            AnyView(WeekGridWideWidgetEntryView(entry: .init(date: now, data: week,
                                                             settings: .init(mode: mode))))
        }
        let faces: [(String, AnyView)] = [
            ("Today", AnyView(TodayWidgetEntryView(entry: .init(date: now, data: today)))),
            ("TwoDay", AnyView(TwoDayWidgetEntryView(entry: .init(date: now, data: twoDay)))),
            ("WeekList", AnyView(WeekListWidgetEntryView(entry: .init(date: now, data: week)))),
            ("WeekGrid", AnyView(WeekGridWidgetEntryView(entry: .init(date: now, data: week)))),
            ("WideVertical", wide(.vertical)),
            ("WideHorizontal", wide(.horizontal))
        ]
        let prefs = AppPrefs.shared
        let previous = prefs.isWidgetColorless()
        defer { prefs.setWidgetColorless(previous) }
        prefs.setWidgetColorless(true)
        let card = rgba(UIColor(baseScheme().secondaryContainer)).prefix(3).map { Int(($0 * 255).rounded()) }
        for (name, face) in faces {
            func opaqueCardPixels(_ appearance: WidgetAppearance?) throws -> Int {
                try opaquePixelCount(face.environment(\.sleepyWidgetAppearanceOverride, appearance),
                                     now: now, matching: card)
            }
            let original = try opaqueCardPixels(nil)
            XCTAssertGreaterThan(original, 200, "\(name) 未设置外观时卡底不透明")
            XCTAssertEqual(try opaqueCardPixels(WidgetAppearance()), original, accuracy: original / 20,
                           "\(name) 100% 与未设置同观感")
            for opacity in [50, 0] {
                XCTAssertLessThan(try opaqueCardPixels(WidgetAppearance(opacity: opacity)), original / 10,
                                  "\(name) 卡底必须随 \(opacity)% 变透明")
            }
        }
    }

    /// 节次多到只能画色条时没有课名可看, 背景变透明后色条必须还在。
    @available(iOS 16.0, *)
    @MainActor
    func testWeekGridColorBandsIgnoreCourseFillAlpha() throws {
        let sample = WidgetGallerySampleData.make()
        var week = unifiedColorWeek(sample.week)
        week.themeMode = "light"
        week.themeKey = ThemePresets.KEY_DEFAULT
        // 补一门第 15-16 节的课, 中号小组件每节高度低于 9pt, 进入色带档
        let late = CourseEntity(groupId: "color-band-late", tableId: -1, courseName: "Late", room: "",
                                day: 1, startNode: 15, step: 2, startWeek: 1, endWeek: 16,
                                color: "", id: 9001)
        let monday = week.days[0]
        week.days[0] = DayData(date: monday.date, dayOfWeek: monday.dayOfWeek,
                               courses: monday.courses + [late], timeJson: monday.timeJson)
        let now = sample.today.date.addingTimeInterval(7 * 3600)
        let prefs = AppPrefs.shared
        let previous = prefs.isWidgetColorless()
        defer { prefs.setWidgetColorless(previous) }
        prefs.setWidgetColorless(true)
        let band = rgba(UIColor(baseScheme().secondaryContainer)).prefix(3).map { Int(($0 * 255).rounded()) }
        func bandPixels(_ appearance: WidgetAppearance?) throws -> Int {
            try opaquePixelCount(WeekGridWidgetEntryView(entry: .init(date: now, data: week))
                .environment(\.sleepyWidgetAppearanceOverride, appearance), now: now, matching: band)
        }
        let original = try bandPixels(nil)
        XCTAssertGreaterThan(original, 200, "未设置外观时应有色条")
        for opacity in [100, 50, 0] {
            XCTAssertEqual(try bandPixels(WidgetAppearance(opacity: opacity)), original, accuracy: original / 20,
                           "背景 \(opacity)% 时色条保持原色")
        }
    }

    @available(iOS 16.0, *)
    @MainActor
    private func opaquePixelCount<Content: View>(_ content: Content, now: Date,
                                                 matching target: [Int]) throws -> Int {
        let size = CGSize(width: 358, height: 169)
        let renderer = ImageRenderer(content: content
            .environment(\.sleepyWidgetGalleryFamily, .systemMedium)
            .environment(\.sleepyWidgetGalleryDate, now)
            .environment(\.colorScheme, .light)
            .frame(width: size.width, height: size.height))
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage?.cgImage)
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try XCTUnwrap(CGContext(
                data: storage.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return stride(from: 0, to: bytes.count, by: 4).filter { offset in
            bytes[offset + 3] > 240 && (0..<3).allSatisfy { abs(Int(bytes[offset + $0]) - target[$0]) <= 4 }
        }.count
    }

    // MARK: - 窗口预算: 胶囊关闭高度回收 (纯逻辑, 严格计数)
    //
    // 高度选在跨行边界: Today 行 30 距 4 → n 行预算 30+34(n-1);
    // heightDp 162: 有底部条 availH=162-30-28=104 → 3 行 (98≤104<132);
    // 隐藏回收 28 → 132 → 4 行。TwoDay 行 36 距 6 → n 行 36+42(n-1);
    // heightDp 164: availH=164-44=120, 胶囊占 20 → 预算 100 → 2 行 (78≤100<120);
    // footerH=0 填满 → 120 → 3 行。回收失效 (预算没加回/页脚仍占位) 即红。

    func testTodayWindowReclaimsNavBarWhenBarHidden() {
        let courses = (0..<8).map { i in
            CourseEntity(groupId: "g\(i)", tableId: 1, courseName: "C\(i)", day: 1,
                         startNode: i * 2 + 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF6750A4")
        }
        var data = WidgetData(date: Date(), courses: courses,
                              timeJson: TimeTableUtils.DEFAULT_TIME_JSON, hasTable: true)
        data.semesterStatus = .inRange
        let withBar = TodayWidgetEntryView.window(data: data, heightDp: 162, tier: .medium,
                                                  nowMin: nil, bottomBarVisible: true)
        let withoutBar = TodayWidgetEntryView.window(data: data, heightDp: 162, tier: .medium,
                                                     nowMin: nil, bottomBarVisible: false)
        XCTAssertEqual(withBar?.visible.count, 3, "有底部条: availH 104 装 3 行")
        XCTAssertEqual(withoutBar?.visible.count, 4, "隐藏回收 28: availH 132 装 4 行")
    }

    func testTwoDayWindowFooterZeroWhenCapsuleHidden() {
        let day = DayData(date: Date(), dayOfWeek: 1,
                          courses: (0..<8).map { i in
            CourseEntity(groupId: "g\(i)", tableId: 1, courseName: "C\(i)", day: 1,
                         startNode: i * 2 + 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF6750A4")
        }, timeJson: TimeTableUtils.DEFAULT_TIME_JSON)
        var data = TwoDayData(days: [day], hasTable: true)
        data.semesterStatus = .inRange
        let shown = TwoDayWidgetEntryView.twoDayWindows(data: data, heightDp: 164, tier: .medium,
                                                        nowMin: nil, showCapsule: true)
        let hidden = TwoDayWidgetEntryView.twoDayWindows(data: data, heightDp: 164, tier: .medium,
                                                         nowMin: nil, showCapsule: false)
        XCTAssertEqual(shown?[0].visible.count, 2, "胶囊占 20: 预算 100 装 2 行")
        XCTAssertEqual(shown?[0].hiddenAheadCourses, 6)
        XCTAssertEqual(hidden?[0].visible.count, 3, "footerH=0 填满: 预算 120 装 3 行")
        XCTAssertEqual(hidden?[0].hiddenAheadCourses, 5, "溢出仍计数")
    }

    // MARK: - 升级安全: 无存储记录 = nil, 装配层保持原路径

    func testReadOptionalNilWithoutRecord() {
        XCTAssertNil(WidgetAppearanceStore.readOptional(kind), "无记录 = nil (安卓 appearance 可空)")
        XCTAssertEqual(WidgetAppearanceStore.read(kind), WidgetAppearance(), "read 仍回默认 (编辑页展示)")
        WidgetAppearanceStore.write(kind, WidgetAppearance())
        XCTAssertEqual(WidgetAppearanceStore.readOptional(kind), WidgetAppearance(),
                       "显式写过默认值 = 有记录, 消费外观")
        WidgetAppearanceStore.remove(kind)
        XCTAssertNil(WidgetAppearanceStore.readOptional(kind), "remove 后回到无记录")
    }

    func testResolvedAppearanceNilForUnconfiguredKindKeepsOriginalBackground() {
        // 装配层回归锚 (函数层): 未配置 kind → resolvedWidgetAppearance nil →
        // WeekGrid 容器底走 base.surfaceContainer 而非 s.bg(=surface)。
        // 存量默认: surfaceContainer ≠ surface, 恒非 nil 即升级变色事故。
        for mode in [SleepyWidgetRenderingMode.fullColor, .accented] {
            let base = resolveWidgetScheme(themeKey: ThemePresets.KEY_DEFAULT, isDark: false,
                                           renderingMode: mode)
            let appearance = resolvedWidgetAppearance(kind: "WeekGridWidgetV19", override: nil)
            XCTAssertNil(appearance, "无记录必须 nil, mode=\(mode)")
            let s = base.applyingAppearance(appearance)
            // 装配表达式镜像 (源码契约锁真表达式, 见 testWeekGridAssemblyContract):
            let containerBg = appearance != nil ? s.bg : base.surfaceContainer
            XCTAssertEqual(containerBg, base.surfaceContainer,
                           "无记录容器底 = 主题 surfaceContainer (含玻璃档白 20%)")
        }
        // 全 7 kind 同口径: 无记录一律 nil。
        for variant in allWidgetVariants {
            XCTAssertNil(resolvedWidgetAppearance(kind: variant.kind, override: nil), variant.kind)
        }
        // 预览注入优先于无记录。
        XCTAssertEqual(resolvedWidgetAppearance(kind: "WeekGridWidgetV19",
                                                override: WidgetAppearance(opacity: 30))?.opacity, 30)
    }

    // MARK: - 源码契约: 装配层底色/网格线 + 预览置顶顺序 (锚真实代码非注释)

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 源码契约需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    private func assertOrdered(_ text: String, _ markers: [String], _ ctx: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        var positions: [Int] = []
        for marker in markers {
            guard let r = text.range(of: marker) else {
                XCTFail("\(ctx) 缺少条目: \(marker)", file: file, line: line)
                return
            }
            positions.append(text.distance(from: text.startIndex, to: r.lowerBound))
        }
        XCTAssertEqual(positions, positions.sorted(), "\(ctx) 顺序违约: \(markers) 必须按声明顺序出现",
                       file: file, line: line)
        XCTAssertEqual(Set(positions).count, positions.count, "\(ctx) 条目位置重复", file: file, line: line)
    }

    func testWeekGridAssemblyContract() throws {
        // 单一读取入口必须走 readOptional (恒非 nil = 存量升级变色事故)。
        let compat = try source("Sleepy/widget/WidgetBackgroundCompat.swift")
        XCTAssertTrue(compat.contains("WidgetAppearanceStore.readOptional(kind)"),
                      "resolvedWidgetAppearance 必须 readOptional, 无记录回 nil")
        // WeekGrid 容器底三分: 有外观 s.bg, 无外观 base.surfaceContainer。
        let grid = try source("Sleepy/widget/WeekGridWidgetView.swift")
        XCTAssertTrue(grid.contains("appearance != nil ? AnyView(s.bg) : AnyView(base.surfaceContainer)"),
                      "WeekGrid 容器底: 无记录必须保持主题 surfaceContainer")
        XCTAssertTrue(grid.contains("WeekGridSeparators(ctx: ctx, color: base.surfaceVariant)"),
                      "网格线必须主题原值 (Provider.kt:233), 不吃外观派生")
        XCTAssertTrue(grid.contains("let bgToday = base.primaryContainer"),
                      "today 高亮保持主题 primaryContainer")
        XCTAssertTrue(grid.contains(".fill(bgToday.opacity(40.0 / 255.0))"),
                      "today 列高亮吃 bgToday 而非外观派生")
        XCTAssertTrue(grid.contains("surfaceFill: bgSurface, todayFill: bgToday"),
                      "日头卡底走 bgSurface/bgToday 双源")
        // 宽网格网格线同契约 (WideRenderer.kt:181)。
        let wide = try source("Sleepy/widget/WeekGridWideWidgetView.swift")
        XCTAssertTrue(wide.contains("separators(geometry).stroke(baseScheme.surfaceVariant"),
                      "宽网格网格线必须主题原值")
    }

    func testEditSectionsPreviewFirstOrder() throws {
        // #533 预览置顶不变量: 预览承载者 (宽网格族 WideGridSection / 其余
        // AppearanceSection) 永远最先, 之后 Schedule/Alias/CompactWindow。
        let text = try source("Sleepy/ui/screen/widget/WidgetEditScreen.swift")
        assertOrdered(text, [
            "WidgetEditWideGridSection(scope: s)",
            "WidgetEditAppearanceSection(scope: s)",
            "WidgetEditScheduleSection(scope: s)",
            "WidgetEditAliasSection(scope: s)",
            "WidgetEditCompactWindowSection(scope: s)",
        ], "WidgetEditScreen sections")
    }

    func testAppearanceSectionPreviewBeforeControls() throws {
        // 外观区内部: 预览卡在滑杆/底色板/开关/重置之前 (安卓 previewTop <
        // sliderTop 且 previewTop < resetTop 的源码序等价锁)。
        let text = try source("Sleepy/ui/screen/widget/WidgetEditScreen.swift")
        assertOrdered(text, [
            "widget_appearance_heading",
            "previewCard\n",
            "opacityControl\n",
            "backgroundColorControl\n",
            "widget_course_marker",
            "widget_capsule",
            "widget_reset_appearance",
        ], "WidgetEditAppearanceSection body")
        XCTAssertTrue(text.contains("identifier: \"widget_opacity_slider\""), "滑杆锚点必须在")
    }

    func testOpacityDragWritesOnlyOnRelease() throws {
        // 拖动中逐格落库并刷新桌面会耗尽刷新额度: 拖动只走预览回调, 松手才写。
        let text = try source("Sleepy/ui/screen/widget/WidgetEditScreen.swift")
        let start = try XCTUnwrap(text.range(of: "onValueChange: { raw in"))
        let end = try XCTUnwrap(text.range(of: "onFinished: {}", range: start.upperBound..<text.endIndex))
        let dragging = String(text[start.upperBound..<end.lowerBound])
        XCTAssertTrue(dragging.contains("scope.onAppearancePreview("))
        XCTAssertFalse(dragging.contains("scope.onAppearanceChange("))
    }

    func testWideGridSectionPreviewBeforePicker() throws {
        // 宽网格族: 预览卡在模式/标签侧 Picker 之前。
        let text = try source("Sleepy/ui/screen/widget/WidgetEditWideGridSection.swift")
        assertOrdered(text, [
            "previewCard(for: scope.wideGridSettings.mode)",
            "Picker(L10n.format(\"widget_wide_grid_layout\")",
        ], "WidgetEditWideGridSection body")
    }

    // MARK: - loadTwoDay 回退链: 不足两个有课日 → [target, target+1]

    func testTwoDayFallbackDatesTakesTwoOrTargetPair() {
        let target = DateUtils.parseDate("2026-12-14")!
        let d1 = DateUtils.parseDate("2026-12-16")!
        let d2 = DateUtils.parseDate("2026-12-18")!
        let d3 = DateUtils.parseDate("2026-12-20")!
        XCTAssertEqual(WidgetAppearancePreview.twoDayFallbackDates(target: target, nearest: [d1, d2, d3]),
                       [d1, d2], "≥2 取前两个")
        let expectedNext = Calendar.current.date(byAdding: .day, value: 1, to: target)!
        XCTAssertEqual(WidgetAppearancePreview.twoDayFallbackDates(target: target, nearest: [d1]),
                       [target, expectedNext], "仅 1 个有课日 → [target, target+1]")
        XCTAssertEqual(WidgetAppearancePreview.twoDayFallbackDates(target: target, nearest: []),
                       [target, expectedNext], "0 个 → [target, target+1]")
    }

    // MARK: - 预览示例: 只存在预览模型, 不落库

    func testPreviewSampleCoursesAreTransient() {
        let today = Date()
        let samples = WidgetAppearancePreview.sampleCourses(today: today)
        XCTAssertEqual(samples.count, 2)
        XCTAssertTrue(samples.allSatisfy { $0.id < 0 && $0.tableId == -1 }, "负 id/表 id = 永不落库")
        XCTAssertEqual(samples[0].startNode, 1)
        XCTAssertEqual(samples[0].step, 2)
        XCTAssertEqual(samples[1].startNode, 3)
        XCTAssertEqual(samples[0].courseName, L10n.t("widget_preview_sample_math"))
        XCTAssertEqual(samples[0].room, L10n.t("widget_preview_sample_math_room"))
        XCTAssertEqual(samples[1].courseName, L10n.t("widget_preview_sample_english"))
        XCTAssertEqual(samples[1].room, L10n.t("widget_preview_sample_english_room"))
        let sample = WidgetAppearancePreview.todaySample(today: today)
        XCTAssertTrue(sample.hasTable)
        XCTAssertEqual(sample.courses.count, 2)
    }

    // MARK: - 备份闭包: widget_appearance 与 widget_bindings 同待遇

    func testAppearanceFileIsInTheWidgetsBackupClosure() {
        XCTAssertTrue(MigrationPrefsFileMap.WIDGETS.contains("widget_appearance"))
        XCTAssertTrue(MigrationPrefsFileMap.WIDGETS.contains("widget_bindings"))
    }

    func testAppearanceSurvivesBackupExportImportRoundTrip() throws {
        let database = try AppDatabase.inMemory()
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 40, courseColorMarker: true,
                                                           showRemainingCourseCapsule: false,
                                                           backgroundColorHex: "#FFFF6750"))
        WidgetAppearanceStore.addCustomColor("#00897B")
        WidgetBindingStore.put(kind, tableId: 7)

        let bytes = try MigrationExecutor.export(selected: [.WIDGETS], prefsStore: RuntimeMigrationPrefsStore(),
            courseDao: database.courseDao, timeTableDao: database.timeTableDao,
            periodTableDao: database.periodTableDao, importDraftDao: database.importDraftDao,
            dbQueue: database.dbQueue).bytes
        let content = try MigrationPackageCodec.read(bytes)
        let files = try MigrationPrefsCodec.decode(XCTUnwrap(content.modules[.WIDGETS])).files
        XCTAssertEqual(files["widget_appearance"]?.entries["opacity_" + kind], .init(type: .INT, number: 40))
        XCTAssertEqual(files["widget_appearance"]?.entries["bg_" + kind], .init(type: .STRING, string: "#FF6750"))

        // 本机改动后导入 → 恢复备份值; 绑定不受影响
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 90))
        WidgetBindingStore.put(kind, tableId: 99)
        try MigrationExecutor.import(bytes: bytes, mode: .OVERWRITE, prefsStore: RuntimeMigrationPrefsStore(),
            courseDao: database.courseDao, timeTableDao: database.timeTableDao,
            periodTableDao: database.periodTableDao, importDraftDao: database.importDraftDao,
            dbQueue: database.dbQueue)
        let restored = WidgetAppearanceStore.read(kind)
        XCTAssertEqual(restored.opacity, 40)
        XCTAssertTrue(restored.courseColorMarker)
        XCTAssertFalse(restored.showRemainingCourseCapsule)
        XCTAssertEqual(restored.backgroundColorHex, "#FF6750")
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), ["#00897B"])
        XCTAssertEqual(WidgetBindingStore.get(kind), 7)
    }

    func testOldBackupWithoutAppearanceLeavesLocalAppearanceUntouched() throws {
        let database = try AppDatabase.inMemory()
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 33))
        let before = try Data(contentsOf: fileURL("widget_appearance"))
        let modules = [MigrationModule.WIDGETS: try MigrationPrefsCodec.encode(.init(files: [
            "widget_bindings": .init(entries: [kind: .init(type: .LONG, number: 3)])]))]
        let bytes = try MigrationPackageCodec.write(modules: modules, createdAt: 1)
        try MigrationExecutor.import(bytes: bytes, mode: .OVERWRITE, prefsStore: RuntimeMigrationPrefsStore(),
            courseDao: database.courseDao, timeTableDao: database.timeTableDao,
            periodTableDao: database.periodTableDao, importDraftDao: database.importDraftDao,
            dbQueue: database.dbQueue)
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_appearance")), before,
                       "旧包缺文件 → 本机外观原样保留 (升级安全)")
        XCTAssertEqual(WidgetBindingStore.get(kind), 3)
    }
}
