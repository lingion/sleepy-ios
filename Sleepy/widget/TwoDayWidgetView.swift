// TwoDayWidgetView.swift — ← TwoDayWidget.kt (Receiver + companion loadDataSync)
//   + WidgetBitmapRenderers.renderTwoDayRegular
// 最近两天 widget — 左右两栏并排, 中间竖直分隔。
// 选日语义 (← TwoDayWidget.kt loadDataSync, v1.0.61 对齐):
//   NORMAL → 今天 + 明天; NEAREST_BUSY_DAY → 最近两个未来有课日
//   (用户 2026-09-23 定稿: 11/2 + 12/2, 不再是 targetDate+1; 不足两日 →
//   targetDate + targetDate+1 兜底)。星期取课走 HolidayTransferHelper 调休映射,
//   灰显走 HolidayManager.shouldGrey (issue#44)。
//
// 对齐 原版本 定稿语义 (2dbad515 / 8c0fcbea / ab27230c / 895fe72f / f7e80c84):
//  1. 顶部「最近两天」标题行已删 (2dbad515), 直接以列标题起排;
//  2. 每列 FIXED 窗口独立 (今天列 TIME_WINDOW / 明天列 HEAD), 行高 36 / 行距 6 / 堆叠 3;
//  3. 每列「+N」胶囊恒画且各说各的 (合并求和禁回流), 上完/没课列显示「+0」;
//  4. ALL_DONE 列正文留空 —— 「无课程」文案不残留, 只剩列底「+0」标记 (ab27230c);
//  5. 三档同一渲染器 (原 renderTwoDay 已无 compact 分支), 2×2 靠窗口数学装 2 节;
//  6. 课程边界即刷新窗口 (f7e80c84 的 iOS 等价 = timeline entry 落在 end+1)。
//  7. forceScroll 条带 (WidgetScrollStore/ScrollStripService) = 原版本 专有宿主,
//     iOS 由列底「+N」胶囊等价承担 (平台差异, 非缺陷)。

import SwiftUI
import WidgetKit

struct TwoDayWidgetEntry: TimelineEntry {
    let date: Date
    let data: TwoDayData
    /// 该 entry 生效时刻的当日分钟 ← 课程边界锚点;nil = 不做时间窗截断
    var nowMin: Int? = nil
}

// MARK: - loadDataSync ← TwoDayWidgetReceiver.Companion.loadDataSync (v1.0.61 对齐)

/// TwoDay 专用装载器 — 与 WidgetDataLoaders.swift 的通用版不同, 本实现逐行对齐
/// 原版本 companion: resolve(appWidgetId) → NEAREST_BUSY_DAY 选两列日 (用户
/// 2026-09-23 定稿 11/2+12/2) → 调休映射星期 → 按日 semesterStatus → 灰显。
/// 原 runBlocking → iOS async (TimelineProvider completion 允许异步回调)。
enum TwoDayWidgetDataLoader {

