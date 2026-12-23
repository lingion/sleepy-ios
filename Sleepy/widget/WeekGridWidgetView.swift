// WeekGridWidgetView.swift — ← WeekGridWidgetProvider.kt (v19 网格 + v21 竖排课名)
// 本周课表(网格) widget — 视觉复刻 CourseTableView: 圆角卡片 + gap + today 高亮 + 课名竖排居中。
//
// Canvas bitmap → SwiftUI 网格(平台差异表#5);布局参数逐项对齐:
// outerPad 6 / headH 56 / timeW 40 / gapH 1.5 / gapW 2.5 / 卡片圆角 10 / 容器圆角 18。
// v21 竖排(直书): token 化课名 — CJK 直立 / Latin run≥2 整组旋转90° / 标点按方案A'/B。

import SwiftUI
import WidgetKit

enum WeekGridWidgetLayout {
    /// Android's default SMALL uses Today; larger WidgetKit families use a grid.
    /// Its 150dp resize upgrade cannot be copied to iOS's fixed family canvases.
    static func usesTodayFace(family: WidgetFamily, width _: CGFloat) -> Bool {
        family == .systemSmall
    }
}

struct WeekGridWidgetEntry: TimelineEntry {
    let date: Date
    let data: WeekData

    var minimumTodayEntry: TodayWidgetEntry {
        TodayWidgetEntry(date: date,
                         data: WidgetCompactHelpers.weekGridMinimumTodayData(data, today: date),
                         nowMin: WidgetWindows.nowMinutes(date))
    }
}

struct WeekGridWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekGridWidgetEntry {
        WidgetArchiveLog.append(kind: "WeekGridWidgetV19", family: context.family.description, result: "success")
        // 占位脸不读 DB (异步装载不能同步等); 真实数据在 snapshot/timeline 到达。
        return WeekGridWidgetEntry(date: Date(), data: WeekData(days: [], hasTable: false, isPlaceholder: true))
    }

    func getSnapshot(in context: Context, completion: @escaping (WeekGridWidgetEntry) -> Void) {
        WidgetArchiveLog.append(kind: "WeekGridWidgetV19", family: context.family.description, result: "success")
        Task {
            let data = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19")
            completion(WeekGridWidgetEntry(date: Date(), data: data))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekGridWidgetEntry>) -> Void) {
        Task {
            let timeline = await Self.timeline(family: context.family, width: context.displaySize.width,
                                               familyDescription: context.family.description)
            completion(timeline)
        }
    }

    static func timeline(family: WidgetFamily, width: CGFloat, familyDescription: String,
                         overrideTableId: Int64? = nil) async -> Timeline<WeekGridWidgetEntry> {
        let now = Date()
        let data = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19", now: now,
                                                           overrideTableId: overrideTableId)
        let refresh = WidgetBoundaryScheduler.nextRefresh(after: now)
        let rollover = WidgetBoundaryScheduler.nearestBusyRolloverDate(days: data.days, from: now)
            .flatMap { $0 < refresh ? $0 : nil }
        let nextData: WeekData?
        if let rollover {
            nextData = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19", now: rollover,
                                                               overrideTableId: overrideTableId)
        } else {
            nextData = nil
        }
        let entries = timelineEntries(data: data, nextData: nextData, rollover: rollover,
                                      family: family, width: width, from: now)
        WidgetArchiveLog.append(kind: "WeekGridWidgetV19", family: familyDescription, result: "success")
        return Timeline(entries: entries, policy: .after(refresh))
    }

    static func timelineEntries(data: WeekData, family: WidgetFamily, width: CGFloat,
                                from date: Date) -> [WeekGridWidgetEntry] {
        let current = WeekGridWidgetEntry(date: date, data: data)
        let today = current.minimumTodayEntry.data
        guard WeekGridWidgetLayout.usesTodayFace(family: family, width: width), today.hasTable, today.isToday,
              today.semesterStatus == .inRange else { return [current] }
        let refresh = WidgetBoundaryScheduler.nextRefresh(after: date)
        let boundaries = WidgetWindows.boundaryDates(courses: today.courses, timeJson: today.timeJson, from: date)
            .filter { $0 < refresh }
        return [current] + boundaries.map { WeekGridWidgetEntry(date: $0, data: data) }
    }

    static func timelineEntries(data: WeekData, nextData: WeekData?, rollover: Date?,
                                family: WidgetFamily, width: CGFloat,
                                from date: Date) -> [WeekGridWidgetEntry] {
        let refresh = WidgetBoundaryScheduler.nextRefresh(after: date)
        let base = timelineEntries(data: data, family: family, width: width, from: date)
        guard let rollover, rollover < refresh, let nextData,
              nextData.weekDisplayStatus == .nearestBusyDay else {
            return base
        }
        return base.filter { $0.date < rollover }
            + timelineEntries(data: nextData, family: family, width: width, from: rollover)
                .filter { $0.date < refresh }
    }
}

#if compiler(>=5.9)
@available(iOS 17.0, *)
struct WeekGridIntentWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeekGridWidgetEntry {
        WeekGridWidgetProvider().placeholder(in: context)
    }

    func snapshot(for configuration: SelectTimetableIntent, in context: Context) async -> WeekGridWidgetEntry {
        WidgetArchiveLog.append(kind: "WeekGridWidgetV19", family: context.family.description, result: "success")
        let data = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19",
                                                           overrideTableId: configuration.timetable?.databaseID)
        return WeekGridWidgetEntry(date: Date(), data: data)
    }

    func timeline(for configuration: SelectTimetableIntent, in context: Context) async -> Timeline<WeekGridWidgetEntry> {
        await WeekGridWidgetProvider.timeline(family: context.family, width: context.displaySize.width,
                                              familyDescription: context.family.description,
                                              overrideTableId: configuration.timetable?.databaseID)
    }
}

@available(iOS 17.0, *)
struct WeekGridIntentWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WeekGridWidgetV19", intent: SelectTimetableIntent.self,
                               provider: WeekGridIntentWidgetProvider()) { entry in
            WeekGridWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(L10n.format("widget_week_grid_label"))
        .supportedFamilies(WeekGridWidget.supportedFamilies)
        .sleepyContentMarginsDisabled()
    }
}
#endif

// MARK: - View ← renderBitmap

struct WeekGridWidgetEntryView: View {
    let entry: WeekGridWidgetEntry
    @Environment(\.widgetFamily) private var widgetFamily
    @Environment(\.sleepyWidgetGalleryFamily) private var galleryFamily
    @Environment(\.colorScheme) private var widgetColorScheme
    @Environment(\.sleepyWidgetAppearanceOverride) private var appearanceOverride

    var body: some View {
        // iOS 26 「透明/着色」样式探测 (← WidgetBackgroundCompat): glass 态配色换白 alpha;
        // systemSmall 始终使用默认小档 Today 脸；中/大档保留完整网格。
        WidgetGlassModeContent { mode in
            GeometryReader { geometry in
                if WeekGridWidgetLayout.usesTodayFace(family: galleryFamily ?? widgetFamily,
                                                       width: geometry.size.width) {
                    WeekGridMinimumTodayFace(entry: entry)
                        // v1.1.0 #510: 最小档复用 Today 渲染器, 但外观键 = 本 kind
                        // (← todayData.copy(appearance = data.appearance)), 注入避免读 Today 键。
                        // ★ 恒非 nil (read 缺记录回默认): 注入 nil 会让 Today 脸回读
                        // TodayWidgetRV 自己的键 = 跨 kind 泄漏; Today 脸默认外观
                        // (100% 主题) 视觉零回归, 与网格容器底的 surfaceContainer 问题无关。
                        .environment(\.sleepyWidgetAppearanceOverride,
                                     appearanceOverride ?? WidgetAppearanceStore.read("WeekGridWidgetV19"))
                } else {
                    gridBody(renderingMode: mode)
                }
            }
        }
        .widgetURL(URL(string: "sleepy://open"))
    }

    // ← 常规/中大尺寸: 网格渲染(冲突分栏走 ConflictLayoutEngine.gridDayLanes)
    @ViewBuilder
    private func gridBody(renderingMode: SleepyWidgetRenderingMode) -> some View {
        // today 高亮铺满整个 body, 分隔线跨全列, 三行表头墨迹可越出时间列 —
        // 全部在 body 层用画布坐标绝对定位 (复刻 原版本 Canvas 绘制顺序)
        WeekGridBody(data: entry.data, layout: WeekGridBody.GridLayout(), renderingMode: renderingMode)
    }
}

