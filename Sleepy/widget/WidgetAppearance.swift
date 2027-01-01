// WidgetAppearance.swift — ← widget/TodayWidgetAppearance.kt (v1.1.0, PR #510 + #533)
// 小组件逐 kind 外观配置: 背景不透明度 + 底色 + 课程小色标 + 剩余课程胶囊。
//
// ★ 平台差异(差异表#8 附注, 与 WidgetBindingStore 同因): 原版本键 = appWidgetId
//   (每实例一档, SharedPreferences "widget_today_appearance"); iOS WidgetKit 无稳定
//   实例 ID → 键收窄为 widget kind, 存储 = App Group 共享容器 JSON 文件
//   widget_appearance.json (与 widget_bindings.json 同目录同模式, 不进数据库)。
//   原版本 15 变体全覆盖 → iOS 全部 7 个注册 kind (allWidgetVariants) 全部获得
//   背景不透明度 + 底色; 课程小色标与剩余课程胶囊只属 TodayWidgetRV / TwoDayWidgetRV。
//
// 语义逐条对齐 TodayWidgetAppearanceCore / TodayWidgetAppearanceStore:
//   - alpha = (255 * clamp(opacity,0,100) + 50) / 100 (整数四舍五入)
//   - parseHexRgb 接受 #RRGGBB / #AARRGGBB, 强不透明, 非法返 nil
//   - formatRgbHex 大写 #RRGGBB; blendRgb 线性插值 round + clamp 0..255
//   - 自定义色板: 上限 12, 去重, 排除预设, addCustomColor takeLast, remove 忽略大小写
//   - 坏文件/不存在 = 空默认 (与 WidgetBindingStore.loadAll 同宽容)

import Foundation
import SwiftUI

struct WidgetAppearance: Equatable {
    var opacity: Int = 100
    var courseColorMarker: Bool = false
    var showRemainingCourseCapsule: Bool = true
    var backgroundColorHex: String? = nil

    /// ← backgroundAlpha = (255 * opacity.coerceIn(0,100) + 50) / 100
    var backgroundAlpha: Int { (255 * min(max(opacity, 0), 100) + 50) / 100 }

    var backgroundOpacityFraction: Double { Double(backgroundAlpha) / 255 }
}

/// 纯色逻辑 (← TodayWidgetAppearanceCore, JVM-testable → XCTest 可单测)。
enum WidgetAppearanceCore {
    static let MAX_CUSTOM_COLORS = 12

    static let PRESET_BACKGROUND_HEXES = [
        "#FFF6EC",
        "#E3EDF7",
        "#E4EFE4",
        "#262A30",
        "#141619"
    ]

    /// 解析 #RRGGBB / #AARRGGBB → 强不透明 ARGB (UInt32), 非法返 nil。
    /// ← parseHexRgb: trim → 前缀 # → 长度 7/9 → 全体 hex 字符 → 取低 24 位 | 0xFF000000。
    /// 8 位时高字节 alpha 被丢弃 (强不透明), 与安卓一致。
    static func parseHexRgb(_ hex: String?) -> UInt32? {
        guard let s = hex?.trimmingCharacters(in: .whitespacesAndNewlines),
              s.hasPrefix("#"), s.count == 7 || s.count == 9 else { return nil }
        let body = String(s.dropFirst())
        guard body.allSatisfy(\.isHexDigit), let parsed = UInt32(body, radix: 16) else { return nil }
        return 0xFF00_0000 | (parsed & 0x00FF_FFFF)
    }

    /// 任意 ARGB → 大写 #RRGGBB (← String.format("#%06X", argb and 0xFFFFFF))。
    static func formatRgbHex(_ argb: UInt32) -> String {
        String(format: "#%06X", argb & 0x00FF_FFFF)
    }

    /// 合法输入规范化为 #RRGGBB, 非法/空白返 nil。
    static func normalizeHex(_ hex: String?) -> String? {
        parseHexRgb(hex).map(formatRgbHex)
    }

    /// RGB 线性插值, round + clamp 0..255, 强不透明 (← blendRgb)。
    /// Kotlin roundToInt = 半值向上 ( ties away from zero ), 通道非负 →
    /// (x + 0.5).rounded(.down) 与其逐值一致 (同 ColorPickerHSV 先例)。
    static func blendRgb(from: UInt32, to: UInt32, ratio: Double) -> Int {
        let t = min(max(ratio.isFinite ? ratio : 0, 0), 1)
        let inv = 1 - t
        func channel(_ shift: UInt32) -> UInt32 {
            let f = Double((from >> shift) & 0xFF) * inv + Double((to >> shift) & 0xFF) * t
            let rounded = Int((f + 0.5).rounded(.down))
            return UInt32(min(max(rounded, 0), 255))
        }
        let r = channel(16), g = channel(8), b = channel(0)
        return Int(0xFF00_0000 | (r << 16) | (g << 8) | b)
    }