    static func loadData(kind: String, now: Date = Date(), overrideTableId: Int64? = nil,
                         repository: ScheduleRepository? = nil,
                         groupResolved: Bool? = nil,
                         isWidgetProcess: Bool? = nil) async -> TwoDayData {
        // 自然日零点锚 (LocalDate.now()); 明天 = +1 自然日, 不用 86400 秒
        // 算术 (DST/时区下不保日界)
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let prefs = AppPrefs.shared
        // ← 原版本 TwoDayWidget.kt:184: isSystemDark 取 widget 宿主 Context 的
        //   uiMode 夜间标志; iOS 默认参数 false 会让 system 主题下 widget 永远浅色。
        let isDark = prefs.isDarkMode(isSystemDark: currentSystemDark())
        let themeKey = prefs.getThemeKey()
        let themeMode = prefs.getThemeMode()
        let fallback = TwoDayData(days: [], hasTable: false, isDark: isDark,
                                  themeKey: themeKey, themeMode: themeMode,
                                  containerUnavailable: WidgetLoader.containerUnavailable(groupResolved: groupResolved,
                                                                                          isWidgetProcess: isWidgetProcess))
        guard let source = await WidgetWeekDataLoader.resolve(kind, repository: repository, now: now,
                                                              overrideTableId: overrideTableId) else {
            return fallback
        }
        let table = source.table
        let dates: [Date]
        if source.display.status == .nearestBusyDay {
            // 两列 = 最近两个未来有课日 (用户 2026-09-23 定稿: 11/2 + 12/2, 不再是
            // targetDate+1 的日历相邻日); 无第二个有课日 → 该列保持 targetDate+1 的
            // 日历顺序, 与「无课显示日历相邻」旧语义对齐。
            let nearest = WeekDisplayResolver.findNearestBusyDays(
                startDate: table.startDate,
                actualWeek: source.display.actualWeek,
                maxWeek: table.maxWeek,
                today: source.display.today,
                courses: source.courses,
                count: 2,
                transfers: source.transfers,
                civilDates: true
            ).map { source.localDate(onCivilDay: $0) }
            let anchor = source.resolvedToday(today)
            dates = nearest.count >= 2
                ? Array(nearest.prefix(2))
                : [anchor, cal.date(byAdding: .day, value: 1, to: anchor) ?? anchor]
        } else {
            dates = [today, cal.date(byAdding: .day, value: 1, to: today) ?? today]
        }
        let status = source.semesterStatus(onDisplayDate: dates.first ?? today, usesTransfer: true)
        // ← 原版本 L210-219: 取课 source.coursesOn(date) (调休按日期反向查, 学期外
        // 由 coursesForDate 内部清空; 审计 [A]-2 修复 — 旧 effectiveDayOfWeek 正向
        // 映射周次不随 source 日反解、补班日取错课), dayOfWeek 取自然星期。
        var days: [DayData] = []
        for date in dates {
            let courses = source.coursesOnDisplayDate(date)
            days.append(DayData(date: date, dayOfWeek: DateUtils.todayDayOfWeek(today: date),
                                courses: courses,
                                timeJson: source.table(onDisplayDate: date).timeJson,
                                isGrey: await HolidayManager.shouldGrey(source.civilDay(onDisplayDate: date), tableId: table.id)))
        }
        return TwoDayData(days: days, hasTable: true, isDark: isDark, themeKey: themeKey,
                          themeMode: themeMode,
                          semesterStatus: days.contains(where: { !$0.courses.isEmpty }) ? .inRange : status,
                          weekDisplayStatus: source.display.status)
    }
}