/// Canvas day headings may extend beyond a narrow column; only the widget clips them.
struct WeekGridDayHeader: View {
    let dayName: String
    let subtitle: String
    let width: CGFloat
    let height: CGFloat
    let isToday: Bool
    let scheme: WidgetScheme
    /// ← renderBitmap 日头: 文字走外观派生 scheme, 卡底走 bgSurface/bgToday
    /// (无外观时 bgSurface = 主题 surface, bgToday = 主题 primaryContainer)。
    /// nil = 旧调用口径, 卡底用 scheme 自身 (WidgetFaceGeometryTests 参照渲染)。
    var surfaceFill: Color? = nil
    var todayFill: Color? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            WidgetBaselineText(text: Text(dayName)
                .font(.system(size: min(max(height * 0.24, 9), 13), weight: .bold))
                .foregroundColor(isToday ? scheme.primary : scheme.onSurface),
                width: width, height: height, baseline: height * 0.4,
                allowsHorizontalOverflow: true)
            WidgetBaselineText(text: Text(subtitle)
                .font(.system(size: min(max(height * 0.18, 7), 10)))
                .foregroundColor(scheme.onSurfaceVariant),
                width: width, height: height, baseline: height * 0.72,
                allowsHorizontalOverflow: true)
        }
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(isToday ? (todayFill ?? scheme.primaryContainer)
                          : (surfaceFill ?? scheme.surface)))
    }
}

// MARK: - 网格主体 ← renderBitmap 主体段

private struct WeekGridBody: View {
    @Environment(\.sleepyWidgetGalleryDate) private var galleryDate
    /// 渲染层常量 (← dp() 同参数)
    struct GridLayout {
        let outerPad: CGFloat = 6
        let headH: CGFloat = 56
        let gapH: CGFloat = 1.5
        let gapW: CGFloat = 2.5
        /// 原版本: timeW = if (widgetHeaderHideTime) dp(36f) else dp(40f)
        func timeWForHideTime(_ hideTime: Bool) -> CGFloat { hideTime ? 36 : 40 }
    }

    let data: WeekData
    let layout: GridLayout
    /// iOS 26 「透明/着色」样式 (← WeekGridWidgetEntryView 探测) — glass 态配色换白 alpha
    let renderingMode: SleepyWidgetRenderingMode
    @Environment(\.colorScheme) private var widgetColorScheme
    @Environment(\.colorSchemeContrast) private var widgetContrast
    @Environment(\.sleepyWidgetAppearanceOverride) private var appearanceOverride