    /// 逗号分隔 → normalize → 去重 → take 12 (← parseCustomColors)。
    static func parseCustomColors(_ raw: String?) -> [String] {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for part in raw.split(separator: ",", omittingEmptySubsequences: false) {
            guard let hex = normalizeHex(String(part)), !seen.contains(hex) else { continue }
            seen.insert(hex)
            out.append(hex)
            if out.count == MAX_CUSTOM_COLORS { break }
        }
        return out
    }

    /// ← serializeCustomColors: normalize → distinct → take 12 → join ","。
    static func serializeCustomColors(_ colors: [String]) -> String {
        var seen = Set<String>()
        var out: [String] = []
        for color in colors {
            guard let hex = normalizeHex(color), !seen.contains(hex) else { continue }
            seen.insert(hex)
            out.append(hex)
            if out.count == MAX_CUSTOM_COLORS { break }
        }
        return out.joined(separator: ",")
    }

    /// ← addCustomColor: 非法/已存在/预设 → 原样; 否则追加后 takeLast 12。
    static func addCustomColor(_ existing: [String], hex: String) -> [String] {
        guard let normalized = normalizeHex(hex) else { return existing }
        if existing.contains(normalized) || PRESET_BACKGROUND_HEXES.contains(normalized) { return existing }
        return Array((existing + [normalized]).suffix(MAX_CUSTOM_COLORS))
    }

    /// ← removeCustomColor: 忽略大小写匹配移除; 非法输入原样返回。
    static func removeCustomColor(_ existing: [String], hex: String) -> [String] {
        guard let normalized = normalizeHex(hex) else { return existing }
        return existing.filter { $0.caseInsensitiveCompare(normalized) != .orderedSame }
    }

    /// 背景亮度 → 是否深色底 (安卓 CourseColorUtil.luminance < 0.5, BT.601)。
    static func isDarkBackground(_ argb: UInt32) -> Bool {
        CourseColorUtil.luminance(Int(argb)) < 0.5
    }

    /// UInt32 ARGB → SwiftUI Color (强不透明 sRGB)。
    static func color(_ argb: UInt32) -> Color {
        Color(.sRGB,
              red: Double((argb >> 16) & 0xFF) / 255,
              green: Double((argb >> 8) & 0xFF) / 255,
              blue: Double(argb & 0xFF) / 255,
              opacity: Double((argb >> 24) & 0xFF) / 255)
    }

    /// UInt32 ARGB → 强不透明 UInt32 (blendRgb 返回值回转用)。
    static func argb(_ value: Int) -> UInt32 { UInt32(truncatingIfNeeded: value) }
}

// MARK: - 存储 (← TodayWidgetAppearanceStore; SharedPreferences → App Group JSON)

/// JSON 形态 (自定, 坏文件 = 空默认): { "customColors": [...], "kinds": { kind: {...} } }
struct WidgetAppearanceFile: Codable, Equatable {
    struct Record: Codable, Equatable {
        var opacity: Int
        var courseColorMarker: Bool
        var showRemainingCourseCapsule: Bool
        var backgroundColorHex: String?
    }
    var customColors: [String] = []
    var kinds: [String: Record] = [:]
}

enum WidgetAppearanceStore {
    /// ← PREFS_NAME("widget_today_appearance") 的 iOS 等价文件名 (键 = kind)。
    private static func storeURL() -> URL {
        AppGroupResolver.sharedDirectory().appendingPathComponent("widget_appearance.json")
    }

    /// 坏文件/不存在 = 空 (与 WidgetBindingStore.loadAll 同宽容, 永不抛)。
    private static func loadAll() -> WidgetAppearanceFile {
        guard let data = try? Data(contentsOf: storeURL()),
              let file = try? JSONDecoder().decode(WidgetAppearanceFile.self, from: data) else {
            return WidgetAppearanceFile()
        }
        return file
    }

