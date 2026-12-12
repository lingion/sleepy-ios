// WidgetAppearanceParityTests.swift — v1.1.0 #510 + #533 外观契约锁
// Core 纯逻辑逐条对齐安卓 TodayWidgetAppearanceCore; Store 与 WidgetBindingStore
// 并存互不影响 (升级安全锚); 作用域/alpha 公式/配色派生语义锁。
import XCTest
import SwiftUI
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
        XCTAssertEqual(WidgetAppearanceCore.parseHexRgb("#FF6750A4"), 0xFFFF_6750 | 0xA4, "8 位 ARGB 原样")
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
        XCTAssertEqual(WidgetAppearanceCore.normalizeHex("#ff6750a4"), "#FF6750")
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
        let raw = (["#ff6750a4", "#FF6750A4", "#00897b"] + (0..<15).map { String(format: "#%06X", $0 + 0x110000) })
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
        let colors = ["#ff6750a4", "#FF6750A4", "#00897b"]
        XCTAssertEqual(WidgetAppearanceCore.serializeCustomColors(colors), "#FF6750,#00897B")
        XCTAssertEqual(WidgetAppearanceCore.parseCustomColors(
            WidgetAppearanceCore.serializeCustomColors(colors)), ["#FF6750", "#00897B"])
    }

    func testAddCustomColorExcludesExistingAndPresetsAndTakesLast12() {
        XCTAssertEqual(WidgetAppearanceCore.addCustomColor(["#FF6750"], hex: "#ff6750a4"), ["#FF6750"])
        XCTAssertEqual(WidgetAppearanceCore.addCustomColor([], hex: "#FFF6EC"), [], "预设不入自定义板")
        XCTAssertEqual(WidgetAppearanceCore.addCustomColor(["#FF6750"], hex: "bad"), ["#FF6750"])
        let twelve = (0..<12).map { String(format: "#%06X", $0 + 0x110000) }
        let added = WidgetAppearanceCore.addCustomColor(twelve, hex: "#ABCDEF")
        XCTAssertEqual(added.count, 12)
        XCTAssertEqual(added.last, "#ABCDEF")
        XCTAssertEqual(added.first, twelve[1], "takeLast: 最旧的被挤出")
    }

    func testRemoveCustomColorIgnoresCase() {
        XCTAssertEqual(WidgetAppearanceCore.removeCustomColor(["#FF6750", "#00897B"], hex: "#ff6750a4"),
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
                                 showRemainingCourseCapsule: false, backgroundColorHex: "#ff6750a4")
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
        XCTAssertEqual(WidgetAppearanceStore.addCustomColor("#ff6750a4"), ["#FF6750"])
        XCTAssertEqual(WidgetAppearanceStore.addCustomColor("#FFF6EC"), ["#FF6750"], "预设排除")
        XCTAssertEqual(WidgetAppearanceStore.readCustomColors(), ["#FF6750"])
        XCTAssertEqual(WidgetAppearanceStore.removeCustomColor("#FF6750A4"), [], "移除忽略大小写")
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

    // MARK: - 窗口预算: 胶囊关闭高度回收 (纯逻辑)

    func testTodayWindowReclaimsNavBarWhenBarHidden() {
        let courses = (0..<8).map { i in
            CourseEntity(groupId: "g\(i)", tableId: 1, courseName: "C\(i)", day: 1,
                         startNode: i * 2 + 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF6750A4")
        }
        var data = WidgetData(date: Date(), courses: courses,
                              timeJson: TimeTableUtils.DEFAULT_TIME_JSON, hasTable: true)
        data.semesterStatus = .inRange
        let withBar = TodayWidgetEntryView.window(data: data, heightDp: 160, tier: .medium,
                                                  nowMin: nil, bottomBarVisible: true)
        let withoutBar = TodayWidgetEntryView.window(data: data, heightDp: 160, tier: .medium,
                                                     nowMin: nil, bottomBarVisible: false)
        XCTAssertNotNil(withBar)
        XCTAssertNotNil(withoutBar)
        XCTAssertGreaterThanOrEqual(withoutBar!.visible.count, withBar!.visible.count,
                                    "底部条隐藏 → 正文预算增大, 可见行不减少")
    }

    func testTwoDayWindowFooterZeroWhenCapsuleHidden() {
        let day = DayData(date: Date(), dayOfWeek: 1,
                          courses: (0..<8).map { i in
            CourseEntity(groupId: "g\(i)", tableId: 1, courseName: "C\(i)", day: 1,
                         startNode: i * 2 + 1, step: 2, startWeek: 1, endWeek: 16, color: "#FF6750A4")
        }, timeJson: TimeTableUtils.DEFAULT_TIME_JSON)
        var data = TwoDayData(days: [day], hasTable: true)
        data.semesterStatus = .inRange
        let shown = TwoDayWidgetEntryView.twoDayWindows(data: data, heightDp: 160, tier: .medium,
                                                        nowMin: nil, showCapsule: true)
        let hidden = TwoDayWidgetEntryView.twoDayWindows(data: data, heightDp: 160, tier: .medium,
                                                         nowMin: nil, showCapsule: false)
        XCTAssertNotNil(shown)
        XCTAssertNotNil(hidden)
        XCTAssertGreaterThanOrEqual(hidden![0].visible.count, shown![0].visible.count,
                                    "胶囊关闭 → footerH=0, 窗口填满模式可见行不减少")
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
                                                           backgroundColorHex: "#FF6750A4"))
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