    var body: some View {
        let isDark = effectiveWidgetIsDark(themeMode: data.themeMode, snapshotIsDark: data.isDark,
                                            envScheme: widgetColorScheme)
        let base = resolveWidgetScheme(themeKey: data.themeKey, isDark: isDark, renderingMode: renderingMode,
                                       increasedContrast: widgetContrast == .increased)
        // v1.1.0 #510 (← WeekGridWidgetProvider.renderBitmap appearanceScheme 段):
        // bgSurface/bgContainer/fgPrimary/fgOnSurface/fgOnSurfaceVar 走外观派生;
        // bgToday/gridLine/unifiedCourseBg 保持主题原值 → 拆两份 scheme。
        let appearance = resolvedWidgetAppearance(kind: "WeekGridWidgetV19", override: appearanceOverride)
        let s = base.applyingAppearance(appearance)
        let colorless = AppPrefs.shared.isWidgetColorless()
        let referenceDate = galleryDate ?? Date()
        // issue#22: 同名课程多地点 — 跨天汇总 course 全集, 传取色入口做 AUTO/CUSTOM 按行判
        let allCourses = data.days.flatMap { $0.courses }
        // issue#26: widget 全局一档别名开关 — 字号预算与绘制用同一个名字
        let useAlias = AppPrefs.shared.isWidgetUseAlias()

        // ── 数据 ── (← 原版本: allSlots = timeSlotsFor(timeJson); slots = allSlots.take(maxNode))
        let timeJson = data.days.first?.timeJson ?? ""
        let allSlots = TimeTableUtils.timeSlotsFor(timeJson: timeJson)
        let maxNode = max((allCourses.map { $0.startNode + $0.step - 1 }.max() ?? allSlots.count), 1)
        let slots = Array(allSlots.prefix(maxNode))
        let sortedDays = data.visibleDays.sorted()
        let dayCount = min(max(sortedDays.count, 1), 7)

        // ── 表头设置 (v1.0.60) ──
        let hideTime = AppPrefs.shared.isPeriodHeaderHideTime()
        let headerLayout = AppPrefs.shared.getPeriodHeaderLayout()
        let headerStyle = AppPrefs.shared.getPeriodHeaderStyle()
        let showX = AppPrefs.shared.isPeriodHeaderShowX()
        let showSeparators = AppPrefs.shared.isGridShowSeparators()
        let longBreakSpacing = AppPrefs.shared.isGridLongBreakSpacing()

        VStack(spacing: 0) {
            // ★ 空状态: 无课表时占位提示, 不渲染空白网格
            // ★ 学期后课程被清空 → 落到这分支; 学期状态文案优先于"去创建课表"
            if !data.hasTable || data.days.isEmpty || data.days.allSatisfy({ $0.courses.isEmpty }) {
                GeometryReader { geometry in
                    let title = data.semesterStatus == .inRange
                        ? L10n.format(WidgetEmptyState.titleKey(for: data))
                        : L10n.format(data.semesterStatus == .beforeStart
                                      ? "semester_not_started" : "semester_ended")
                    let hint = L10n.format(data.semesterStatus == .inRange
                                           ? "widget_open_sleepy" : "today_semester_out_hint")
                    ZStack(alignment: .topLeading) {
                        WidgetBaselineText(text: Text(title)
                            .font(.system(size: 15, weight: .bold)).foregroundColor(s.onSurface),
                            width: geometry.size.width, height: geometry.size.height,
                            baseline: geometry.size.height / 2 - 8)
                        WidgetBaselineText(text: Text(hint)
                            .font(.system(size: 11)).foregroundColor(s.onSurfaceVariant),
                            width: geometry.size.width, height: geometry.size.height,
                            baseline: geometry.size.height / 2 + 12)
                    }
                }
            } else {
                GeometryReader { geo in
                    let ctx = Self.makeContext(
                        geo: geo, layout: layout, slots: slots,
                        allCourses: allCourses, maxNode: maxNode, dayCount: dayCount,
                        hideTime: hideTime, longBreakSpacing: longBreakSpacing,
                        timeJson: timeJson, useAlias: useAlias,
                        headerLayout: headerLayout, headerStyle: headerStyle, showX: showX)
                    let timeW = ctx.timeW
                    let headH = layout.headH
                    let dayW = ctx.dayW

                    // ★ 单一画布 (renderBitmap 一张位图): header 与 body 同
                    //   原点、同 ctx.colX 几何源。此前两行分属 VStack 两个独立布局盒,
                    //   header 盒被重新居中 → 列头恒右偏 ~6pt 与课程列错位
                    //   (用户 2026-10-28「网格视图纵向没对齐」)。
                    ZStack(alignment: .topLeading) {
                        // ← renderBitmap bgSurface/bgToday (WeekGridWidgetProvider.kt:227/229):
                        // 角落与日头卡底 — 有外观走外观 bg, 无外观 = 主题 surface /
                        // primaryContainer 原值 (日头 today 高亮不吃自定义底色)。
                        let bgSurface = appearance != nil ? s.bg : base.surface
                        let bgToday = base.primaryContainer

                        // ── Header (Day labels) ──
                        ZStack(alignment: .topLeading) {
                            // time column 角落 (x=0 宽 timeW — 与 body 时间列同位)
                            ZStack {
                                RoundedRectangle(cornerRadius: 14)
                                    .fill(bgSurface)
                                // ★ 学期前(课照常显示供预习): 角落画学期状态, 用户知道现在学期没开始
                                if data.semesterStatus == .beforeStart {
                                    WidgetBaselineText(text: Text(L10n.format("semester_not_started"))
                                        .font(.system(size: min(max(headH * 0.16, 6), 9)))
                                        .foregroundColor(s.onSurfaceVariant),
                                        width: timeW, height: headH, baseline: headH * 0.6)
                                }
                            }
                            .frame(width: timeW, height: headH)
                            ForEach(Array(sortedDays.enumerated()), id: \.element) { idx, dow in
                                let dayData = data.days.first { $0.dayOfWeek == dow }
                                let isToday = WidgetFaceGeometry.isToday(dayData, referenceDate: referenceDate)
                                let count = dayData?.courses.count ?? 0
                                // showDate → 短日期; 否则课程数 / —
                                let sub: String = {
                                    if data.showDate, let dd = dayData { return dd.dayLabel }
                                    return count > 0 ? "\(count)" : "—"
                                }()

                                WeekGridDayHeader(dayName: DateUtils.localizedDay(dow), subtitle: sub,
                                                  width: dayW, height: headH, isToday: isToday, scheme: s,
                                                  surfaceFill: bgSurface, todayFill: bgToday)
                                    .offset(x: ctx.colX(idx))
                            }
                        }

                        // ── Body: today 高亮 → 分隔线 → 时间列 → 日列 (画布坐标绝对定位) ──
                        //   body 层 x 以 0 起, 整体下沉 headH (与 header 同原点同几何源)
                        ZStack(alignment: .topLeading) {
                            // today 背景铺满整列 ← 原版本 drawRect(colX, bodyTop, colX+dayW, +bodyH) α40
                            ForEach(Array(sortedDays.enumerated()), id: \.element) { idx, dow in
                                if let dayData = data.days.first(where: { $0.dayOfWeek == dow }),
                                   DateUtils.isDateToday(dayData.date, referenceDate) {
                                    Rectangle()
                                        .fill(bgToday.opacity(40.0 / 255.0))
                                        .frame(width: dayW, height: ctx.bodyH)
                                        .offset(x: ctx.colX(idx))
                                }
                            }

                            // 额外分隔线 (isGridShowSeparators, ← 原 showSeparators 段)
                            if showSeparators {
                                // ← gridLine = scheme.surfaceVariant (Provider.kt:233):
                                // 主题原值, 不吃外观自定义底色的派生/alpha。
                                WeekGridSeparators(ctx: ctx, color: base.surfaceVariant)
                            }

                            // 时间列 (色带档仍画时间标签 — 日头保留 ← 原版本 分支顺序)
                            ForEach(1...maxNode, id: \.self) { i in
                                WeekGridTimeCell(index: i,
                                                 slot: i <= slots.count ? slots[i - 1] : nil,
                                                 ctx: ctx,
                                                 headerLayout: headerLayout,
                                                 headerStyle: headerStyle,
                                                 hideTime: hideTime, showX: showX,
                                                 scheme: s)
                            }

                            // 日列 (逐列裁剪 ← 位图列宽; 三行表头不裁, 墨迹可越出时间列)
                            ForEach(Array(sortedDays.enumerated()), id: \.element) { idx, dow in
                                if let dayData = data.days.first(where: { $0.dayOfWeek == dow }) {
                                    Group {
                                        // ← drawCourse(isDark, unifiedCourseBg, ...): 课程卡取色
                                        // 全用主题原值 (isDark/secondaryContainer 不随外观)。
                                        if ctx.colorBandMode {
                                            WeekGridColorBandColumn(dayData: dayData, ctx: ctx,
                                                                    scheme: base, colorless: colorless,
                                                                    allCourses: allCourses)
                                        } else {
                                            WeekGridDayColumn(dayData: dayData, ctx: ctx,
                                                              scheme: base, colorless: colorless,
                                                              allCourses: allCourses, useAlias: useAlias)
                                        }
                                    }
                                    .frame(width: dayW, height: ctx.bodyH, alignment: .topLeading)
                                    .clipped()
                                    .offset(x: ctx.colX(idx))
                                }
                            }
                        }
                        // body 整组下沉 headH — 组内坐标仍「body 顶=0」(rowTop/colX 原语义),
                        // 画布级只加 y 偏移; header 组无尺寸 frame (子视图绝对 offset),
                        // 不存在被重新居中的布局盒 → 两层永不横向分叉
                        .offset(y: headH)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    // 画布显式撑满 — offset 不扩父视图布局尺寸, 缺此 frame 时
                    // ZStack 高=bodyH → padding 后被 GeometryReader 垂直居中 (下坠28pt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(layout.outerPad)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // ← appearanceScheme?.bg ?: scheme.surfaceContainer: 外观配置存在时容器底
        // 直接用外观 bg (已含 alpha/自定义色), 未配置保持主题 surfaceContainer。
        .sleepyWidgetBackground { appearance != nil ? AnyView(s.bg) : AnyView(base.surfaceContainer) }
        .cornerRadius(18)
        .widgetURL(URL(string: "sleepy://open"))
    }
}

// MARK: - 几何上下文 ← renderBitmap 布局段 (含 §4.4 长课间薄带)

extension WeekGridBody {
    struct GridContext {
        let canvasW: CGFloat
        let bodyH: CGFloat
        let timeW: CGFloat
        let dayW: CGFloat
        let slotH: CGFloat
        let maxNode: Int
        let dayCount: Int
        let gapH: CGFloat
        let gapW: CGFloat
        let bandH: CGFloat
        let mealBreakAfterRows: Set<Int>
        /// §4.4 降级阶梯末档: slotH < 9 → 色带模式 (无文字非空白)
        let colorBandMode: Bool
        /// v20b: 全表最小理想字号 (← unifiedCharSize)
        let unifiedCharSize: CGFloat
        /// three_line 整列共享自适应字号 ← columnSharedFont (legacy 为 nil)
        let headerFont: PeriodHeaderAdaptiveFont?

        /// colX(idx) = timeW + gapW + idx*(dayW+gapW) — body 层 x 以 0 起 (padding 外提)
        func colX(_ idx: Int) -> CGFloat {
            timeW + gapW + CGFloat(idx) * (dayW + gapW)
        }
        /// rowTop(rowIndex) ← weekGridRowTopPx (body 顶=0): 行高刚性恒 slotH,
        /// 越过其上方的餐段后整体下移 bandH×count
        func rowTop(_ index: Int) -> CGFloat {
            let crossed = mealBreakAfterRows.filter { $0 + 1 <= index }.count
            return gapH + CGFloat(index) * (slotH + gapH) + CGFloat(crossed) * bandH
        }
        /// spanHeightPx ← 原版本: rows 夹 maxNode; 餐段带不折进卡高 (行高刚性, 卡被带劈开)
        func spanH(_ index: Int, _ step: Int) -> CGFloat {
            let rows = min(index + step, maxNode) - index
            return max(slotH * CGFloat(rows) + gapH * CGFloat(max(rows - 1, 0)), 1)
        }
        /// 分隔线用: 已越过 (band 上缘 < boundary) 的餐段带数
        func crossedBands(_ boundary: Int) -> Int {
            mealBreakAfterRows.filter { $0 + 1 < boundary }.count
        }
        /// 餐段薄带 ← mealBreakBands: row !in 0 until maxNode-1 跳过
        var mealBands: [(start: CGFloat, end: CGFloat)] {
            mealBreakAfterRows.sorted().compactMap { row in
                guard row >= 0, row < maxNode - 1 else { return nil }
                return (rowTop(row) + slotH, rowTop(row + 1))
            }
        }
        var bodyBottom: CGFloat { bodyH - gapH }
    }

    /// 系统字体缩放 ← 原版本 configuration.fontScale (preferredFont(.body) 默认 17pt)
    static func widgetFontScale() -> CGFloat {
        let p = UIFont.preferredFont(forTextStyle: .body).pointSize
        return p > 0 ? p / 17.0 : 1
    }

    static func makeContext(geo: GeometryProxy, layout: GridLayout,
                            slots: [TimeTableUtils.TimeSlotRow],
                            allCourses: [CourseEntity], maxNode: Int, dayCount: Int,
                            hideTime: Bool, longBreakSpacing: Bool,
                            timeJson: String, useAlias: Bool,
                            headerLayout: String, headerStyle: String, showX: Bool) -> GridContext {
        let bodyW = geo.size.width - layout.outerPad * 2
        // ← weekGridBodyGeomPx: bodyH = (h − pad×2 − headH) 下限 20 (Int 域 = floor)
        let bodyH = max(floor(geo.size.height - layout.outerPad * 2 - layout.headH), 20)
        let timeW = layout.timeWForHideTime(hideTime)
        let gapH = layout.gapH
        let gapW = layout.gapW
        // ← mealBreakBandPx = 24 × density × fontScale (dp→pt 直读)
        let bandH: CGFloat = 24 * widgetFontScale()

        // 长课间薄带 ← mealBreakAfterRows: 开关 ON 且探测器命中;
        // displayIndex = slots.indexOfLast{nodeEnd==leftNode}, 限 0..<slots.lastIndex (同 原版本)
        let configuredRows = TimeTableUtils.parseTimeSlotRows(timeJson)
        var mealBreakAfterRows: Set<Int> = []
        if longBreakSpacing {
            for detected in MealBreakDetector.detect(timeJson: timeJson, courses: allCourses) {
                guard detected.afterRowIndex >= 0, detected.afterRowIndex < configuredRows.count
                else { continue }
                let leftNode = configuredRows[detected.afterRowIndex].node
                guard let idx = slots.lastIndex(where: { $0.node == leftNode }),
                      idx >= 0, idx < slots.count - 1 else { continue }
                mealBreakAfterRows.insert(idx)
            }
        }
        let mealCount = mealBreakAfterRows.filter { $0 >= 0 && $0 < maxNode - 1 }.count
        // slotH ← weekGridBodyGeomPx: 带厚先从 bodyH 扣, 余高均分等高行 (Int 域 floor)
        let slotH = max(floor(bodyH - gapH * CGFloat(maxNode + 1)
                              - bandH * CGFloat(mealCount)) / CGFloat(max(maxNode, 1)), 3)
        let dayW = max((bodyW - timeW - gapW * CGFloat(dayCount + 1)) / CGFloat(dayCount), 20)
        // ← weekGridColorBand: slotH < 9dp (px 域等价: slotHPx < 9×density → slotH(dp) < 9)
        let colorBandMode = slotH < 9

        // v20b: 全表最小理想字号 (色带档无文字可量 → 不进入)
        let unifiedCharSize: CGFloat = colorBandMode ? 11 : computeUnifiedCharSize(
            allCourses: allCourses, maxNode: maxNode, slotH: slotH, gapH: gapH,
            dayW: dayW, useAlias: useAlias)

        // three_line 整列共享字号 ← columnSharedFont
        let headerFont: PeriodHeaderAdaptiveFont? = headerLayout == "three_line"
            ? Self.columnSharedFont(slots: slots, timeW: timeW, slotH: slotH,
                                    headerStyle: headerStyle, showX: showX)
            : nil

        return GridContext(canvasW: geo.size.width, bodyH: bodyH, timeW: timeW, dayW: dayW,
                           slotH: slotH, maxNode: maxNode, dayCount: dayCount,
                           gapH: gapH, gapW: gapW, bandH: bandH,
                           mealBreakAfterRows: mealBreakAfterRows,
                           colorBandMode: colorBandMode, unifiedCharSize: unifiedCharSize,
                           headerFont: headerFont)
    }

    /// v20b 字号统一到「全表最小理想值」— 每卡 cardH/unitH 理想字号, 全表取 min。
    /// nameCeil = min(headH(56)*0.24 cap 13, (dayW−8)*0.92), 下限 11 (同式)
    static func computeUnifiedCharSize(allCourses: [CourseEntity], maxNode: Int,
                                       slotH: CGFloat, gapH: CGFloat, dayW: CGFloat,
                                       useAlias: Bool) -> CGFloat {
        let nameCeil = min(min(56 * 0.24, 13), max(dayW - 8, 8) * 0.92)
        var minIdeal = nameCeil
        for course in allCourses {
            let startIdx = max(course.startNode - 1, 0)
            let step = min(max(course.step, 1), max(maxNode - startIdx, 1))
            let cardH = max(slotH * CGFloat(step) + gapH * CGFloat(max(step - 1, 0)), 1)
            let hasRoom = !course.room.isBlank
            let availCardH = max(cardH - 8, 0)  // unifiedPad×2 = 4×2
            let roomReserve = hasRoom ? min(11 * 0.7, availCardH * 0.35) : 0
            let nameAvailH = max(availCardH - roomReserve, 0)
            let tokens = VerticalNameTokenizer.tokenize(
                CourseDisplayUtil.displayName(course, useAlias))
            let unitH = max(VerticalNameTokenizer.unitHeight(tokens), 1)
            let ideal = min(max(nameAvailH / unitH, 11), nameCeil)
            if ideal < minIdeal { minIdeal = ideal }
        }
        return minIdeal
    }

    /// columnSharedFont ← 原版本: 逐行基准字号(11/12sp)实测墨迹, 整列统一自适应
    static func columnSharedFont(slots: [TimeTableUtils.TimeSlotRow], timeW: CGFloat,
                                 slotH: CGFloat, headerStyle: String,
                                 showX: Bool) -> PeriodHeaderAdaptiveFont {
        let rows = slots.map { slot -> PeriodHeaderAdaptiveFont.RowConstraint in
            // WeekGrid 的 TimeSlot 恒 nodeStart==nodeEnd (widget timeSlotsFor) → showX 时 fullLabel
            let label = showX ? PeriodHeaderFormatter.fullLabel(slot.node, headerStyle)
                              : PeriodHeaderFormatter.range(slot.node, slot.node, headerStyle)
            let startW = VerticalNameTokenizer.textWidth(slot.start, size: 11, bold: false)
            let endW = VerticalNameTokenizer.textWidth(slot.end, size: 11, bold: false)
            let labelW = VerticalNameTokenizer.textWidth(label, size: 12, bold: true)
            let timeMaxW = max(startW, endW)
            return PeriodHeaderAdaptiveFont.RowConstraint(
                inkWidthSp: timeMaxW + labelW, timeMaxWidthSp: timeMaxW, labelWidthSp: labelW)
        }
        return PeriodHeaderAdaptiveFont.forColumn(
            cardWidthSp: max(timeW - 2 * 3, 1),
            // 整列统一字号取最矮行 — 行高刚性恒 slotH → 单一卡高
            cardHeightSp: max(slotH - 2 * 3, 1),
            rows: rows)
    }
}

// MARK: - 时间格 ← legacy 两行 / three_line 三行卡片

private struct WeekGridTimeCell: View {
    /// 节次序号 (1 起)
    let index: Int
    let slot: TimeTableUtils.TimeSlotRow?
    let ctx: WeekGridBody.GridContext
    let headerLayout: String
    let headerStyle: String
    let hideTime: Bool
    let showX: Bool
    let scheme: WidgetScheme

    var body: some View {
        // 透明满画布定位层 — 三行卡片墨迹可越出 timeW (位图无逐列裁剪)
        ZStack(alignment: .topLeading) {
            if headerLayout == "three_line", let slot = slot {
                threeLineContent(slot)
            } else {
                legacyContent
            }
        }
        .frame(width: ctx.canvasW, height: ctx.bodyH, alignment: .topLeading)
    }

    // ── legacy 两行: 节次号 (样式化标签) + "start-end" 时间串 ──
    @ViewBuilder
    private var legacyContent: some View {
        let rowY = ctx.rowTop(index - 1)
        let rowH = ctx.slotH
        let periodSize = min(max(rowH * 0.40, 8), 13)
        // legacy → 阿拉伯数字; 其余样式 → formatter.label
        let periodText = headerLayout == "legacy" ? "\(index)"
            : PeriodHeaderFormatter.label(index, headerStyle)
        // 基线 cy = rowY + rowH/2 + textSize×0.35
        let cy = rowY + rowH / 2 + periodSize * 0.35
        ZStack(alignment: .topLeading) {
            baselineCentered(periodText, size: periodSize, bold: true,
                             color: scheme.onSurface, cx: ctx.timeW / 2, baseline: cy)
            if let slot = slot, rowH > 18, !hideTime {
                let timeSize = min(max(rowH * 0.20, 4), 7)
                baselineCentered("\(slot.start)-\(slot.end)", size: timeSize, bold: false,
                                 color: scheme.onSurfaceVariant, cx: ctx.timeW / 2,
                                 baseline: cy + timeSize * 1.6)
            }
        }
    }

    // ── three_line 三行卡片 (surfaceContainerLow 圆角 8 + 端点异锚) ──
    @ViewBuilder
    private func threeLineContent(_ slot: TimeTableUtils.TimeSlotRow) -> some View {
        let rowY = ctx.rowTop(index - 1)
        let cardPad: CGFloat = 3
        // WeekGrid TimeSlot 恒单节点 → isSingleNode 真; 标签 = showX ? fullLabel : range(n,n)
        let label = showX ? PeriodHeaderFormatter.fullLabel(slot.node, headerStyle)
                          : PeriodHeaderFormatter.range(slot.node, slot.node, headerStyle)
        let adaptive = ctx.headerFont ?? WeekGridBody.columnSharedFont(
            slots: [slot], timeW: ctx.timeW, slotH: ctx.slotH,
            headerStyle: headerStyle, showX: showX)
        // 按自适应字号二次实测 → 几何 → placement (端点异锚)
        let startW = VerticalNameTokenizer.textWidth(slot.start, size: adaptive.timeSize, bold: false)
        let endW = VerticalNameTokenizer.textWidth(slot.end, size: adaptive.timeSize, bold: false)
        let labelW = VerticalNameTokenizer.textWidth(label, size: adaptive.labelSize, bold: true)
        let metrics = PeriodHeaderMetrics(startWidth: startW, endWidth: endW,
                                          labelWidth: labelW, showX: showX)
        let hanging = min(max(CGFloat(AppPrefs.shared.getPeriodHeaderHanging()), -1), 1)
        let placement = metrics.solvePlacement(u: hanging)
        // 卡片宽 = 元素矩形 + 内边距×2, 轨道内居中; 外框覆盖整行
        let cardW = max(placement.contentWidth + 2 * cardPad, 1)
        let cardH = max(ctx.slotH, 1)
        let cardLeft = ctx.timeW / 2 - cardW / 2
        let baseX = cardLeft + cardPad
        // 三行行盒 ← Compose Text 实际字号/字体度量: contentH = 2×timeRowH + labelRowH
        // (UIKit 度量符号约定: ascender>0 / descender<0 → 行高 = descender − ascender 取正)
        let timeFont = UIFont.systemFont(ofSize: adaptive.timeSize, weight: .regular)
        let labelFont = UIFont.systemFont(ofSize: adaptive.labelSize, weight: .bold)
        let timeRowH = timeFont.ascender - timeFont.descender
        let labelRowH = labelFont.ascender - labelFont.descender
        let contentH = timeRowH * 2 + labelRowH
        let contentTop = rowY + max(cardH - contentH, 0) / 2
        // 基线 = 行顶 + ascender (第一行行顶即 contentTop; 后行累加前行行高)
        let base1 = contentTop + timeFont.ascender
        let base2 = contentTop + timeRowH + labelFont.ascender
        let base3 = contentTop + timeRowH * 2 + labelFont.ascender

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(scheme.surfaceContainerLow)
                .frame(width: cardW, height: cardH)
                .position(x: ctx.timeW / 2, y: rowY + cardH / 2)
            // 第一行: 开始时间 (onSurfaceVariant)
            leftAnchored(slot.start, font: timeFont, color: scheme.onSurfaceVariant,
                         x: baseX + placement.timeBaseLeft,
                         baseline: base1)
            // 第二行: 标签 (端点异锚, onSurface bold)
            leftAnchored(label, font: labelFont, color: scheme.onSurface,
                         x: baseX + placement.labelLeft,
                         baseline: base2)
            // 第三行: 结束时间
            leftAnchored(slot.end, font: timeFont, color: scheme.onSurfaceVariant,
                         x: baseX + placement.timeBaseLeft,
                         baseline: base3)
        }
    }

    // 基线锚定 → .position 居中换算: center = 行顶 + 行盒/2 = baseline − ascender + inkH/2
    // (UIKit ascender 为正; cy 沿用 原版本 "center + 0.35em" 基线口径, 换算后中心≈row 中线)
    private func baselineCentered(_ text: String, size: CGFloat, bold: Bool,
                                  color: Color, cx: CGFloat, baseline: CGFloat) -> some View {
        let font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        let inkH = VerticalNameTokenizer.textHeight(text, font: font)
        return Text(text)
            .font(.system(size: size, weight: bold ? .bold : .regular))
            .foregroundColor(color)
            .fixedSize()
            .position(x: cx, y: baseline - font.ascender + inkH / 2)
    }

    /// 左缘锚定: x = 墨迹左缘 + 实测宽/2; y = 基线 − ascender + 行盒高/2
    /// (Text 以中心定位 → 中心 = 行顶 + 行高/2, 行顶 = 基线 − ascender)
    private func leftAnchored(_ text: String, font: UIFont, color: Color,
                              x: CGFloat, baseline: CGFloat) -> some View {
        let w = VerticalNameTokenizer.textWidth(text, font: font)
        let inkH = VerticalNameTokenizer.textHeight(text, font: font)
        return Text(text)
            .font(Font(font))
            .foregroundColor(color)
            .fixedSize()
            .position(x: x + w / 2, y: baseline - font.ascender + inkH / 2)
    }
}

// MARK: - 额外分隔线 ← showSeparators 段 (surfaceVariant α90, 0.7pt)

private struct WeekGridSeparators: View {
    let ctx: WeekGridBody.GridContext
    let color: Color

    var body: some View {
        let gridLeft = ctx.timeW
        let gridRight = ctx.timeW + ctx.gapW
            + CGFloat(ctx.dayCount) * (ctx.dayW + ctx.gapW) - ctx.gapW
        let lineW: CGFloat = 0.7
        ZStack(alignment: .topLeading) {
            // 纵线: 每列左右缘 (列间中线即上一列右缘与下一列左缘 — 间隙 2.5dp 内两线并存,
            // 原版本 对每列画 colX 与 colX+dayW 两条)。餐段带切断为多段 ← verticalSegments。
            ForEach(0..<ctx.dayCount, id: \.self) { idx in
                ForEach(ctx.mealBandCuts.indices, id: \.self) { seg in
                    line(x1: ctx.colX(idx), y1: ctx.mealBandCuts[seg].start,
                         x2: ctx.colX(idx), y2: ctx.mealBandCuts[seg].end, w: lineW)
                    line(x1: ctx.colX(idx) + ctx.dayW, y1: ctx.mealBandCuts[seg].start,
                         x2: ctx.colX(idx) + ctx.dayW, y2: ctx.mealBandCuts[seg].end, w: lineW)
                }
            }
            // 横线: row 0..maxNode — boundaryLineY:
            //   0 → gapH/2; maxNode → bodyBottom + gapH/2; 餐带下边界 → rowTop 原位;
            //   普通格间 → rowTop − gapH/2 (间隙中点)
            ForEach(0...ctx.maxNode, id: \.self) { row in
                line(x1: gridLeft, y1: boundaryLineY(row), x2: gridRight, y2: boundaryLineY(row),
                     w: lineW)
            }
            // 长休带(楚河汉界)上边线: 贴 band 上缘, 不中点化
            ForEach(Array(ctx.mealBands.enumerated()), id: \.offset) { _, band in
                line(x1: gridLeft, y1: band.start, x2: gridRight, y2: band.start, w: lineW)
            }
        }
    }

    func boundaryLineY(_ boundary: Int) -> CGFloat {
        if boundary <= 0 { return ctx.gapH / 2 }
        if boundary >= ctx.maxNode { return ctx.bodyBottom + ctx.gapH / 2 }
        if ctx.mealBreakAfterRows.contains(boundary - 1) { return ctx.rowTop(boundary) }
        return ctx.rowTop(boundary) - ctx.gapH / 2
    }

    func line(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat, w: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: x1, y: y1))
            p.addLine(to: CGPoint(x: x2, y: y2))
        }
        .stroke(color.opacity(90.0 / 255.0), lineWidth: w)
    }
}

