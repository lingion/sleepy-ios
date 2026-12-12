// WidgetContainerReadFailureTests.swift — AppGroup 读端防误报 (Task 7 C 线)
// 历史事故线「小组件误报无课表」的回归防线:
//   C1 空态语义三分纯逻辑: 占位脸 → 示例 / 容器不可用 → 读取失败 / 真空表 → 创建提示;
//   C2 容器不可用形态下 provider 数据输出不得带「无课表」语义
//      (containerUnavailable=true 时 titleKey 绝不返回 widget_create_schedule);
//   C3 主 app 进程回退沙箱 = 真实存储, 空表即真空表 (不误报「读取失败」);
//   C4 五语文案键在主 app 与 widget extension 资源包都存在且互异;
//   C5 结构锁: 全部 provider placeholder 标 isPlaceholder, 全部装载 fallback
//      标 containerUnavailable, 全部空态渲染走 WidgetEmptyState.titleKey。
// 锁语义标志, 不锁像素。手法沿用 AlignmentV110SmallTests (#filePath 源码锁,
// 真机宿主源不在盘 XCTSkip) 与 WidgetLogicTests (真数据层装载链)。

import XCTest
import WidgetKit
@testable import Sleepy

final class WidgetContainerReadFailureTests: XCTestCase {

    // MARK: - C1: 空态语义三分 (纯逻辑)

    func testPlaceholderNeverReportsCreateSchedule() {
        // 占位脸 = 画廊/加载示例, 无论 hasTable/container 标志如何都不是「无课表」
        XCTAssertEqual(WidgetEmptyState.titleKey(hasTable: false, isPlaceholder: true, containerUnavailable: false),
                       WidgetEmptyState.placeholderKey)
        XCTAssertEqual(WidgetEmptyState.titleKey(hasTable: false, isPlaceholder: true, containerUnavailable: true),
                       WidgetEmptyState.placeholderKey)
    }

    func testContainerUnavailableReportsReadFailureNotCreateSchedule() {
        XCTAssertEqual(WidgetEmptyState.titleKey(hasTable: false, isPlaceholder: false, containerUnavailable: true),
                       WidgetEmptyState.containerUnavailableKey)
        XCTAssertNotEqual(WidgetEmptyState.titleKey(hasTable: false, isPlaceholder: false, containerUnavailable: true),
                          WidgetEmptyState.createScheduleKey,
                          "「有课表但读不到」不得渲染成「无课表」空态文案")
    }

    func testGenuineEmptyTableKeepsLegacyCreateScheduleSemantics() {
        XCTAssertEqual(WidgetEmptyState.titleKey(hasTable: false, isPlaceholder: false, containerUnavailable: false),
                       WidgetEmptyState.createScheduleKey, "真空表语义不变 (零回归)")
    }

    func testHasTableIgnoresUnavailableFlag() {
        // 有表时标志不影响 (渲染端 hasTable 分支根本不进空态)
        XCTAssertEqual(WidgetEmptyState.titleKey(hasTable: true, isPlaceholder: false, containerUnavailable: true),
                       WidgetEmptyState.createScheduleKey)
    }

    func testContainerUnavailableOnlyInWidgetProcess() {
        XCTAssertTrue(WidgetEmptyState.containerUnavailable(groupResolved: false, isWidgetProcess: true))
        XCTAssertFalse(WidgetEmptyState.containerUnavailable(groupResolved: true, isWidgetProcess: true))
        XCTAssertFalse(WidgetEmptyState.containerUnavailable(groupResolved: false, isWidgetProcess: false),
                       "主 app 沙箱回退即真实存储, 空表不是读取失败")
        XCTAssertFalse(WidgetEmptyState.containerUnavailable(groupResolved: true, isWidgetProcess: false))
    }

    // MARK: - C2: 容器不可用形态, 装载输出带读取失败语义 (行为级, 走生产判定路径)

    func testContainerUnavailableJudgementIsInjectableAndMatchesProductionRule() {
        // 生产判定入口本身: 注入解析失败形态 = widget 进程读不到, 其余组合恒 false。
        XCTAssertTrue(WidgetLoader.containerUnavailable(groupResolved: false, isWidgetProcess: true))
        XCTAssertFalse(WidgetLoader.containerUnavailable(groupResolved: true, isWidgetProcess: true))
        XCTAssertFalse(WidgetLoader.containerUnavailable(groupResolved: false, isWidgetProcess: false))
        // 无注入 = 生产环境真实判定: 主 app 测试宿主恒 false。
        XCTAssertFalse(WidgetLoader.containerUnavailable())
    }