    private static func saveAll(_ file: WidgetAppearanceFile) {
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: storeURL(), options: .atomic)
    }

    /// ← read(context, id): opacity 读时 clamp; 底色读时 normalize (非法 → nil)。
    /// 无记录返回默认值 — 编辑页展示用; 渲染端装配一律走 readOptional。
    static func read(_ kind: String) -> WidgetAppearance {
        readOptional(kind) ?? WidgetAppearance()
    }

    /// ← data.appearance 可空语义 (安卓未配置 = null): 无存储记录返回 nil,
    /// 渲染端保持升级前原路径 (WeekGrid 容器底 = surfaceContainer 而非 surface)。
    /// 存量用户零回归锚: 只有真实写过记录的 kind 才消费外观。
    static func readOptional(_ kind: String) -> WidgetAppearance? {
        guard let record = loadAll().kinds[kind] else { return nil }
        return WidgetAppearance(
            opacity: min(max(record.opacity, 0), 100),
            courseColorMarker: record.courseColorMarker,
            showRemainingCourseCapsule: record.showRemainingCourseCapsule,
            backgroundColorHex: WidgetAppearanceCore.normalizeHex(record.backgroundColorHex)
        )
    }

    /// ← write(context, id, appearance): opacity clamp; 底色 normalize, nil = 跟随主题。
    static func write(_ kind: String, _ appearance: WidgetAppearance) {
        var file = loadAll()
        file.kinds[kind] = WidgetAppearanceFile.Record(
            opacity: min(max(appearance.opacity, 0), 100),
            courseColorMarker: appearance.courseColorMarker,
            showRemainingCourseCapsule: appearance.showRemainingCourseCapsule,
            backgroundColorHex: WidgetAppearanceCore.normalizeHex(appearance.backgroundColorHex)
        )
        saveAll(file)
    }

    /// ← remove(context, id): 只清该 kind, 自定义色板保留 (全局共享)。
    static func remove(_ kind: String) {
        var file = loadAll()
        file.kinds.removeValue(forKey: kind)
        saveAll(file)
    }

    /// ← readCustomColors: 逗号串解析的 iOS 等价 (JSON 数组, 同 normalize/distinct/take12)。
    static func readCustomColors() -> [String] {
        WidgetAppearanceCore.parseCustomColors(loadAll().customColors.joined(separator: ","))
    }

    /// ← addCustomColor(context, hex): 更新色板并返回。
    @discardableResult
    static func addCustomColor(_ hex: String) -> [String] {
        var file = loadAll()
        let updated = WidgetAppearanceCore.addCustomColor(readCustomColors(), hex: hex)
        file.customColors = WidgetAppearanceCore.parseCustomColors(
            WidgetAppearanceCore.serializeCustomColors(updated))
        saveAll(file)
        return updated
    }

    /// ← removeCustomColor(context, hex): 忽略大小写移除并返回。
    @discardableResult
    static func removeCustomColor(_ hex: String) -> [String] {
        var file = loadAll()
        let updated = WidgetAppearanceCore.removeCustomColor(readCustomColors(), hex: hex)
        file.customColors = WidgetAppearanceCore.parseCustomColors(
            WidgetAppearanceCore.serializeCustomColors(updated))
        saveAll(file)
        return updated
    }
}

// MARK: - 作用域 (← WidgetEditAppearanceSection.appliesTo / isToday / isTwoDay)

enum WidgetAppearanceScope {
    /// 全部注册 kind 都有背景不透明度 + 底色 (安卓 15 变体 → iOS 7 kind)。
    static func appliesTo(kind: String) -> Bool {
        allWidgetVariants.contains { $0.kind == kind }
    }

    /// 课程小色标 + 剩余课程胶囊只属 Today / TwoDay。
    static func supportsStyleToggles(kind: String) -> Bool {
        kind == "TodayWidgetRV" || kind == "TwoDayWidgetRV"
    }
}

// MARK: - 配色派生 (← WidgetBitmapRenderers.resolveTodayScheme)

extension WidgetScheme {
    /// 周网格类课程卡的配色: 取色仍用主题原值, 只跟随外观的卡底透明度;
    /// 0% 档没有卡底可衬, 文字一并改用外观墨色。
    func followingCourseFill(of appearance: WidgetScheme) -> WidgetScheme {
        var scheme = self
        scheme.courseFillAlpha = appearance.courseFillAlpha
        if appearance.minimal {
            scheme.minimal = true
            scheme.onSurface = appearance.onSurface
        }
        return scheme
    }