extension WeekGridBody.GridContext {
    /// 餐段带把列高纵线切断的连续开放段 ← GridSeparatorGeometry.verticalSegments
    var mealBandCuts: [(start: CGFloat, end: CGFloat)] {
        var open = bodyH
        var cuts = [(CGFloat, CGFloat)]()
        for band in mealBands.sorted(by: { $0.start < $1.start }) {
            if band.start > open { cuts.append((open, band.start)) }
            open = max(open, band.end)
        }
        if open < bodyBottom { cuts.append((open, bodyBottom)) }
        return cuts
    }
}

// MARK: - §4.4 色带档 ← colorBand 段 (日列无文字, 只画课程色条)

private struct WeekGridColorBandColumn: View {
    let dayData: DayData
    let ctx: WeekGridBody.GridContext
    let scheme: WidgetScheme
    let colorless: Bool
    let allCourses: [CourseEntity]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(ConflictLayoutEngine.gridDayLanes(
                dayData.courses, timeJson: dayData.timeJson.isEmpty ? nil : dayData.timeJson
            ), id: \.course.id) { rect in
                let course = rect.course
                let startIdx = max(course.startNode - 1, 0)
                let step = min(max(course.step, 1), max(ctx.maxNode - startIdx, 1))
                let top = ctx.rowTop(startIdx)
                let barH = ctx.spanH(startIdx, step)
                let laneX = ctx.dayW * CGFloat(rect.laneStartFraction)
                let laneW = ctx.dayW * CGFloat(rect.laneWidthFraction)
                // iOS 26 「透明/着色」样式保留白色阶梯；普通模式的统一底色
                // 与 Android 同用主题 secondaryContainer，正常不再叠加淡化透明度。
                let laneGroupRows = allCourses.filter { $0.groupId == course.groupId }.isEmpty
                    ? [course] : allCourses.filter { $0.groupId == course.groupId }
                // iOS 26 「透明/着色」样式: hue 传不到屏幕上 → 按行 hue 换算白 alpha 阶梯区分课程
                let baseColor = scheme.isGlass
                    ? Color.white.opacity(CourseColorUtil.glassAlphaWithGroupRows(course,
                        groupRows: laneGroupRows, colorless: colorless,
                        persistedHue: CourseHueStore.hueFor(groupId: course.groupId)))
                    : CourseColorUtil.pickCourseColorSwiftUIWithGroupRows(
                    course,
                    groupRows: laneGroupRows,
                    isDark: scheme.isDark, neutralColor: scheme.secondaryContainer,
                    colorless: colorless,
                    persistedHue: CourseHueStore.hueFor(groupId: course.groupId))
                let fillAlpha = !scheme.isGlass && colorless
                    ? (dayData.isGrey ? 153.0 : 255.0)
                    : (dayData.isGrey ? 120.0 : 200.0)
                RoundedRectangle(cornerRadius: min(4, barH / 2))
                    .fill(baseColor.opacity(fillAlpha / 255.0))
                    .frame(width: laneW, height: barH)
                    .offset(x: laneX, y: top)
            }
        }
        .frame(width: ctx.dayW, height: ctx.bodyH, alignment: .topLeading)
    }
}

