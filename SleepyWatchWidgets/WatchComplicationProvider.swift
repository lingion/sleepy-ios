// WatchComplicationProvider.swift — 表盘复杂功能 Timeline (2026-10 watch 伴侣 App)
// ← plan 阶段四: Timeline 在课程边界刷新; 数据源 = 手表本地 GRDB。
// applySnapshot 后主 app 调 WidgetCenter.shared.reloadAllTimelines() 触发重算
// (本 PR 在 WatchStore.applySnapshot 末尾补 reload)。
//
// 策略 (省电 + 与课程边界对齐, 不每分钟刷):
//   entry[0] = now, 显示当前「下一节」
//   之后每个开课时刻一条, 预先写入该时刻真实的下一节 (当天最后一节开课后为无课)
//   末条 = 次日 00:05, 写入次日首节 (跨日可能有课)
// policy=.atEnd: 最后一条到期后系统再调 getTimeline 续期; 续期时机由系统决定,
// 因此到期前的每个边界都不能依赖重新装载。

import WidgetKit
import SwiftUI

struct WatchComplicationEntry: TimelineEntry {
    let date: Date
    let next: WatchNextClass?
}

struct WatchComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchComplicationEntry {
        WatchComplicationEntry(date: Date(), next: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchComplicationEntry) -> Void) {
        let (_, next) = WatchComplicationData.load()
        completion(WatchComplicationEntry(date: Date(), next: next))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchComplicationEntry>) -> Void) {
        let now = Date()
        var entries = WatchComplicationData.timeline(now: now)
        let midnight = WatchTimelineSupport.nextMidnight(after: now)
        entries.append(WatchComplicationEntry(date: midnight,
                                              next: WatchComplicationData.load(now: midnight).next))
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}
