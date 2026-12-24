// WidgetScrollStore.swift — ← widget/WidgetScrollCore.kt + WidgetScrollStore.kt
// 原强制滚动开关的存储壳。iOS 无 RemoteViews 滚动条带, 界面与渲染都不读取本值;
// 仅保留读写, 供备份与迁移原样携带 widget_scroll_prefs。
//
// 键为 widget kind (iOS 无稳定实例 ID, 与 WidgetBindingStore 粒度一致)。

import Foundation

/// Per-widget 滚动偏好存储 (← WidgetScrollStore + WidgetScrollCore)。
enum WidgetScrollStore {
    /// ← PREFS_NAME("widget_scroll_prefs") + ".json" 后缀
    private static let fileName = "widget_scroll_prefs.json"
    /// ← WidgetScrollCore.key("scroll_$id") → "scroll_$kind"
    private static let keyPrefix = "scroll"

    private static func storeURL() -> URL {
        AppGroupResolver.sharedDirectory().appendingPathComponent(fileName)
    }

    /// 读取 kind -> Bool 全量映射 (坏文件/不存在 = 空)
    private static func loadAll() -> [String: Bool] {
        guard let data = try? Data(contentsOf: storeURL()),
              let map = try? JSONDecoder().decode([String: Bool].self, from: data) else {
            return [:]
        }
        return map
    }

    private static func saveAll(_ map: [String: Bool]) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        try? data.write(to: storeURL(), options: .atomic)
    }

    private static func makeKey(_ kind: String) -> String {
        "\(keyPrefix)_\(kind)"
    }

    /// 显式值; nil = 从未设置 (调用方按迁移语义回退旧全局)。← WidgetScrollCore.read
    static func read(_ kind: String) -> Bool? {
        loadAll()[makeKey(kind)]
    }

    /// ← WidgetScrollCore.write
    static func write(_ kind: String, _ enabled: Bool) {
        var map = loadAll()
        map[makeKey(kind)] = enabled
        saveAll(map)
    }

    /// ← WidgetScrollCore.delete (iOS 无 onDeleted 回调; 残键惰性无害)
    static func remove(_ kind: String) {
        var map = loadAll()
        map.removeValue(forKey: makeKey(kind))
        saveAll(map)
    }
}