// MARK: - Day column(课程卡)

private struct WeekGridDayColumn: View {
    let dayData: DayData
    let ctx: WeekGridBody.GridContext
    let scheme: WidgetScheme
    let colorless: Bool
    let allCourses: [CourseEntity]
    /// issue#26: widget 场景别名 — 透传课程卡
    let useAlias: Bool

    var body: some View {
        // v7.10.8: 冲突课分栏 — ConflictLayoutEngine.gridDayLanes, 冲突区域课并排各占
        // 1/N 列宽, 无冲突课整列宽(旧实现按槽叠盖, 冲突课信息丢失)
        ZStack(alignment: .topLeading) {
            ForEach(ConflictLayoutEngine.gridDayLanes(
                dayData.courses, timeJson: dayData.timeJson.isEmpty ? nil : dayData.timeJson
            ), id: \.course.id) { rect in
                WeekGridLaneCard(rect: rect, ctx: ctx, scheme: scheme, colorless: colorless,
                                 allCourses: allCourses, useAlias: useAlias,
                                 isGrey: dayData.isGrey)
            }
        }
        .frame(width: ctx.dayW, height: ctx.bodyH, alignment: .topLeading)
    }
}

// MARK: - 分栏课程卡 ← 原 laneRect 定位逐值移植

private struct WeekGridLaneCard: View {
    let rect: ConflictLayoutEngine.GridLaneRect
    let ctx: WeekGridBody.GridContext
    let scheme: WidgetScheme
    let colorless: Bool
    let allCourses: [CourseEntity]
    let useAlias: Bool
    let isGrey: Bool