    /// ← resolveTodayScheme(base, appearance): 保留主题底色; 自定义底色时按亮度
    /// 自适应前景/按钮对比色; 0% 全透明时暖白墨色 + 文字阴影 (minimal) 保可读。
    /// appearance nil = 原样返回 (锁屏/未配置路径零改动)。
    /// glass/vibrant 系统渲染模式自管材质, 背景与配色不覆盖 (系统锁屏材质同口径)。
    /// accented 仍传课程小色标: 它改的是课程条画法, 与系统材质无关。
    func applyingAppearance(_ appearance: WidgetAppearance?) -> WidgetScheme {
        guard let appearance else { return self }
        if renderingMode == .accented {
            var scheme = self
            scheme.courseColorMarker = appearance.courseColorMarker
            return scheme
        }
        guard renderingMode == .fullColor else { return self }
        let alphaFraction = appearance.backgroundOpacityFraction
        if appearance.opacity <= 0 {
            // ← opacity == 0: ink = 0xFFFFF8EB, 背景全透, 课程底色 alpha 0, minimal 阴影
            let ink = WidgetAppearanceCore.color(0xFFFF_F8EB)
            return WidgetScheme(
                bg: bg.opacity(0), surface: surface,
                primary: ink, primaryContainer: primaryContainer.opacity(0),
                secondaryContainer: secondaryContainer,
                onPrimaryContainer: ink,
                onSurface: ink, onSurfaceVariant: ink,
                surfaceContainer: surfaceContainer.opacity(0),
                surfaceContainerLow: surfaceContainerLow,
                surfaceContainerLowest: surfaceContainerLowest,
                surfaceVariant: .clear,
                isDark: isDark, isGlass: isGlass, renderingMode: renderingMode,
                minimal: true, courseColorMarker: appearance.courseColorMarker,
                courseFillAlpha: 0
            )
        }
        let fillAlpha: Int? = appearance.backgroundAlpha < 255 ? appearance.backgroundAlpha : nil
        guard let customRgb = WidgetAppearanceCore.parseHexRgb(appearance.backgroundColorHex) else {
            // ← 无自定义底色: 主题底色 × alpha, surfaceVariant 同 alpha, 课程卡底随 alpha
            return WidgetScheme(
                bg: bg.opacity(alphaFraction), surface: surface,
                primary: primary, primaryContainer: primaryContainer.opacity(alphaFraction),
                secondaryContainer: secondaryContainer,
                onPrimaryContainer: onPrimaryContainer,
                onSurface: onSurface, onSurfaceVariant: onSurfaceVariant,
                surfaceContainer: surfaceContainer.opacity(alphaFraction),
                surfaceContainerLow: surfaceContainerLow,
                surfaceContainerLowest: surfaceContainerLowest,
                surfaceVariant: surfaceVariant.opacity(alphaFraction),
                isDark: isDark, isGlass: isGlass, renderingMode: renderingMode,
                minimal: false, courseColorMarker: appearance.courseColorMarker,
                courseFillAlpha: fillAlpha
            )
        }
        // ← 自定义底色: 深底 → 白向混合 (0.92/0.72/0.88/0.16), 浅底 → 黑向 (0.86/0.62/0.78/0.10)
        let customDark = WidgetAppearanceCore.isDarkBackground(customRgb)
        let target: UInt32 = customDark ? 0xFFFF_FFFF : 0xFF00_0000
        func blend(_ ratio: Double) -> Color {
            WidgetAppearanceCore.color(WidgetAppearanceCore.argb(
                WidgetAppearanceCore.blendRgb(from: customRgb, to: target, ratio: ratio)))
        }
        let ink = blend(customDark ? 0.92 : 0.86)
        let inkVariant = blend(customDark ? 0.72 : 0.62)
        let accent = blend(customDark ? 0.88 : 0.78)
        let btnBg = blend(customDark ? 0.16 : 0.10)
        return WidgetScheme(
            bg: WidgetAppearanceCore.color(customRgb).opacity(alphaFraction),
            surface: surface,
            primary: accent, primaryContainer: blend(customDark ? 0.20 : 0.14).opacity(alphaFraction),
            secondaryContainer: secondaryContainer,
            onPrimaryContainer: ink,
            onSurface: ink, onSurfaceVariant: inkVariant,
            surfaceContainer: blend(customDark ? 0.08 : 0.05).opacity(alphaFraction),
            surfaceContainerLow: surfaceContainerLow,
            surfaceContainerLowest: surfaceContainerLowest,
            surfaceVariant: btnBg.opacity(alphaFraction),
            isDark: customDark, isGlass: isGlass, renderingMode: renderingMode,
            minimal: false, courseColorMarker: appearance.courseColorMarker,
            courseFillAlpha: fillAlpha
        )
    }
}
