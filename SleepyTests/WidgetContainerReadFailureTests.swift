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

    // MARK: - C2: 容器不可用形态, 装载输出带读取失败语义

    func testLoaderFallbackCarriesReadFailureSemanticsWhenGroupUnresolvable() async throws {
        // 构造容器不可用形态: 注入一个空 repo (等价于 AppGroupResolver 回退到
        // 本进程私有 Documents 后读不到主 app 共享库 — 表集合为空)。
        // 主 app 测试进程 containerUnavailable() 恒 false, 因此锁两层:
        //   1) 数据层 fallback 本身 hasTable=false (真读不到);
        //   2) 把 widget 进程会打的 containerUnavailable 标志叠上后,
        //      titleKey 必须是读取失败而非「无课表」。
        let emptyRepo = ScheduleRepository(try AppDatabase.inMemory())
        let today = DateUtils.parseDate("2026-12-14")!

        let todayData = await TodayWidgetLoader.loadData(kind: "TodayWidgetRV", now: today, repository: emptyRepo)
        XCTAssertFalse(todayData.hasTable)
        var unavailableToday = todayData
        unavailableToday.containerUnavailable = true
        XCTAssertEqual(WidgetEmptyState.titleKey(for: unavailableToday), WidgetEmptyState.containerUnavailableKey)

        let twoDayData = await TwoDayWidgetDataLoader.loadData(kind: "TwoDayWidgetRV", now: today, repository: emptyRepo)
        XCTAssertFalse(twoDayData.hasTable)
        var unavailableTwoDay = twoDayData
        unavailableTwoDay.containerUnavailable = true
        XCTAssertEqual(WidgetEmptyState.titleKey(for: unavailableTwoDay), WidgetEmptyState.containerUnavailableKey)

        let weekData = await WeekGridWidgetLoader.loadWeekData(kind: "WeekGridWidgetV19", now: today, repository: emptyRepo)
        XCTAssertFalse(weekData.hasTable)
        var unavailableWeek = weekData
        unavailableWeek.containerUnavailable = true
        XCTAssertEqual(WidgetEmptyState.titleKey(for: unavailableWeek), WidgetEmptyState.containerUnavailableKey)

        let listData = await WeekListWidgetDataLoader.loadData(kind: "WeekListWidgetRV", now: today, repository: emptyRepo)
        XCTAssertFalse(listData.hasTable)
        var unavailableList = listData
        unavailableList.containerUnavailable = true
        XCTAssertEqual(WidgetEmptyState.titleKey(for: unavailableList), WidgetEmptyState.containerUnavailableKey)

        let wideData = await WeekGridWideDataLoader.load(kind: "WeekGridVerticalWidget", now: today, repository: emptyRepo)
        XCTAssertFalse(wideData.hasTable)
        var unavailableWide = wideData
        unavailableWide.containerUnavailable = true
        XCTAssertEqual(WidgetEmptyState.titleKey(for: unavailableWide), WidgetEmptyState.containerUnavailableKey)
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
            XCTAssertTrue(source.contains("containerUnavailable: WidgetLoader.containerUnavailable()")
                          || source.contains("containerUnavailable = WidgetLoader.containerUnavailable()"),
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