    // ← startIdx = max(startNode - 1, 0); step 夹 [1, maxNode - startIdx]
    private var startIdx: Int { max(rect.course.startNode - 1, 0) }
    private var clampedStep: Int { min(max(rect.course.step, 1), max(ctx.maxNode - startIdx, 1)) }
    private var cardW: CGFloat { ctx.dayW * CGFloat(rect.laneWidthFraction) }
    private var cardH: CGFloat { ctx.spanH(startIdx, clampedStep) }

    var body: some View {
        WeekGridCourseCard(course: rect.course, scheme: scheme, colorless: colorless,
                           cardW: cardW, cardH: cardH,
                           unifiedCharSize: ctx.unifiedCharSize,
                           groupRows: allCourses.filter { $0.groupId == rect.course.groupId },
                           useAlias: useAlias, isGrey: isGrey)
            .frame(width: cardW, height: cardH)
            // ← laneX = colX + dayW*laneStartFraction; cardTop = rowTop(startIdx) (含餐带偏移)
            .offset(x: ctx.dayW * CGFloat(rect.laneStartFraction),
                    y: ctx.rowTop(startIdx))
    }
}

// MARK: - 课程卡(v19k: 课名竖排居中 + 教室底部横排小字)

private struct WeekGridCourseCard: View {
    let course: CourseEntity
    let scheme: WidgetScheme
    let colorless: Bool
    /// 分栏后本卡实际宽/高 (原版本 cardRect) — 教室截断用宽; 高由父级
    /// spanH(startIdx, clampedStep) 给出 (含餐带劈开语义, 卡不在本层重算)
    let cardW: CGFloat
    let cardH: CGFloat
    /// v20b: 全表统一字号 ← unifiedCharSize (父级一次算好, 所有卡同值)
    let unifiedCharSize: CGFloat
    /// issue#22: 同 groupId 全行(含自身) — AUTO/CUSTOM 取色按行判
    var groupRows: [CourseEntity] = []
    /// issue#26: widget 场景别名 — 竖排课名展示名(trim 别名, 空回退原名)
    var useAlias: Bool = false
    /// issue#44: 节假日灰显列 — 文字 alpha 153 + 「删除线」样式合取删线
    var isGrey: Bool = false