struct TwoDayWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> TwoDayWidgetEntry {
        WidgetArchiveLog.append(kind: "TwoDayWidgetRV", family: context.family.description, result: "success")
        // 占位脸不读 DB (与 WeekListWidgetProvider.placeholder 同规): WidgetKit gallery 不能等
        //   async,而旧同步装载 (WidgetDataLoaders.TwoDayWidgetLoader) 是 v1.0.61 前的错位实现
        //   —— 写死 today/+86400、星期走 DateUtils.todayDayOfWeek 无调休映射、isGrey 恒 false、
        //   无 weekDisplayStatus, gallery 里会露出与真实档不一致的脸。真实数据 snapshot/timeline 到达。
        return TwoDayWidgetEntry(date: Date(),
                                 data: TwoDayData(days: [], hasTable: false, isPlaceholder: true),
                                 nowMin: WidgetWindows.nowMinutes(Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (TwoDayWidgetEntry) -> Void) {
        WidgetArchiveLog.append(kind: "TwoDayWidgetRV", family: context.family.description, result: "success")
        Task {
            let now = Date()
            let data = await TwoDayWidgetDataLoader.loadData(kind: "TwoDayWidgetRV")
            completion(TwoDayWidgetEntry(date: now, data: data, nowMin: WidgetWindows.nowMinutes(now)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TwoDayWidgetEntry>) -> Void) {
        Task {
            let timeline = await Self.timeline(familyDescription: context.family.description)
            completion(timeline)
        }
    }

    static func timeline(familyDescription: String,
                         overrideTableId: Int64? = nil) async -> Timeline<TwoDayWidgetEntry> {
        let now = Date()
        let data = await TwoDayWidgetDataLoader.loadData(kind: "TwoDayWidgetRV", now: now,
                                                         overrideTableId: overrideTableId)
        // 次日 00:05 换日 (今天/明天窗口滚动)
        let cal = DateUtils.isoCalendar
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(3600)
        let refresh = cal.date(bySettingHour: 0, minute: 5, second: 0, of: tomorrow) ?? tomorrow
        let rolloverLimit = WidgetBoundaryScheduler.nextRefresh(after: now)
        let rollover = WidgetBoundaryScheduler.nearestBusyRolloverDate(days: data.days, from: now)
            .flatMap { $0 < rolloverLimit ? $0 : nil }
        let nextData: TwoDayData?
        if let rollover {
            nextData = await TwoDayWidgetDataLoader.loadData(kind: "TwoDayWidgetRV", now: rollover,
                                                             overrideTableId: overrideTableId)
        } else {
            nextData = nil
        }
        let entries = timelineEntries(data: data, nextData: nextData, rollover: rollover,
                                      from: now, refresh: rolloverLimit)
        WidgetArchiveLog.append(kind: "TwoDayWidgetRV", family: familyDescription, result: "success")
        return Timeline(entries: entries, policy: .after(refresh))
    }

    static func timelineEntries(data: TwoDayData, from now: Date,
                                before limit: Date = .distantFuture) -> [TwoDayWidgetEntry] {
        var entries = [TwoDayWidgetEntry(date: now, data: data, nowMin: WidgetWindows.nowMinutes(now))]
        // ← WidgetBoundaryScheduler: 今天列每节课下课的下一分钟一颗边界,窗口跟着前移
        //   (NEAREST_BUSY_DAY 选日下两列都不是今天 → 天然无边界, 与 原版本 同语义)
        if let today = data.days.first(where: { $0.isToday }),
           data.hasTable, data.semesterStatus == .inRange {
            for at in WidgetWindows.boundaryDates(courses: today.courses, timeJson: today.timeJson, from: now)
                where at < limit {
                entries.append(TwoDayWidgetEntry(date: at, data: data, nowMin: WidgetWindows.nowMinutes(at)))
            }
        }
        return entries
    }

    static func timelineEntries(data: TwoDayData, nextData: TwoDayData?,
                                rollover: Date?, from now: Date,
                                refresh: Date) -> [TwoDayWidgetEntry] {
        guard let rollover, rollover < refresh, let nextData,
              nextData.weekDisplayStatus == .nearestBusyDay else {
            return timelineEntries(data: data, from: now, before: refresh)
        }
        return timelineEntries(data: data, from: now, before: rollover)
            + timelineEntries(data: nextData, from: rollover, before: refresh)
    }

}

#if compiler(>=5.9)
@available(iOS 17.0, *)
struct TwoDayIntentWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TwoDayWidgetEntry {
        TwoDayWidgetProvider().placeholder(in: context)
    }

    func snapshot(for configuration: SelectTimetableIntent, in context: Context) async -> TwoDayWidgetEntry {
        WidgetArchiveLog.append(kind: "TwoDayWidgetRV", family: context.family.description, result: "success")
        let now = Date()
        let data = await TwoDayWidgetDataLoader.loadData(kind: "TwoDayWidgetRV", now: now,
                                                         overrideTableId: configuration.timetable?.databaseID)
        return TwoDayWidgetEntry(date: now, data: data, nowMin: WidgetWindows.nowMinutes(now))
    }

    func timeline(for configuration: SelectTimetableIntent, in context: Context) async -> Timeline<TwoDayWidgetEntry> {
        await TwoDayWidgetProvider.timeline(familyDescription: context.family.description,
                                            overrideTableId: configuration.timetable?.databaseID)
    }
}

@available(iOS 17.0, *)
struct TwoDayIntentWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TwoDayWidgetRV", intent: SelectTimetableIntent.self,
                               provider: TwoDayIntentWidgetProvider()) { entry in
            TwoDayWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(L10n.format("widget_twoday_label"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .sleepyContentMarginsDisabled()
    }
}
#endif

/// Horizontal budgets are shared by every family and by the live gallery face.
/// The separator occupies its own slot; neither column may draw into its gutter.
struct TwoDayWidgetColumnLayout {
    static let outerPadding: CGFloat = 12
    let contentWidth: CGFloat
    let columnWidth: CGFloat
    let dividerWidth: CGFloat
    let dividerInset: CGFloat
    var separatorWidth: CGFloat { dividerWidth + dividerInset * 2 }

    init(containerWidth: CGFloat, columnCount: Int) {
        let width = containerWidth.isFinite ? max(containerWidth, 0) : 0
        contentWidth = max(width - Self.outerPadding * 2, 0)
        let count = max(columnCount, 0)
        if count > 1 {
            let separatorBudget = contentWidth / CGFloat(count - 1)
            dividerWidth = min(1, separatorBudget)
            dividerInset = min(WidgetRowGeometry.twoDayRowGap,
                               max((separatorBudget - dividerWidth) / 2, 0))
        } else {
            dividerWidth = 0
            dividerInset = 0
        }
        columnWidth = count > 0
            ? max((contentWidth - CGFloat(max(count - 1, 0)) *
                   (dividerWidth + dividerInset * 2)) / CGFloat(count), 0)
            : 0
    }
}

// MARK: - View ← renderTwoDayRegular

struct TwoDayWidgetEntryView: View {
    @Environment(\.widgetFamily) var widgetFamily
    @Environment(\.sleepyWidgetGalleryFamily) private var galleryFamily
    @Environment(\.colorScheme) private var widgetColorScheme
    @Environment(\.colorSchemeContrast) private var widgetContrast
    @Environment(\.sleepyWidgetAppearanceOverride) private var appearanceOverride
    let entry: TwoDayWidgetEntry

    var body: some View {
        // iOS 26 「透明/着色」样式探测 (← WidgetBackgroundCompat): glass 态配色换白 alpha
        WidgetGlassModeContent { mode in
            content(renderingMode: mode)
        }
        .widgetURL(URL(string: "sleepy://open"))
    }

    @ViewBuilder
    private func content(renderingMode: SleepyWidgetRenderingMode) -> some View {
        let data = entry.data
        let isDark = effectiveWidgetIsDark(themeMode: data.themeMode, snapshotIsDark: data.isDark, envScheme: widgetColorScheme)
        // v1.1.0 #510: 逐 kind 外观 (预览注入优先)
        let appearance = resolvedWidgetAppearance(kind: "TwoDayWidgetRV", override: appearanceOverride)
        let s = resolveWidgetScheme(themeKey: data.themeKey, isDark: isDark, renderingMode: renderingMode,
                                    increasedContrast: widgetContrast == .increased)
            .applyingAppearance(appearance)
        let showCapsule = appearance?.showRemainingCourseCapsule ?? true
        let prefs = AppPrefs.shared
        let colorless = prefs.isWidgetColorless()
        let displayMode = prefs.getDisplayMode()
        let showDate = prefs.isShowDate()
        // issue#26: widget 全局一档别名开关
        let useAlias = prefs.isWidgetUseAlias()
        let tier = WidgetLayoutTier(family: galleryFamily ?? widgetFamily)
        // 时间窗只作用在「今天」列 (WidgetWindows.twoDay 内按 day.isToday 判定)
        let nowMin = entry.nowMin

        return GeometryReader { proxy in
            let wins = Self.twoDayWindows(data: data, heightDp: proxy.size.height, tier: tier,
                                          nowMin: nowMin, showCapsule: showCapsule)
            let columns = TwoDayWidgetColumnLayout(containerWidth: proxy.size.width,
                                                   columnCount: data.days.count)
            VStack(alignment: .leading, spacing: 0) {
                if !data.hasTable || data.days.isEmpty {
                    Text(L10n.format(WidgetEmptyState.titleKey(for: data)))
                        .font(.system(size: 15))
                        .foregroundColor(s.onSurface)
                    Spacer(minLength: 0)
                } else if data.semesterStatus != .inRange {
                    // ★ 学期外: 状态标题 + 提示行, 不渲染课程
                    Text(data.semesterStatus == .beforeStart
                         ? L10n.format("semester_not_started")
                         : L10n.format("semester_ended"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(s.onSurface)
                        .padding(.bottom, 4) // 底部前进量 ≈22 (15pt 行高≈18 + 4) ← 原 y+=22f
                    Text(L10n.format("today_semester_out_hint"))
                        .font(.system(size: 11))
                        .foregroundColor(s.onSurfaceVariant)
                    Spacer(minLength: 0)
                } else {
                    // The divider has a real layout slot with equal clear space on both sides.
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(data.days.enumerated()), id: \.offset) { colIdx, day in
                            if colIdx > 0 {
                                Rectangle()
                                    .fill(s.onSurfaceVariant.opacity(0.125))
                                    .frame(width: columns.dividerWidth)
                                    .frame(width: columns.separatorWidth)
                            }
                            TwoDayColumn(day: day, scheme: s, colorless: colorless,
                                         displayMode: displayMode, showDate: showDate,
                                         window: colIdx < (wins?.count ?? 0) ? wins?[colIdx] : nil,
                                         useAlias: useAlias, showCapsule: showCapsule)
                                .frame(width: columns.columnWidth, alignment: .topLeading)
                                .clipped()
                        }
                    }
                }
            }
            .padding(TwoDayWidgetColumnLayout.outerPadding)  // 与窗口扣减 44 同源
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sleepyWidgetBackground { s.bg }
    }

    /// ← TwoDayWidget.computeTwoDayWindows: 每列独立窗口; 无课表/学期外/两天全空 → nil
    /// showCapsule=false → footerH=0 (← computeTwoDayWindowInputs: 胶囊关闭时
    /// 页脚不占正文预算, 窗口填满模式, 溢出仍计数但不画胶囊)。
    static func twoDayWindows(data: TwoDayData, heightDp: CGFloat, tier: WidgetLayoutTier,
                              nowMin: Int?, showCapsule: Bool = true) -> [WidgetWindowCore.WindowResult]? {
        guard data.hasTable, !data.days.isEmpty,
              data.semesterStatus == .inRange,
              data.days.contains(where: { !$0.courses.isEmpty }) else { return nil }
        return WidgetWindows.twoDay(days: data.days, heightDp: heightDp, tier: tier, nowMin: nowMin,
                                    footerH: showCapsule ? WidgetWindowCore.footerHDp : 0)
    }
}

private struct TwoDayColumn: View {
    @Environment(\.sleepyWidgetGalleryDate) private var galleryDate
    let day: DayData
    let scheme: WidgetScheme
    let colorless: Bool
    let displayMode: String
    let showDate: Bool
    /// 本列 FIXED 窗口;nil = 无窗口 (整列直排, 由容器裁切)
    let window: WidgetWindowCore.WindowResult?
    /// issue#26: widget 场景别名 — 透传给课程胶囊
    let useAlias: Bool
    /// ← v1.1.0 showRemainingCourseCapsule: false 时列底「+N」胶囊不画
    var showCapsule: Bool = true

    var body: some View {
        let s = scheme
        let rows = window?.visible.map(\.row)
            ?? ConflictLayoutEngine.weekLaneRows(day.courses, timeJson: day.timeJson)

        return VStack(alignment: .leading, spacing: 0) {
            // 列标题: 今天/明天/星期 + 日期(★ showDate=false 时隐藏)
            HStack(alignment: .firstTextBaseline, spacing: 6) { // 安卓日期间隔 titleW+6dp
                Text(title)
                    .font(.system(size: 12, weight: .bold))  // 列标题 12 ← 原:1370 12f
                    .foregroundColor(s.primary)
                if showDate {
                    // MM-dd ← 原版本 :1376 画 day.dayLabel (DateUtils.shortDate = "MM-dd",
                    // 非 shortDateSlash M/d)
                    Text(day.dayLabel)
                        .font(.system(size: 10))
                        .foregroundColor(s.onSurfaceVariant)
                }
            }
            .widgetMinimalShadow(s.minimal)
            .padding(.top, 0.5)  // 安卓标题基线 listTop+12 (字形顶≈+3.5)
            .padding(.bottom, 5) // 课程起点 listTop+20

            if day.courses.isEmpty {
                Text(L10n.format("no_course"))
                    .font(.system(size: 11))
                    .foregroundColor(s.onSurfaceVariant)
            } else if window?.status == .allDone {
                // ← ab27230c: 全上完 → 整列留空, 「无课程」文案不残留, 只剩列底「+0」
                EmptyView()
            } else {
                // ★ WidgetKit 不支持 ScrollView 归档: 窗口外的课由列底「+N」报告
                VStack(spacing: WidgetRowGeometry.twoDayRowGap) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        WidgetCourseRowView(row: row, allCourses: day.courses, timeJson: day.timeJson,
                                            scheme: s, colorless: colorless,
                                            displayMode: displayMode, useAlias: useAlias,
                                            isGrey: day.isGrey,
                                            rowHeight: WidgetRowGeometry.twoDayRowH,
                                            fontSizeSp: 10, laneFontSizeSp: 9)
                    }
                }
                // 列内课程块顶对齐 (窗口装不满时不留中部空隙)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // ← drawCourse(greyAlpha 0x99): 节假日/周末灰显整列课卡降透明度 (issue#44)
                //   strikethrough 样式在 WidgetCourseCard 文字层 (isGrey 已接线, 与删除线合取)
                .opacity(day.isGrey ? 153.0 / 255.0 : 1)
            }
            Spacer(minLength: 0)
            // ← 8c0fcbea / ab27230c: 每列「+N」恒画 (含「+0」), 各列独立计数, 不可点
            // 原 pillW = min(textWidth+16, colW), 居中在各列真实宽度内。
            // ← v1.1.0 showRemainingCourseCapsule=false: 胶囊隐藏 (高度随视图回收)。
            WidgetFooterCapsule(
                text: showCapsule ? window.map { WidgetWindowCore.capsuleText(hidden: $0.hiddenAheadCourses) } : nil,
                scheme: s)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

    }

    private var title: String {
        // ← 原版本 :1373-77: 仅 isToday/明天/星期 三分支, 无跳转态标题
        // (NEAREST_BUSY_DAY 只换日期列内容, 标题保持星期口径)
        if let referenceDate = galleryDate {
            if DateUtils.isDateToday(day.date, referenceDate) { return L10n.format("today_today") }
            if DateUtils.isDateToday(day.date, Calendar.isoAddDays(referenceDate, 1)) {
                return L10n.format("tomorrow")
            }
        } else {
            if day.isToday { return L10n.format("today_today") }
            if day.isTomorrow { return L10n.format("tomorrow") }
        }
        return day.dayName
    }
}

struct TwoDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TwoDayWidgetRV", provider: TwoDayWidgetProvider()) { entry in
            TwoDayWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(L10n.format("widget_twoday_label"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .sleepyContentMarginsDisabled()
    }
}