    func testLoaderFallbackCarriesReadFailureSemanticsWhenGroupUnresolvable() async throws {
        // 容器不可用形态: 空 repo (读不到主 app 共享库, 表集合为空) + 注入
        // groupResolved=false / isWidgetProcess=true — 装载器 fallback 走的是
        // 生产同一条 WidgetLoader.containerUnavailable → WidgetEmptyState 判定链,
        // 输出标志由生产代码自己打上, 测试只手断言, 不手置 (复审 Important 2)。
        let emptyRepo = ScheduleRepository(try AppDatabase.inMemory())
        let today = DateUtils.parseDate("2026-12-14")!

        let todayData = await TodayWidgetLoader.loadData(kind: "TodayWidgetRV", now: today, repository: emptyRepo,
                                                         groupResolved: false, isWidgetProcess: true)
        XCTAssertFalse(todayData.hasTable)
        XCTAssertTrue(todayData.containerUnavailable, "生产 fallback 必须自己携带读取失败标志")
        XCTAssertEqual(WidgetEmptyState.titleKey(for: todayData), WidgetEmptyState.containerUnavailableKey)

        let twoDayData = await TwoDayWidgetDataLoader.loadData(kind: "TwoDayWidgetRV", now: today, repository: emptyRepo,
                                                               groupResolved: false, isWidgetProcess: true)
        XCTAssertFalse(twoDayData.hasTable)
        XCTAssertTrue(twoDayData.containerUnavailable)
        XCTAssertEqual(WidgetEmptyState.titleKey(for: twoDayData), WidgetEmptyState.containerUnavailableKey)

        let weekData = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19", now: today, repository: emptyRepo,
                                                               groupResolved: false, isWidgetProcess: true)
        XCTAssertFalse(weekData.hasTable)
        XCTAssertTrue(weekData.containerUnavailable)
        XCTAssertEqual(WidgetEmptyState.titleKey(for: weekData), WidgetEmptyState.containerUnavailableKey)

        let listData = await WeekListWidgetDataLoader.loadData(kind: "WeekListWidgetRV", now: today, repository: emptyRepo,
                                                               groupResolved: false, isWidgetProcess: true)
        XCTAssertFalse(listData.hasTable)
        XCTAssertTrue(listData.containerUnavailable)
        XCTAssertEqual(WidgetEmptyState.titleKey(for: listData), WidgetEmptyState.containerUnavailableKey)

        let wideData = await WeekGridWideDataLoader.load(kind: "WeekGridVerticalWidget", now: today, repository: emptyRepo,
                                                         groupResolved: false, isWidgetProcess: true)
        XCTAssertFalse(wideData.hasTable)
        XCTAssertTrue(wideData.containerUnavailable)
        XCTAssertEqual(WidgetEmptyState.titleKey(for: wideData), WidgetEmptyState.containerUnavailableKey)