    var body: some View {
        // 卡片背景色 — 统一入口 CourseColorUtil；统一底色与 Android 同用主题 secondaryContainer。
        // issue#22: 改走 *WithGroupRows 三态入口
        // iOS 26 「透明/着色」样式 (scheme.isGlass): 系统把所有不透明内容整组染白、仅保
        // alpha → 课程色失去区分且深底白字判白与卡面同色。玻璃档改白 alpha 阶梯:
        // 卡底 secondaryContainer(30%)、文字 onSurface(100%), 层级靠透明度 (← WidgetBackgroundCompat)
        let glass = scheme.isGlass
        // iOS 26 「透明/着色」样式: hue 传不到屏幕上 → 按行 hue 换算白 alpha 阶梯区分课程
        let baseColor = glass
            ? Color.white.opacity(CourseColorUtil.glassAlphaWithGroupRows(course,
                groupRows: groupRows.isEmpty ? [course] : groupRows, colorless: colorless,
                persistedHue: CourseHueStore.hueFor(groupId: course.groupId)))
            : CourseColorUtil.pickCourseColorSwiftUIWithGroupRows(
            course, groupRows: groupRows.isEmpty ? [course] : groupRows,
            isDark: scheme.isDark, neutralColor: scheme.secondaryContainer, colorless: colorless,
            persistedHue: CourseHueStore.hueFor(groupId: course.groupId))
        // 文字色: 深底白字 / 浅底近黑 (isDarkOn); 灰显文字 alpha ← 原版本 :740
        let textColor = glass ? scheme.onSurface
            : (Self.isDarkOn(baseColor) ? Color.white : Color(0xFF1D1B20))
        // ← WidgetBitmapRenderers drawCourse :741: 灰显 × 「删除线」样式 → 删线
        let strike = isGrey && AppPrefs.shared.getHolidayStyle() == "strikethrough"
        let fillAlpha = colorless ? (isGrey ? 153.0 : 255.0) : (isGrey ? 120.0 : 200.0)

        ZStack(alignment: .topLeading) {
            // Android resets Paint.alpha to 255 before the token draw loop.
            // Center the name in the area above the reserved bottom room label.
            VerticalNameView(name: displayName, charSize: unifiedCharSize,
                             nameAvailH: nameAvailH, textColor: textColor,
                             strike: strike)
                .frame(width: max(cardW - 8, 0), height: nameAvailH, alignment: .center)
                .offset(x: 4, y: 4)
            // ★ 教室: 底部横排小字角标, 0.62× 字号, 半透明, 按卡片宽截断省略
            if hasRoom && roomSize > 0 {
                WidgetBaselineText(text: Text(roomVisible)
                    .font(.system(size: roomSize))
                    .strikethrough(strike)
                    .foregroundColor(textColor.opacity(160.0 / 255.0)),
                    width: cardW, height: cardH, baseline: roomLayout.baseline)
            }
        }
        .frame(width: cardW, height: cardH, alignment: .topLeading)
        .background(
            // Android 统一底色正常 255、灰显 153；彩色课程正常 200、灰显 120。
            // 玻璃档: baseColor 已按课程 hue 换算成白色阶梯 alpha, 这里统一叠加灰显淡化,
            // 让玻璃档下不同课程、灰显与否都保留可辨识层级 (旧实现固定 secondaryContainer, 等价于关闭区分)。
            RoundedRectangle(cornerRadius: 10)
                .fill(baseColor.opacity(fillAlpha / 255.0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(glass ? Color.white.opacity(0.08) : baseColor.opacity(80.0 / 255.0),
                              lineWidth: 0.5)
        )
    }

    private var roomStr: String {
        course.room.filter { $0 != "\n" && $0 != " " }
    }

    /// hasRoom ← 原版本 course.room.isNotBlank() (原串判空, 非过滤后) —
    /// roomReserve/字号预留与绘制条件同源
    private var hasRoom: Bool { !course.room.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // issue#26: 展示名 = CourseDisplayUtil(useAlias→trim 别名, 空回退原名) —
    // 字号预算(charSize)与绘制必须用同一个名字, 否则截断不一致 (同款注释)
    private var displayName: String { CourseDisplayUtil.displayName(course, useAlias) }

    /// availCardH ← cardRect.height() − unifiedPad×2 (:752)
    private var availCardH: CGFloat { max(cardH - 8, 0) }

    /// roomReserveH ← :754 (nameMinDp×0.7 与 35% 可用高取小) — room 字号与布局共用
    private var roomReserveH: CGFloat {
        hasRoom ? min(11 * 0.7, availCardH * 0.35) : 0
    }

    private var nameAvailH: CGFloat { max(availCardH - roomReserveH, 0) }

    /// roomRequested ← :866 0.62× 夹 [5,8]; 再被 weekGridRoomLabelLayout:206
    /// 挤占防御压到 roomReserveH/1.1 (极矮卡不压进课名区)
    private var roomSize: CGFloat {
        let requested = min(max(unifiedCharSize * 0.62, 5), 8)
        return WidgetFaceGeometry.gridRoomLabel(cardHeight: cardH, reserveHeight: roomReserveH,
                                                requestedSize: requested).size
    }

    private var roomLayout: (size: CGFloat, baseline: CGFloat) {
        WidgetFaceGeometry.gridRoomLabel(cardHeight: cardH, reserveHeight: roomReserveH,
                                         requestedSize: min(max(unifiedCharSize * 0.62, 5), 8))
    }

    // 按卡片可用宽算能放几个字符, 超了截断 + … (中文≈0.55em宽) ← :877-882
    private var roomVisible: String {
        let availRoomW = cardW - 8  // unifiedPad*2 = 4*2 (分栏后按本卡实际宽截断)
        let maxRoomChars = max(Int(availRoomW / (roomSize * 0.55)), 2)
        return roomStr.count > maxRoomChars ? String(roomStr.prefix(maxRoomChars - 1)) + "…" : roomStr
    }

    // ← isDarkOn: 相对亮度 < 0.55 判深色
    static func isDarkOn(_ color: Color) -> Bool {
        CourseColorUtil.luminance(color) < 0.55
    }
}

// MARK: - v21 竖排课名

/// token 化课名竖排渲染 — CJK 直立逐字 / Latin run≥2 整组旋转90° / 标点方案A'旋转
struct VerticalNameView: View {
    let name: String
    let charSize: CGFloat
    let nameAvailH: CGFloat
    let textColor: Color
    /// 灰显列文字透明度 ← 原版本 p.alpha=153/255 (:740)
    var textOpacity: CGFloat = 1
    /// 灰显 × 「删除线」样式 (:741) — 竖排逐字渲染, 全列删线以逐字删线呈现
    var strike: Bool = false

    var body: some View {
        let tokens = VerticalNameTokenizer.tokenize(name)
        // v22: 字符级贪心截断 + 极端矮卡缩放首字
        let drawn = VerticalNameTokenizer.greedyDraw(tokens: tokens, charSize: charSize,
                                                     nameAvailH: nameAvailH)
        VStack(spacing: 0) {
            ForEach(drawn.indices, id: \.self) { idx in
                let tok = drawn[idx]
                switch tok.type {
                case .cjk:
                    Text(tok.text)
                        .font(.system(size: tok.size, weight: .bold))
                        .strikethrough(strike)
                        .foregroundColor(textColor.opacity(textOpacity))
                        .frame(height: tok.h)
                case .latin, .punct:
                    // 整组顺时针旋转90°(LATIN run) / 单字旋转90°(PUNCT 方案A')
                    Text(tok.text)
                        .font(.system(size: tok.size, weight: .bold))
                        .strikethrough(strike)
                        .foregroundColor(textColor.opacity(textOpacity))
                        .rotationEffect(.degrees(90))
                        .frame(height: tok.h)
                }
            }
        }
    }
}

// MARK: - token 化器 ← tokenizeName / measureUnitHeight / PUNCT_CHARS / VERT_FORM_MAP

enum TT { case cjk, latin, punct }

struct NameToken {
    let type: TT
    let text: String
    /// 绘制高度(px) — greedyDraw 输出携带; tokenize 输出为 0
    var h: CGFloat = 0
    /// 绘制字号(px) — 极端矮卡缩放首字场景 < charSize
    var size: CGFloat = 0
}

enum VerticalNameTokenizer {
    private struct TextWidthKey: Hashable {
        let text: String
        let size: CGFloat
        let bold: Bool
    }
    private struct FontKey: Hashable {
        let size: CGFloat
        let bold: Bool
    }
    private static let measureLock = NSLock()
    private static var fontCache: [FontKey: UIFont] = [:]
    private static var textWidthCache: [TextWidthKey: CGFloat] = [:]

    /// 文本墨迹宽度 — ← 原版本 paint.measureText 的 iOS 等价口径
    /// (NSAttributedString.size, 与 App 层 CourseTableView textWidth 同源)。
    /// 三行表头几何/字号自适应与竖排截断必须实测, 不能再用固定系数近似。
    static func textWidth(_ s: String, font: UIFont) -> CGFloat {
        let key = TextWidthKey(text: s, size: font.pointSize, bold: font.fontDescriptor.symbolicTraits.contains(.traitBold))
        measureLock.lock()
        if let hit = textWidthCache[key] {
            measureLock.unlock()
            return hit
        }
        measureLock.unlock()
        let width = (s as NSString).size(withAttributes: [.font: font]).width
        measureLock.lock()
        if textWidthCache.count >= 1024 { textWidthCache.removeAll(keepingCapacity: true) }
        textWidthCache[key] = width
        measureLock.unlock()
        return width
    }

    static func textWidth(_ s: String, size: CGFloat, bold: Bool) -> CGFloat {
        let key = TextWidthKey(text: s, size: size, bold: bold)
        measureLock.lock()
        if let hit = textWidthCache[key] {
            measureLock.unlock()
            return hit
        }
        let fontKey = FontKey(size: size, bold: bold)
        let font = fontCache[fontKey] ?? {
            let f = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
            if fontCache.count >= 64 { fontCache.removeAll(keepingCapacity: true) }
            fontCache[fontKey] = f
            return f
        }()
        measureLock.unlock()
        let width = (s as NSString).size(withAttributes: [.font: font]).width
        measureLock.lock()
        if textWidthCache.count >= 1024 { textWidthCache.removeAll(keepingCapacity: true) }
        textWidthCache[key] = width
        measureLock.unlock()
        return width
    }

    /// 标点字符集 — 横排符号, 需特殊处理(旋转或替换)
    static let PUNCT_CHARS: Set<Character> = [
        "(", ")", "（", "）", "〔", "〕", "【", "】", "《", "》", "〈", "〉",
        "「", "」", "『", "』", "[", "]", "{", "}",
        "—", "–", "～", "~", "…", "·", "・", "、", "，", "。", "：", "；",
        "！", "？", "”", "“", "’", "‘", "\"", "'", "/", "／", "｜", "|"
    ]

    /// 方案B: 横排符号 → Unicode Vertical Forms (U+FE19–FE44)
    static let VERT_FORM_MAP: [Character: Character] = [
        "(": "︵", "（": "︵",   // U+FE35
        ")": "︶", "）": "︶",   // U+FE36
        "〔": "︹",                  // U+FE39
        "〕": "︺",                  // U+FE3A
        "【": "︻",                  // U+FE3B
        "】": "︼",                  // U+FE3C
        "《": "︽",                  // U+FE3D
        "》": "︾",                  // U+FE3E
        "〈": "︿",                  // U+FE3F
        "〉": "﹀",                  // U+FE40
        "「": "﹁",                  // U+FE41
        "」": "﹂",                  // U+FE42
        "『": "﹃",                  // U+FE43
        "』": "﹄",                  // U+FE44
        "[": "︻",                  // 复用
        "]": "︼",                  // 复用
        "{": "︷",                  // U+FE37
        "}": "︸",                  // U+FE38
        "—": "︱",                  // U+FE31
        "…": "︙"                    // U+FE19
    ]

    static func isLatin(_ ch: Character) -> Bool {
        ("A"..."Z").contains(ch) || ("a"..."z").contains(ch) || ("0"..."9").contains(ch)
    }

    static func isCJK(_ ch: Character) -> Bool {
        ("一"..."鿿").contains(ch) || ("㐀"..."䶿").contains(ch) || ("豈"..."﫿").contains(ch)
    }

    /// 课名 → token 列表。先去空白, 再扫描连续 run。
    /// 方案B(vertPunctReplace=true): 标点替换 Vertical Forms(变 CJK 直立)
    /// 方案A'(false, 默认): 标点保持原样(绘制时逐个旋转)
    static func tokenize(_ name: String, useVertForms: Bool = false) -> [NameToken] {
        let useVertForms = useVertForms || AppPrefs.shared.isVertPunctReplace()
        let s = name.filter { $0 != "\n" && $0 != " " }
        if s.isEmpty { return [] }
        var tokens: [NameToken] = []
        var sb = ""
        var runType: TT?

        func flush() {
            if !sb.isEmpty, let rt = runType {
                tokens.append(NameToken(type: rt, text: sb))
                sb = ""
            }
            runType = nil
        }

        for ch in s {
            // 方案B: 标点先替换为 Vertical Forms → 归为 CJK 直立
            let c = useVertForms ? (VERT_FORM_MAP[ch] ?? ch) : ch
            let t: TT
            if isCJK(c) { t = .cjk }
            else if PUNCT_CHARS.contains(c) { t = .punct }
            else if isLatin(c) { t = .latin }
            else { t = .cjk }  // 其他字符(含替换后的竖排符号)按 CJK 直立
            if t != runType { flush(); runType = t }
            sb.append(c)
        }
        flush()

        // 后处理: LATIN run 长度=1 → 保持直立(改判 CJK 处理)
        return tokens.map { tok in
            tok.type == .latin && tok.text.count == 1 ? NameToken(type: .cjk, text: tok.text) : tok
        }
    }

    /// 文本墨迹高度 (ascender→descender 行盒) — .position 基线换算用
    static func textHeight(_ s: String, font: UIFont) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: font]).height
    }