        // Wide 非法 kind 分支同样走生产判定 (load 的 guard 回退)。
        // 边界记录(deferred minor 收口, 生产不可达): guard 回退构造的
        // WeekData(days:[], hasTable:false, containerUnavailable:...) 只带读取失败
        // 标志, 不带 dataForSource 正常路径从 AppPrefs 填的 isDark/themeKey/
        // themeMode/showDate 显示字段(WidgetDataLoaders.swift 182-186 对照
        // 201-208) — 语义上比其他装载器的失败回退轻微失真。不可达论证:
        // 生产全部四个调用点(WeekGridWideWidgetView.swift 23/39/45/94)都传
        // mode.widgetKind, mode 为 WeekGridWideMode 枚举(固定 .vertical/.horizontal
        // 注入, 同文件 110-111/123-124/392-393/404-405), widgetKind 与
        // init?(kind:)(WeekGridWideCore.swift 11-14)按同一 allCases 表往返,
        // 枚举产物必然解析成功 — 非法 kind 只能由测试直接构造字符串进入。
        // 故本断言只锁 containerUnavailable 判定链, 不锁失真的显示字段;
        // 若未来出现字符串直传的合法调用点, 应升级为缺陷报告而非在此放宽。
        let wideBadKind = await WeekGridWideDataLoader.load(kind: "NoSuchKind", now: today, repository: emptyRepo,
                                                            groupResolved: false, isWidgetProcess: true)
        XCTAssertTrue(wideBadKind.containerUnavailable)
        XCTAssertEqual(WidgetEmptyState.titleKey(for: wideBadKind), WidgetEmptyState.containerUnavailableKey)
    }

    // MARK: - C2b: WeekData → WidgetData 转换保真 (复审 Important 1)

    func testWeekGridMinimumTodayDataPreservesEmptyStateFlags() {
        // SMALL 档传播链: WeekGridWidgetEntry.minimumTodayEntry →
        // WidgetCompactHelpers.weekGridMinimumTodayData → TodayWidgetEntryView。
        // 转换丢标志 = 最常见档位又误报「无课表」— 用真源函数锁保真。
        let today = DateUtils.parseDate("2026-12-14")!
        var week = WeekData(days: [], hasTable: false)
        week.containerUnavailable = true
        let converted = WidgetCompactHelpers.weekGridMinimumTodayData(week, today: today)
        XCTAssertTrue(converted.containerUnavailable, "容器不可用标志必须随 WeekData→WidgetData 转换保留")
        XCTAssertEqual(WidgetEmptyState.titleKey(for: converted), WidgetEmptyState.containerUnavailableKey)

        var placeholder = WeekData(days: [], hasTable: false)
        placeholder.isPlaceholder = true
        let convertedPlaceholder = WidgetCompactHelpers.weekGridMinimumTodayData(placeholder, today: today)
        XCTAssertTrue(convertedPlaceholder.isPlaceholder, "画廊占位标志必须随转换保留")
        XCTAssertEqual(WidgetEmptyState.titleKey(for: convertedPlaceholder), WidgetEmptyState.placeholderKey)

        // 无标志输入零回归: 真空表转换后仍是「请先创建课表」。
        let plain = WidgetCompactHelpers.weekGridMinimumTodayData(WeekData(days: [], hasTable: false), today: today)
        XCTAssertFalse(plain.isPlaceholder)
        XCTAssertFalse(plain.containerUnavailable)
        XCTAssertEqual(WidgetEmptyState.titleKey(for: plain), WidgetEmptyState.createScheduleKey)
    }

    func testWeekGridSmallEntryChainKeepsReadFailureSemantics() async throws {
        // 端到端走生产入口: 装载器 (注入解析失败) → WeekGridWidgetEntry.minimumTodayEntry
        // (SMALL 档真实转换点) → titleKey 仍必须是读取失败。
        let emptyRepo = ScheduleRepository(try AppDatabase.inMemory())
        let today = DateUtils.parseDate("2026-12-14")!
        let week = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19", now: today, repository: emptyRepo,
                                                           groupResolved: false, isWidgetProcess: true)
        let entry = WeekGridWidgetEntry(date: today, data: week)
        let small = entry.minimumTodayEntry.data
        XCTAssertTrue(small.containerUnavailable, "SMALL 档 minimumTodayEntry 转换不得丢容器不可用标志")
        XCTAssertEqual(WidgetEmptyState.titleKey(for: small), WidgetEmptyState.containerUnavailableKey)
    }

    func testRealEmptyTableInAppProcessStaysCreateSchedule() async throws {
        // 主 app 进程 (测试宿主): 沙箱即真源 — 空库 fallback 不得带读取失败语义。
        let emptyRepo = ScheduleRepository(try AppDatabase.inMemory())
        let today = DateUtils.parseDate("2026-12-14")!
        let data = await TodayWidgetLoader.loadData(kind: "TodayWidgetRV", now: today, repository: emptyRepo)
        XCTAssertFalse(data.containerUnavailable, "主 app 进程恒 false")
        XCTAssertEqual(WidgetEmptyState.titleKey(for: data), WidgetEmptyState.createScheduleKey)
    }

    func testNonPlaceholderDataWithCoursesIsUnaffected() async throws {
        // 有课表有课的正常路径: 标志全 false, 行为零回归。
        let repo = ScheduleRepository(try AppDatabase.inMemory())
        let tableId = try repo.insertTable(TimeTableEntity(name: "主表", startDate: "2026-12-14", isDefault: true))
        _ = try repo.insertCourse(CourseEntity(groupId: "g", tableId: tableId, courseName: "高等数学",
                                               day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 18,
                                               color: "#FF6750A4"))
        let today = DateUtils.parseDate("2026-12-14")!
        let data = await TodayWidgetLoader.loadData(kind: "TodayWidgetRV", now: today, repository: repo)
        XCTAssertTrue(data.hasTable)
        XCTAssertFalse(data.isPlaceholder)
        XCTAssertFalse(data.containerUnavailable)
        XCTAssertEqual(data.courses.count, 1)
    }

    // MARK: - C4: 五语文案键 (主 app + widget extension 资源包)

    private var projectRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static let locales = ["en", "es", "ja", "zh-Hans", "zh-Hant"]

    func testEmptyStateKeysExistInAllLocalesBothBundles() throws {
        for bundleDir in ["Sleepy/resources", "Sleepy/resources-ext"] {
            for locale in Self.locales {
                let url = projectRoot.appendingPathComponent("\(bundleDir)/\(locale).lproj/Localizable.strings")
                guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                    throw XCTSkip("资源不在盘(真机宿主?): \(url.path)")
                }
                for key in [WidgetEmptyState.placeholderKey, WidgetEmptyState.containerUnavailableKey,
                            WidgetEmptyState.createScheduleKey] {
                    XCTAssertTrue(text.contains("\"\(key)\" = "), "\(bundleDir)/\(locale) 缺键 \(key)")
                }
            }
        }
    }

    func testThreeEmptyStateTextsAreDistinctInEveryLocale() throws {
        // 三种语义文案必须互异 — 相同文案 = 用户无法区分「示例/读不到/真空表」。
        for locale in Self.locales {
            let url = projectRoot.appendingPathComponent("Sleepy/resources/\(locale).lproj/Localizable.strings")
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                throw XCTSkip("资源不在盘(真机宿主?): \(url.path)")
            }
            func value(_ key: String) -> String? {
                let ns = text as NSString
                let marker = "\"\(key)\" = \""
                let r = ns.range(of: marker)
                guard r.location != NSNotFound else { return nil }
                let rest = ns.substring(from: r.location + r.length) as NSString
                let end = rest.range(of: "\";")
                guard end.location != NSNotFound else { return nil }
                return rest.substring(to: end.location)
            }
            let placeholder = value(WidgetEmptyState.placeholderKey)
            let unavailable = value(WidgetEmptyState.containerUnavailableKey)
            let create = value(WidgetEmptyState.createScheduleKey)
            XCTAssertNotNil(placeholder, locale)
            XCTAssertNotNil(unavailable, locale)
            XCTAssertNotNil(create, locale)
            XCTAssertNotEqual(placeholder, unavailable, locale)
            XCTAssertNotEqual(unavailable, create, locale)
            XCTAssertNotEqual(placeholder, create, locale)
        }
    }

    // MARK: - C5: 结构锁 (源码级, 真机宿主 XCTSkip)

    private func sourceText(_ relativePath: String) throws -> String {
        let url = projectRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 结构锁需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    func testAllProviderPlaceholdersAreMarkedAsPlaceholder() throws {
        let providers: [(path: String, marker: String)] = [
            ("Sleepy/widget/TodayWidgetView.swift", "hasTable: false, isPlaceholder: true"),
            ("Sleepy/widget/TwoDayWidgetView.swift", "hasTable: false, isPlaceholder: true"),
            ("Sleepy/widget/WeekGridWidgetView.swift", "hasTable: false, isPlaceholder: true"),
            ("Sleepy/widget/WeekGridWideWidgetView.swift", "hasTable: false, isPlaceholder: true"),
            ("Sleepy/widget/WeekListWidgetView.swift", "hasTable: false, isPlaceholder: true"),
            ("Sleepy/widget/WeekViewWidgetView.swift", "hasTable: false, isPlaceholder: true"),
            ("Sleepy/widget/LockScreenCourseWidget.swift", "hasTable: false, isPlaceholder: true")
        ]
        for provider in providers {
            let source = try sourceText(provider.path)
            XCTAssertTrue(source.contains(provider.marker),
                          "\(provider.path) placeholder 必须标 isPlaceholder — 否则画廊占位脸误报无课表")
        }
    }

    func testAllLoaderFallbacksCarryContainerUnavailable() throws {
        let loaders = [
            "Sleepy/widget/WidgetDataLoaders.swift",
            "Sleepy/widget/TwoDayWidgetView.swift",
            "Sleepy/widget/WeekListWidgetView.swift"
        ]
        for path in loaders {
            let source = try sourceText(path)
            XCTAssertTrue(source.contains("containerUnavailable: WidgetLoader.containerUnavailable(")
                          || source.contains("containerUnavailable = WidgetLoader.containerUnavailable("),
                          "\(path) 装载 fallback 必须携带容器不可用判定")
        }
    }

    func testAllEmptyStateRenderersUseSemanticTitleKey() throws {
        // 空态文案一律经 WidgetEmptyState.titleKey, 禁止再直写 widget_create_schedule。
        let views = [
            "Sleepy/widget/TodayWidgetView.swift",
            "Sleepy/widget/TwoDayWidgetView.swift",
            "Sleepy/widget/WeekGridWidgetView.swift",
            "Sleepy/widget/WeekGridWideWidgetView.swift",
            "Sleepy/widget/WeekListWidgetView.swift",
            "Sleepy/widget/WeekViewWidgetView.swift",
            "Sleepy/widget/LockScreenCourseWidget.swift"
        ]
        for path in views {
            let source = try sourceText(path)
            XCTAssertTrue(source.contains("WidgetEmptyState.titleKey("),
                          "\(path) 空态渲染必须走 WidgetEmptyState.titleKey")
            XCTAssertFalse(source.contains("L10n.format(\"widget_create_schedule\")"),
                           "\(path) 禁止直写无课表文案 — 会绕过占位/容器不可用区分")
        }
    }
}