    /// token 单位高度 — ← measureUnitHeight 逐行: CJK 每字 1em / LATIN 组高=组实测宽
    /// / PUNCT 每字实测宽 (1pt 探针字号, 与 charSize 无关的比值)
    static func unitHeight(_ tokens: [NameToken]) -> CGFloat {
        let probe = UIFont.systemFont(ofSize: 1)
        var h: CGFloat = 0
        for tok in tokens {
            switch tok.type {
            case .cjk: h += CGFloat(tok.text.count)
            case .latin: h += textWidth(tok.text, font: probe)
            case .punct: for ch in tok.text { h += textWidth(String(ch), font: probe) }
            }
        }
        return h
    }

    /// v22 字符级贪心截断 → 绘制 token 列表(任何 token 可拆到字符级, 杜绝溢出)
    /// 高度口径 = ← 原版本 p.measureText(textSize=charSize, BOLD): 实测而非固定系数
    static func greedyDraw(tokens: [NameToken], charSize: CGFloat, nameAvailH: CGFloat) -> [NameToken] {
        struct DrawnToken {
            let type: TT
            let text: String
            let h: CGFloat
            let size: CGFloat
        }
        var drawn: [DrawnToken] = []
        var cumH: CGFloat = 0
        var truncated = false
        let ellipsisH = charSize  // 省略号占~1字高

        for tok in tokens {
            if truncated { break }
            switch tok.type {
            case .cjk:
                for ch in tok.text {
                    if cumH + charSize > nameAvailH { truncated = true; break }
                    drawn.append(DrawnToken(type: .cjk, text: String(ch), h: charSize, size: charSize))
                    cumH += charSize
                }
            case .latin:
                // 旋转组不可拆: 整组放不下即截断 (组高 = 实测组宽)
                let tokH = textWidth(tok.text, size: charSize, bold: true)
                if cumH + tokH > nameAvailH { truncated = true; break }
                drawn.append(DrawnToken(type: .latin, text: tok.text, h: tokH, size: charSize))
                cumH += tokH
            case .punct:
                for ch in tok.text {
                    let chW = textWidth(String(ch), size: charSize, bold: true)
                    if cumH + chW > nameAvailH { truncated = true; break }
                    drawn.append(DrawnToken(type: .punct, text: String(ch), h: chW, size: charSize))
                    cumH += chW
                }
            }
        }

        // 截断后腾省略号高度: 从尾部逐字移除直到 … 放得下
        var showEllipsis = truncated
        if truncated {
            while !drawn.isEmpty && cumH + ellipsisH > nameAvailH {
                cumH -= drawn.removeLast().h
            }
            if drawn.isEmpty { showEllipsis = false }  // 一个字都放不下 → 不画…
        }
        // v22: 极端矮卡 — 缩放首字字号至刚好填满 nameAvailH
        if drawn.isEmpty && !tokens.isEmpty {
            let tinySize = min(max(nameAvailH, 1), charSize)
            let first = String(tokens[0].text.first!)
            drawn.append(DrawnToken(type: .cjk, text: first, h: tinySize, size: tinySize))
            cumH = tinySize
            showEllipsis = false
        }
        if showEllipsis {
            drawn.append(DrawnToken(type: .cjk, text: "…", h: ellipsisH, size: charSize))
        }
        return drawn.map { NameToken(type: $0.type, text: $0.text, h: $0.h, size: $0.size) }
    }
}

// MARK: - SMALL 档 ← weekGridMinimumTodayData + pushTodayData(SMALL)

/// WeekGrid systemSmall 且宽 <150pt: 不再"折叠成单列的网格脸", 直接渲染今日课程·小
/// (数据侧 weekGridMinimumTodayData: WeekData → 今日 WidgetData, 纯函数;
///  原版本 今日·小已删纯文本脸改走常规渲染器 → iOS 直接复用 TodayWidgetEntryView)
private struct WeekGridMinimumTodayFace: View {
    let entry: WeekGridWidgetEntry

    var body: some View {
        TodayWidgetEntryView(entry: entry.minimumTodayEntry)
    }
}

struct WeekGridWidget: Widget {
    static let supportedFamilies: [WidgetFamily] = [.systemSmall, .systemLarge]

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeekGridWidgetV19", provider: WeekGridWidgetProvider()) { entry in
            WeekGridWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(L10n.format("widget_week_grid_label"))
        // The two independent wide kinds own the medium (4×2) grid family.
        .supportedFamilies(Self.supportedFamilies)
        // iOS 17+ 系统边距关闭, 维持既有自管 padding 布局 (iOS 16 及以下 no-op)
        .sleepyContentMarginsDisabled()
    }
}
