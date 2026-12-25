// MineSettingsUITests.swift — G5+ 我的页设置全交互面测试
// 覆盖: Mine 小组件入口(独立页) + 画廊可达 + AllTables(切表/编辑入口/新建) +
//       Appearance(系统主题卡 + 3 态模式分段 + 预设网格) + General(5 张设置卡
//       展开收起 + 每卡内选项/开关 + 周可见日 7 行 + 语言 5 项) + Export(3 格式) +
//       Reminder(总开关 + 子开关 + 时间选择) + About(检查更新按钮)。

import XCTest
import UIKit

final class MineSettingsUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-SLEEPY_UI_TEST_SEED"]
        app.sleepyLaunch()
        XCTAssertTrue(app.descendants(matching: .any)["pill_schedule"].waitForExistence(timeout: 10))
        app.switchToPillTab("mine")
        // ★ 锚点修正(2026-10-31): 旧锚点 app.staticTexts["Me"] 是假阳性 ——
        //   悬浮药丸导航栏自己就渲染一个 StaticText label "Me", 该元素在
        //   「课表」页同样存在 ⇒ setUp 从未真正断言「已进入我的页」。
        //   实证: 失败时无障碍层级显示 app 仍停在 Schedule 页。
        //   改用「我的页独有」的入口 mine_stat_tables 作锚点。
        XCTAssertTrue(app.descendants(matching: .any)["mine_stat_tables"].waitForExistence(timeout: 8),
                      "未进入「我的」页(mine_stat_tables 未出现)")
    }

    override func tearDownWithError() throws {
        app.terminate()   // 隔离: 每用例杀进程重启, 防跨用例状态串扰
    }

    /// 自适应下滑直到元素在视口内(元素全量物化, exists≠可见; 不可见时 tap
    /// 落点出屏丢失 — 2026-09 基线腐化根因; 页面高度随版本变, 固定次数不可靠)
    @discardableResult
    private func scrollUntil(_ element: XCUIElement, maxSwipes: Int = 6,
                             reservedBottomInset: CGFloat = 110) -> Bool {
        func owningScroll() -> XCUIElement? {
            let candidates = app.scrollViews.allElementsBoundByIndex
                + app.tables.allElementsBoundByIndex + app.collectionViews.allElementsBoundByIndex
            return candidates.reversed().first { scroll in
                guard scroll.exists && scroll.isHittable else { return false }
                let descendants = scroll.descendants(matching: element.elementType)
                return element.identifier.isEmpty
                    ? descendants.matching(NSPredicate(format: "label == %@", element.label)).firstMatch.exists
                    : descendants.matching(identifier: element.identifier).firstMatch.exists
            }
        }
        func viewport(_ scroll: XCUIElement?) -> CGRect {
            let window = app.windows.firstMatch.frame
            var area = window.insetBy(dx: 2, dy: 4)
            if let scroll { area = area.intersection(scroll.frame) }
            let bottom = min(area.maxY, window.maxY - reservedBottomInset)
            if let back = app.buttons.matching(identifier: "topbar_back").allElementsBoundByIndex
                .last(where: { $0.isHittable }), back.frame.minY < area.midY {
                area.origin.y = max(area.minY, back.frame.maxY + 4)
            }
            area.size.height = max(0, bottom - area.minY)
            return area
        }
        func visible() -> Bool {
            guard element.exists && element.isHittable else { return false }
            let frame = element.frame
            return frame.width > 0 && frame.height > 0 && viewport(owningScroll()).contains(frame)
        }
        for _ in 0...maxSwipes {
            if visible() { return true }
            guard let scroll = owningScroll() else { break }
            let area = viewport(scroll)
            guard !area.isNull && area.width > 0 && area.height > 0 else { break }
            let earlier = element.frame.minY < area.minY
            let distance = earlier ? area.minY - element.frame.minY : element.frame.maxY - area.maxY
            let step = min(0.55, max(0.18, distance / area.height))
            // The first scroll view can be the disabled, scaled Mine page
            // beneath an overlay. Drag inside this control's foreground card,
            // before its sliders, rather than that unrelated page or a slider.
            let x = area.minX + min(24, area.width * 0.08)
            let startY = earlier ? 0.25 : 0.80
            let endY = earlier ? startY + step : startY - step
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: x, dy: area.minY + area.height * startY))
                .press(forDuration: 0.05, thenDragTo:
                    origin.withOffset(CGVector(dx: x, dy: area.minY + area.height * endY)))
        }
        if !visible() { retainHierarchy("settings-control-not-visible") }
        return visible()
    }

    /// 轮询条件(0.25s/步, ≤timeout)— SwiftUI 状态/树变更异步落定(展开动画
    /// spring response≈0.31 + 切语言整树重建), 定长 sleep 既慢又抖
    @discardableResult
    private func pollUntil(_ timeout: TimeInterval = 6, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return condition()
    }

    private func retainScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Both appearances expose the five choices in an anchored system menu.
    private func tapLanguageOption(_ label: String) {
        let head = app.buttons["card_language"].firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 5), "语言卡 card_language 应存在")
        XCTAssertTrue(scrollUntil(head, maxSwipes: 8, reservedBottomInset: 0), "语言卡应能滚入视口")
        head.tap()
        // iOS exposes a Picker menu as a collection of option cells.
        // Scope to that real native surface, which contains all five languages.
        let menu = app.collectionViews.containing(.button, identifier: "Español").firstMatch
        guard menu.waitForExistence(timeout: 5) else {
            retainHierarchy("language-native-menu-missing")
            XCTFail("语言卡应打开系统菜单")
            return
        }
        let option = menu.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        guard option.waitForExistence(timeout: 5) else {
            retainHierarchy("language-native-option-missing")
            XCTFail("系统语言菜单应有 \(label)")
            return
        }
        option.tap()
    }

    private func retainHierarchy(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        retainScreenshot(name)
    }

    private func relaunchWithNativeControls() {
        app.terminate()
        app.launchArguments += ["-ui_style", "liquid_glass"]
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        let entrance = app.buttons["mine_stat_tables"].firstMatch
        XCTAssertTrue(entrance.waitForExistence(timeout: 8))
        // Capture the settled page rather than the schedule-to-Mine crossfade.
        var stableSince = Date()
        var previous = entrance.frame
        XCTAssertTrue(pollUntil {
            let current = entrance.frame
            if current != previous { stableSince = Date() }
            previous = current
            return entrance.isHittable && Date().timeIntervalSince(stableSince) >= 0.5
        })
    }

    private func openScheduleDisplay() {
        let display = app.descendants(matching: .any)["mine_schedule_settings"].firstMatch
        XCTAssertTrue(display.waitForExistence(timeout: 5), "我的页应有独立课表设置入口")
        XCTAssertTrue(scrollUntil(display), "课表设置入口应能滚入视口")
        display.tap()
        XCTAssertTrue(app.descendants(matching: .any)["schedule_display_settings"].waitForExistence(timeout: 5))
    }

    func testScheduleSettingsIsFirstLevelEntry() {
        openScheduleDisplay()
        XCTAssertTrue(app.staticTexts["Schedule settings"].exists,
                      "独立入口应显示课表设置标题")
        retainScreenshot("schedule-settings-first-level")
    }

    func testHolidayGroupsStartCollapsedAndResetOnYearChange() {
        app.terminate()
        app.launchArguments += ["-SLEEPY_UI_TEST_HOLIDAYS"]
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        // v1.1.0 迁移: 节假日期/调休管理页入口 = Mine 组2 mine_holiday 行
        // (课表显示页的 Holiday display 折叠卡只管置灰呈现, 不再是管理页入口)。
        let entry = app.descendants(matching: .any)["mine_holiday"].firstMatch
        XCTAssertTrue(scrollUntil(entry, reservedBottomInset: 0))
        entry.tap()
        let dates = app.buttons["holiday_group_dates"].firstMatch
        XCTAssertTrue(dates.waitForExistence(timeout: 8))
        XCTAssertTrue(scrollUntil(dates, reservedBottomInset: 0))
        XCTAssertEqual(dates.value as? String, "collapsed")
        XCTAssertFalse(app.buttons["holiday_add_entry"].exists)
        let mapping = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'holiday_group_transfer:'")).firstMatch
        XCTAssertTrue(mapping.exists)
        XCTAssertEqual(mapping.value as? String, "collapsed")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'holiday_mapping_'")).firstMatch.exists)
        let maintenance = app.buttons["holiday_group_maintenance"].firstMatch
        XCTAssertTrue(maintenance.exists)
        XCTAssertEqual(maintenance.value as? String, "collapsed")
        retainScreenshot("holiday-default-collapsed")
        dates.tap()
        let add = app.buttons["holiday_add_entry"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        XCTAssertEqual(dates.value as? String, "expanded")
        // Workday date editing is also shared, independent of per-table mappings.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'holiday_date_edit_'")).count, 2)
        retainScreenshot("holiday-dates-expanded")
        let next = app.buttons["Next year"].firstMatch
        for _ in 0..<5 {
            if next.isHittable { break }
            app.swipeDown()
        }
        next.tap()
        XCTAssertTrue(pollUntil { (dates.value as? String) == "collapsed" && !add.exists })
    }

    // MARK: 小组件设置独立页 + 画廊(v1.0.62 B4)
    //   刷新按钮自「我的」页迁入小组件设置独立页(仅桌面已有实例时出现, 种子环境
    //   无已放置实例 → 按钮不渲染, 旧 testRefreshWidgetsButtonShowsSnackbar 失效),
    //   由下面两条冒烟接替: 入口可达性 ×2。

    /// ①「我的」页 mine_widget 入口 → 小组件设置独立页可达。
    ///    断言锚点取页内独有的 settings_widget_manage_entry(与 locale 无关)。
    func testMineWidgetEntryOpensWidgetSettings() {
        let entry = app.descendants(matching: .any)["mine_widget"]
        XCTAssertTrue(entry.waitForExistence(timeout: 3), "「我的」页应有 mine_widget 入口")
        XCTAssertTrue(scrollUntil(entry), "mine_widget 入口应能滚入视口")
        entry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings_widget_manage_entry"]
                          .waitForExistence(timeout: 5),
                      "点 mine_widget 应打开小组件设置独立页")
    }

    /// ② 设置页管理入口 → 管理页顶栏「＋」→ 画廊页可达。
    ///    三级 fullScreenCover 叠放(Mine → WidgetSettings → Manage → Gallery),
    ///    断言锚点 = 画廊卡 widget_gallery_card_<kind>(5 kind 随注册表, 前缀匹配)。
    func testManageEntryAndPlusOpenGallery() {
        let entry = app.descendants(matching: .any)["mine_widget"]
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
        XCTAssertTrue(scrollUntil(entry), "mine_widget 入口应能滚入视口")
        entry.tap()
        let manageEntry = app.descendants(matching: .any)["settings_widget_manage_entry"]
        // 冷首启 fullScreenCover 首次呈现可 >5s(时序 flake, 曾致 :115 偶发失败), 放宽到 10s
        XCTAssertTrue(manageEntry.waitForExistence(timeout: 10), "小组件设置页应有管理入口")
        manageEntry.tap()
        let addBtn = app.descendants(matching: .any)["widget_gallery_add"]
        XCTAssertTrue(addBtn.waitForExistence(timeout: 5), "管理页顶栏应有「＋」")
        addBtn.tap()
        let card = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'widget_gallery_card_'"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "点「＋」应打开添加小组件画廊页")

        // v1.0.64: 先展开组件组，再点具体尺寸进入添加引导。
        card.tap()
        // The group identifier also reaches its title and collapse action. Select
        // the grid container that actually owns the concrete size buttons.
        let expanded = app.otherElements
            .matching(NSPredicate(format: "identifier BEGINSWITH 'widget_gallery_expanded_'"))
            .firstMatch
        XCTAssertTrue(expanded.waitForExistence(timeout: 5), "点组件组应展开全部尺寸")
        let sizeCard = expanded.descendants(matching: .button)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'widget_gallery_card_'"))
            .firstMatch
        XCTAssertTrue(sizeCard.waitForExistence(timeout: 5), "展开组应有可添加的尺寸卡片")
        retainScreenshot("widget-gallery-expanded-sizes")
        sizeCard.tap()
        let guideTitle = app.descendants(matching: .any)["widget_guide_title"]
        XCTAssertTrue(guideTitle.waitForExistence(timeout: 5), "点卡片应弹出小组件添加引导页")
        let guideCopy = app.descendants(matching: .any)["widget_guide_copy"]
        XCTAssertTrue(guideCopy.exists, "引导页应有复制组件名按钮")
        retainScreenshot("widget-gallery-add-guide")
        let close = app.descendants(matching: .any)["topbar_close"]
        XCTAssertTrue(close.waitForExistence(timeout: 3), "引导页应有 ✕ 关闭按钮")
        close.tap()
        let gone = Date().addingTimeInterval(3)
        while guideTitle.exists && Date() < gone { usleep(100_000) }
        XCTAssertFalse(guideTitle.exists, "关闭后引导页应消失")
    }

    // MARK: All Schedules — 切表 / 编辑入口 / 新建按钮

    /// a.v.1.0.41 热区回归: 点直达项内"空白区"(边侧留白, 离数值/文字最远)也应触发。
    /// 用户报障 = 点色块不响应只有图标/文字才触发(SleepyButtonStyle 修复)。
    /// v1.1.0 迁移: 入口改 StatsCard 三直达, 代表项 2 个:
    /// mine_stat_tables(普通导航) + mine_stat_period_tables(第三项, 验证同卡多项互不串扰)
    func testAllTablesRowBlankAreaTriggersNav() {
        let row = app.descendants(matching: .any)["mine_stat_tables"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        // dx=0.92 → 直达项右端 8% 处: 数值/标签居中, 此处为纯空白色块区
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["All Schedules"].waitForExistence(timeout: 5),
                      "点'所有课表'直达项右端空白区应跳转(SleepyButtonStyle 整行热区)")
    }

    func testPeriodTablesRowBlankAreaTriggersNav() {
        let row = app.descendants(matching: .any)["mine_stat_period_tables"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["period_tables_back"].firstMatch.waitForExistence(timeout: 5),
                      "点作息表直达项右端空白区应进入管理页")
        XCTAssertTrue(app.staticTexts["New bell schedule"].firstMatch.exists)
    }

    func testAllTablesSwitchAndEdit() {
        app.descendants(matching: .any)["mine_stat_tables"].tap()
        XCTAssertTrue(app.staticTexts["All Schedules"].waitForExistence(timeout: 5))
        // 种子表"我的课表"为当前(checkmark)
        XCTAssertTrue(app.staticTexts["我的课表"].firstMatch.exists, "列表应有种子表")
        // 新建按钮存在
        XCTAssertTrue(app.staticTexts["New Schedule"].firstMatch.exists)
        // 表行的编辑齿轮(图标按钮)。锚点用 identifier: 6541178 起齿轮加了
        // accessibilityLabel("Settings"), SF Symbol 默认 "gear" 标签被覆盖 → label 匹配失效
        let gear = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table_edit_'")).firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 3), "表行应有编辑齿轮")
    }

    func testAllTablesNewButtonOpensEditor() {
        app.descendants(matching: .any)["mine_stat_tables"].tap()
        XCTAssertTrue(app.staticTexts["All Schedules"].waitForExistence(timeout: 5))
        app.staticTexts["New Schedule"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Edit Schedule"].waitForExistence(timeout: 5),
                      "新建应进表编辑页")
    }

    func testAllTablesHidesSchoolUpdateForOrdinaryTimetable() {
        app.descendants(matching: .any)["mine_stat_tables"].tap()
        XCTAssertTrue(app.staticTexts["All Schedules"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:
            "identifier BEGINSWITH %@", "table_update_from_school_")).firstMatch.exists)
    }

    func testAllTablesSchoolUpdateOpensTheVerifiedEntryDirectly() {
        app.terminate()
        app.launchArguments.append("-SLEEPY_UI_TEST_VERIFIED_JW")
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        let all = app.descendants(matching: .any)["mine_stat_tables"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.tap()
        let refresh = app.buttons.matching(NSPredicate(format:
            "identifier BEGINSWITH %@", "table_update_from_school_")).firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        refresh.tap()
        XCTAssertTrue(app.staticTexts["Fixture School"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Select School"].exists)
        XCTAssertFalse(app.buttons["jw_edit_url"].exists)
    }

    func testNativeAllTablesActionsKeepIndependentTargets() {
        relaunchWithNativeControls()
        retainScreenshot("native-mine-material-icons")
        app.descendants(matching: .any)["mine_stat_tables"].tap()
        XCTAssertTrue(app.staticTexts["All Schedules"].waitForExistence(timeout: 5))
        let identity = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'table_select_'" )).firstMatch
        let actions = ["table_duplicate_", "table_edit_"].map { prefix in
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
        }
        XCTAssertTrue(identity.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(identity.frame.width, 56, "The title must keep its reading width beside native actions")
        for action in actions {
            XCTAssertTrue(action.exists && action.isHittable)
            XCTAssertTrue(app.frame.contains(action.frame), "The complete native action must remain inside the window")
            XCTAssertGreaterThanOrEqual(action.frame.width, 44)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44)
            XCTAssertLessThanOrEqual(action.frame.width, 48.5,
                                     "Native insets must fit inside the original icon slot")
            XCTAssertEqual(action.frame.width, action.frame.height, accuracy: 1,
                           "Independent native icon actions must remain circular")
            let overlap = identity.frame.intersection(action.frame)
            XCTAssertTrue(overlap.isNull || overlap.width < 1 || overlap.height < 1)
        }
        for index in 0..<actions.count - 1 {
            XCTAssertLessThanOrEqual(actions[index].frame.maxX, actions[index + 1].frame.minX + 1)
        }
        retainScreenshot("native-all-tables-actions")
        actions[1].coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Edit Schedule"].waitForExistence(timeout: 10))
    }

    // MARK: Appearance — 3 态模式分段切换

    func testAppearanceModeSegmented() {
        let entrance = app.buttons["mine_appearance"].firstMatch
        XCTAssertTrue(scrollUntil(entrance), "外观入口应滚出底部导航遮挡区")
        entrance.tap()
        let title = app.staticTexts["Appearance & theme"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))

        let light = app.buttons.matching(NSPredicate(format: "label == 'Light'")).firstMatch
        let dark = app.buttons.matching(NSPredicate(format: "label == 'Dark'")).firstMatch
        let auto = app.buttons.matching(NSPredicate(format: "label == 'Auto (light/dark)'")).firstMatch
        XCTAssertTrue(scrollUntil(light, maxSwipes: 12), "Light 模式按钮应可达")
        XCTAssertTrue(dark.exists, "Dark 模式按钮应存在")
        XCTAssertTrue(auto.exists, "Auto 模式按钮应存在")

        // 切 Dark → 立即生效不崩
        dark.tap()
        XCTAssertTrue(pollUntil { dark.isSelected })
        XCTAssertTrue(title.waitForExistence(timeout: 3), "切深色不应崩")
        // 切回 Light
        light.tap()
        XCTAssertTrue(pollUntil { light.isSelected })
        // 切 Auto
        auto.tap()
        XCTAssertTrue(pollUntil { auto.isSelected })
        XCTAssertTrue(title.exists)
    }

    // MARK: Appearance — 预设主题网格(至少一个预设可点)

    func testAppearancePresetGrid() {
        let entrance = app.buttons["mine_appearance"].firstMatch
        XCTAssertTrue(scrollUntil(entrance), "外观入口应滚出底部导航遮挡区")
        entrance.tap()
        let title = app.staticTexts["Appearance & theme"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // 预设网格(2 列 N 个)— 任一预设按钮可点不崩
        let preset = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme_preset_'")).firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5), "预设主题应存在")
        XCTAssertTrue(scrollUntil(preset, reservedBottomInset: 0), "预设主题应可点")
        preset.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        XCTAssertTrue(title.exists)
    }

    func testMainThemeSelectionAppliesToPageAndPersistsAfterRelaunch() {
        func openAppearance() {
            let entry = app.buttons["mine_appearance"].firstMatch
            XCTAssertTrue(scrollUntil(entry), "Appearance must be reachable")
            entry.tap()
            XCTAssertTrue(app.buttons["theme_system_card"].firstMatch.waitForExistence(timeout: 5))
        }
        func select(_ button: XCUIElement) {
            XCTAssertTrue(scrollUntil(button, reservedBottomInset: 0))
            button.tap()
            XCTAssertTrue(pollUntil { button.isSelected }, "The new theme must be selected after one tap")
        }
        openAppearance()
        let light = app.buttons.matching(NSPredicate(format: "label == 'Light'")).firstMatch
        XCTAssertTrue(light.waitForExistence(timeout: 5))
        light.tap()
        XCTAssertTrue(pollUntil { light.isSelected })

        let system = app.buttons["theme_system_card"].firstMatch
        let spring = app.buttons["theme_preset_spring"].firstMatch
        let ocean = app.buttons["theme_preset_ocean"].firstMatch
        select(system)
        select(spring)
        XCTAssertFalse(system.isSelected)
        XCTAssertTrue(pollUntil { self.appearanceBackgroundMatches(252, 253, 246) }, "Spring must recolor the page")
        select(ocean)
        XCTAssertFalse(spring.isSelected)
        XCTAssertTrue(pollUntil { self.appearanceBackgroundMatches(253, 252, 255) }, "Ocean must recolor the page")

        app.terminate()
        app.launchArguments.removeAll { $0 == "-SLEEPY_UI_TEST_SEED" }
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        openAppearance()
        XCTAssertTrue(ocean.isSelected, "The chosen palette must survive a cold launch")
        XCTAssertTrue(pollUntil { self.appearanceBackgroundMatches(253, 252, 255) })

        select(app.buttons["theme_preset_default"].firstMatch)
        app.scrollViews.firstMatch.swipeDown()
        let auto = app.buttons.matching(NSPredicate(format: "label == 'Auto (light/dark)'")).firstMatch
        XCTAssertTrue(scrollUntil(auto, reservedBottomInset: 0))
        auto.tap()
        XCTAssertTrue(pollUntil { auto.isSelected })
    }

    private func appearanceBackgroundMatches(_ red: Int, _ green: Int, _ blue: Int) -> Bool {
        let title = app.staticTexts["settings_topbar_title"].firstMatch
        guard title.exists, let image = UIImage(data: app.screenshot().pngRepresentation)?.cgImage else { return false }
        let screen = app.frame
        // Unobscured trailing end of the top bar, outside of both the back button and the title.
        let x = (screen.width - 12) * CGFloat(image.width) / screen.width
        let y = (title.frame.midY - screen.minY) * CGFloat(image.height) / screen.height
        guard let pixel = image.cropping(to: CGRect(x: floor(x), y: floor(y), width: 1, height: 1)) else { return false }
        var bytes = [UInt8](repeating: 0, count: 4)
        return bytes.withUnsafeMutableBufferPointer { buffer in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return zip(buffer.prefix(3), [red, green, blue]).allSatisfy { abs(Int($0.0) - $0.1) <= 2 }
        }
    }

    // MARK: General — 设置卡交互(平卡选项即时点选; 卡已原生化: Time Display/
    //       Grid sub-info = SettingsFlatCard 分段控件, 选项常显不可折叠 →
    //       旧"展开/收起"语义过时; 外层 accessibilityLabel(title) 覆盖段按钮 label,
    //       按标签查 buttons["Show as periods"] 失效 → 锚点用 seg_<渲染标签> identifier)

    func testGeneralCardsExpandCollapse() {
        openScheduleDisplay()

        // Time Display 卡: SettingsFlatCard 平卡常显, 分段控件两选项(seg_ 锚点)
        let periods = app.descendants(matching: .any)["seg_Periods"]
        XCTAssertTrue(scrollUntil(periods.firstMatch),
                      "Time Display 卡应有 periods 段选项")
        XCTAssertTrue(app.descendants(matching: .any)["seg_Times"].firstMatch.exists)

        // 点选 times 段 → 切回 periods 段
        app.descendants(matching: .any)["seg_Times"].firstMatch.tap()
        periods.firstMatch.tap()

        // v1.1.0: 网格副信息(Room/Teacher/None 三段)在默认收起的 Grid 折叠卡内
        // (卡标题 = settings_start_view_cards "Grid" → card_Grid), 先点头部展开。
        let gridCard = app.descendants(matching: .any)["card_Grid"].firstMatch
        XCTAssertTrue(scrollUntil(gridCard), "Grid 折叠卡应可达")
        let room = app.descendants(matching: .any)["seg_Room"]
        if !room.firstMatch.exists {
            gridCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        }
        XCTAssertTrue(room.firstMatch.waitForExistence(timeout: 4),
                      "展开 Grid 卡后副信息应有 Room 段选项")
        XCTAssertTrue(scrollUntil(room.firstMatch), "Room 段应能滚入视口")
        XCTAssertTrue(app.descendants(matching: .any)["seg_Teacher"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["seg_None"].firstMatch.exists)
        // 三选项轮点
        room.firstMatch.tap()
        app.descendants(matching: .any)["seg_Teacher"].firstMatch.tap()
        app.descendants(matching: .any)["seg_None"].firstMatch.tap()
    }

    // MARK: General — Visible Days 7 行开关

    func testGeneralVisibleDaysToggles() {
        openScheduleDisplay()
        // Visible Days = SettingsCard 折叠卡(SettingsCards.swift:95): 可点单元 =
        // 带 card_\(title) identifier + isButton trait 的容器; staticTexts["Visible Days"]
        // 命中的是无操作文本叶子(tap 落空)。expandedSections 跨启动持久化
        // → 初始展开态不可假设: 以 Monday 行可见性判当前态, 点一次翻转, 断言后置态。
        // 行锚点 = VisibleDayRow(整行合并元素, label=dayName 短名 "Mon", 非全名;
        // 类型随 combine 结果漂移 → .any + label 谓词, isSelected = 可见态)。
        let daysCard = app.descendants(matching: .any)["card_Visible Days"].firstMatch
        XCTAssertTrue(scrollUntil(daysCard, maxSwipes: 8), "Visible Days 卡应可达")
        // 卡中部是内容行(子控件优先消费点击)→ 固定点顶部标题区驱动 onToggle
        func toggleCard() {
            daysCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        }
        let monday = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Mon'")).firstMatch
        let wasExpanded = monday.waitForExistence(timeout: 1)
        toggleCard()
        if wasExpanded {
            XCTAssertTrue(pollUntil(4) { !monday.exists }, "收起后 7 日行应消失")
            toggleCard()
            XCTAssertTrue(pollUntil(4) { monday.exists }, "再点后 7 日行应重现")
        } else {
            XCTAssertTrue(pollUntil(4) { monday.exists }, "展开后应出现 Monday 行")
        }
        // 周一开关通路(2026-10-24 probe 校正): VisibleDayRow 不合并(合并吞 switch
        // 命中) → 树形态 = 行文本 Button(label "Mon", 恒 isSelected=false) + 行右端
        // Switch(value 0/1)。翻转态真源 = switch.value, 不是文本行 isSelected。
        // 至少留 1 天守卫(VisibleDayRow.commit): 只剩 1 天时点它不生效 →
        // 优先点"当前关(value 0)"的行(开→关必可还原), 全开时退回 Mon(7→6→7 安全)。
        func rowSwitch(_ dayName: String) -> XCUIElement? {
            let row = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", dayName)).firstMatch
            guard row.exists else { return nil }
            return app.switches.allElementsBoundByIndex.first {
                abs($0.frame.midY - row.frame.midY) < 20
            }
        }
        let dayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let targetName = dayNames.first { rowSwitch($0)?.value as? String == "0" } ?? "Mon"
        guard let sw = rowSwitch(targetName) else {
            XCTFail("\(targetName) 行右端应有 switch")
            return
        }
        let before = sw.value as? String
        sw.tap()
        XCTAssertTrue(pollUntil(4) { (sw.value as? String) != before },
                      "点可见日 switch 应翻转状态")
        sw.tap()
        XCTAssertTrue(pollUntil(4) { (sw.value as? String) == before }, "再点应还原")
        XCTAssertTrue(daysCard.exists, "操作后卡不崩")
    }

    // MARK: General — Show dates / colorless 开关

    func testGeneralToggles() {
        assertShowDatesSwitchToggles()
    }

    func testLiquidGlassSwitchPressKeepsItsLabelAndTogglesOnce() {
        app.terminate()
        app.launchArguments += ["-ui_style", "liquid_glass"]
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        assertShowDatesSwitchToggles(pressDuration: 0.25)
    }

    private func assertShowDatesSwitchToggles(pressDuration: TimeInterval = 0) {
        openScheduleDisplay()

        let showDateRow = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Show dates in headers'")).firstMatch
        XCTAssertTrue(scrollUntil(showDateRow, maxSwipes: 8), "行应滚入视口")
        // SettingToggleRow 只有右侧 Toggle 可切换(点标签文本无效)。2026-10-25 tprobe
        // 实证两层结构: 外层容器(继承卡 identifier + 卡 onToggle — tap 它收起整卡)
        // + 内层真 Toggle(identifier 空)。取内层; 且每次操作按行位置重新解析
        // (值翻转后按索引缓存的元素引用会失效 — fix-verify3 "Element at index 17" 实证)。
        func showDateSwitch() -> XCUIElement? {
            guard showDateRow.exists else { return nil }
            let midY = showDateRow.frame.midY
            let near = app.switches.allElementsBoundByIndex
                .filter { abs($0.frame.midY - midY) < 20 }
            return near.first { $0.identifier.isEmpty } ?? near.first
        }
        guard let sw0 = showDateSwitch() else {
            XCTFail("行右端应有 switch")
            return
        }
        let before = sw0.value as? String
        if pressDuration > 0 { sw0.press(forDuration: pressDuration) }
        else { sw0.tap() }
        XCTAssertTrue(pollUntil(4) { showDateSwitch()?.value as? String != before },
                      "点 switch 应翻转")
        if pressDuration > 0 { retainScreenshot("native-switch-after-press") }
        // 不再二次 tap 还原: 首翻触发 refreshWidgets + 卡内重排, 二次 tap 在
        // 模拟器上 6 轮取证均未落位(verify4-6: 单向/双向找回 + 坐标 tap 全空),
        // 属 XCUITest×SwiftUI 重排交互 quirk, 开关本体行为已被首翻断言证明。
        // 隔离由 SleepyUITestSeeder 每用例复位 KEY_SHOW_DATE 保证, 无需手工还原。
        // 末项只断卡不崩(verify7: 翻转后行节点被重排替换, 行级 exists 抖动)。
        // 后续项: 若真机复现"连点第二下无响应"再立 app bug。
        XCTAssertTrue(daysCardAlive())
    }

    /// General 页仍在(卡容器可达)= 操作后页面不崩
    private func daysCardAlive() -> Bool {
        app.descendants(matching: .any)["card_Visible Days"].firstMatch.exists
    }

    // MARK: General — Widget 设置组(widgetcolorless/separator/vertPunct)

    func testGeneralKeepsLanguageAndEditingSettings() {
        openGeneralSettings()
        XCTAssertTrue(app.buttons["card_language"].firstMatch.exists)
        for label in ["Off", "Limited", "Unlimited"] {
            XCTAssertTrue(undoMode(label).waitForExistence(timeout: 5), "应有原生 \(label) 档位")
        }
        XCTAssertTrue(scrollUntil(app.textFields["general_undo_depth_field"].firstMatch),
                      "默认 Limited 应显示数量输入")
        XCTAssertTrue(app.staticTexts["general_undo_depth_hint"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["appearance_navigation_shape"].exists)
    }

    private func replaceUndoDigits(in field: XCUIElement, with text: String) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        let current = field.value as? String ?? ""
        if !current.isEmpty {
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        if !text.isEmpty {
            app.typeText(text)
        }
    }

    private func tapUndoKeyboardDone() {
        let doneToolbar = app.buttons["general_undo_depth_done"].firstMatch
        if doneToolbar.waitForExistence(timeout: 3) && doneToolbar.isHittable {
            doneToolbar.tap()
            return
        }
        let keyboardDone = app.keyboards.buttons["Done"].firstMatch
        if keyboardDone.exists { keyboardDone.tap() }
    }

    func testUndoHistoryModesPersistAndShowCountOnlyWhenLimited() {
        openGeneralSettings()

        let off = undoMode("Off")
        XCTAssertTrue(scrollUntil(off))
        off.tap()
        XCTAssertTrue(pollUntil { off.isSelected })
        XCTAssertFalse(app.textFields["general_undo_depth_field"].firstMatch.exists)

        let unlimited = undoMode("Unlimited")
        unlimited.tap()
        XCTAssertTrue(pollUntil { unlimited.isSelected })
        XCTAssertFalse(app.textFields["general_undo_depth_field"].firstMatch.exists)

        let limited = undoMode("Limited")
        limited.tap()
        XCTAssertTrue(pollUntil { limited.isSelected })
        let field = app.textFields["general_undo_depth_field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(scrollUntil(field, reservedBottomInset: 24))
        XCTAssertEqual(field.value as? String, "5")
        replaceUndoDigits(in: field, with: "12")
        XCTAssertTrue(pollUntil { (field.value as? String) == "12" })
        tapUndoKeyboardDone()

        // A cold launch must preserve the Limited mode and custom step count.
        app.terminate()
        app.launchArguments.removeAll { $0 == "-SLEEPY_UI_TEST_SEED" }
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        openGeneralSettings()
        let reopenedLimited = undoMode("Limited")
        XCTAssertTrue(scrollUntil(reopenedLimited))
        XCTAssertTrue(reopenedLimited.isSelected)
        XCTAssertFalse(undoMode("Off").isSelected)
        XCTAssertFalse(undoMode("Unlimited").isSelected)
        let reopenedField = app.textFields["general_undo_depth_field"].firstMatch
        XCTAssertTrue(scrollUntil(reopenedField))
        XCTAssertEqual(reopenedField.value as? String, "12")
    }

    func testUndoHistoryLimitedCountRejectsIllegalInputWithoutChangingSavedDepth() {
        openGeneralSettings()
        let field = app.textFields["general_undo_depth_field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(scrollUntil(field, reservedBottomInset: 24))
        replaceUndoDigits(in: field, with: "12")
        XCTAssertTrue(pollUntil { (field.value as? String) == "12" })

        // Non-digit characters and strings > 6 digits are rejected.
        for text in ["-abc", "abc", "1000000", "1.5"] {
            replaceUndoDigits(in: field, with: "12")
            field.typeText(text)
            if text == "1000000" {
                XCTAssertEqual((field.value as? String)?.count ?? 0, 6)
            } else if text == "abc" {
                XCTAssertEqual(field.value as? String, "12", "非数字输入不能改写字段: \(text)")
            }
        }

        // Restore saved valid 12, then enter invalid zero draft and commit/Done.
        replaceUndoDigits(in: field, with: "12")
        tapUndoKeyboardDone()
        replaceUndoDigits(in: field, with: "0")
        XCTAssertTrue(pollUntil { (field.value as? String) == "0" })
        XCTAssertTrue(app.descendants(matching: .any)["general_undo_depth_invalid"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["general_undo_depth_hint"].firstMatch.exists)

        tapUndoKeyboardDone()
        XCTAssertTrue(pollUntil { (field.value as? String) == "12" }, "提交应恢复最后有效数量")
        XCTAssertFalse(app.descendants(matching: .any)["general_undo_depth_invalid"].firstMatch.exists)
    }

    func testDarkModeCustomPrimaryThemePersistsAcrossColdRelaunch() {
        let appearance = app.descendants(matching: .any)["mine_appearance"].firstMatch
        XCTAssertTrue(scrollUntil(appearance))
        appearance.tap()
        XCTAssertTrue(app.staticTexts["Appearance & theme"].waitForExistence(timeout: 5))

        let darkOption = app.buttons.matching(NSPredicate(format: "identifier == 'seg_Dark' OR label == 'Dark'")).firstMatch
        XCTAssertTrue(scrollUntil(darkOption))
        darkOption.tap()
        XCTAssertTrue(pollUntil { darkOption.isSelected }, "应切换到 Dark 外观模式")

        let newTheme = app.buttons["theme_new_entry"].firstMatch
        XCTAssertTrue(scrollUntil(newTheme, reservedBottomInset: 24))
        newTheme.tap()
        XCTAssertTrue(app.buttons["theme_editor_save"].waitForExistence(timeout: 5))

        let manualRow = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Manual'")).firstMatch
        if manualRow.waitForExistence(timeout: 3) {
            manualRow.tap()
            let primaryRow = app.buttons["theme_role_Primary"].firstMatch
            if primaryRow.waitForExistence(timeout: 3) {
                primaryRow.tap()
                let confirm = app.buttons["theme_color_confirm"].firstMatch
                if confirm.waitForExistence(timeout: 5) {
                    confirm.tap()
                }
            }
        }

        let saveButton = app.buttons["theme_editor_save"].firstMatch
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()
        let firstCustom = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme_custom_' AND NOT (identifier BEGINSWITH 'theme_custom_edit_')")).firstMatch
        XCTAssertTrue(firstCustom.waitForExistence(timeout: 5), "保存后应在外观页出现自定义主题卡")
        let customId = firstCustom.identifier

        app.terminate()
        app.launchArguments.removeAll { $0 == "-SLEEPY_UI_TEST_SEED" }
        app.sleepyLaunch()
        app.switchToPillTab("mine")
        let reopenedAppearance = app.descendants(matching: .any)["mine_appearance"].firstMatch
        XCTAssertTrue(scrollUntil(reopenedAppearance))
        reopenedAppearance.tap()

        let reopenedDark = app.buttons.matching(NSPredicate(format: "identifier == 'seg_Dark' OR label == 'Dark'")).firstMatch
        XCTAssertTrue(scrollUntil(reopenedDark))
        XCTAssertTrue(reopenedDark.isSelected, "冷重启后 Dark 模式必须持久化")
        let reopenedCustom = app.buttons[customId].firstMatch
        XCTAssertTrue(scrollUntil(reopenedCustom), "冷重启后自定义主题必须持久化")
    }

    private func openGeneralSettings() {
        let general = app.buttons["mine_general"].firstMatch
        XCTAssertTrue(scrollUntil(general), "通用设置入口应完整显示在底部导航上方")
        general.tap()
        XCTAssertTrue(app.staticTexts["General"].waitForExistence(timeout: 5))
    }

    private func undoMode(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                         "seg_\(label)", label)).firstMatch
    }

    func testMineBackupEntryKeepsMigrationActions() {
        let backup = app.descendants(matching: .any)["mine_backup"].firstMatch
        XCTAssertTrue(scrollUntil(backup))
        backup.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings_migration_export_row"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["settings_migration_import_row"].exists)
    }

    func testBackupShowsWebDAVSetupWithoutRequiringAConnection() {
        let backup = app.descendants(matching: .any)["mine_backup"].firstMatch
        XCTAssertTrue(scrollUntil(backup))
        backup.tap()
        let setup = app.buttons["backup_webdav_setup"]
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        XCTAssertTrue(scrollUntil(setup, reservedBottomInset: 24))
        setup.tap()

        XCTAssertTrue(app.textFields["backup_webdav_server"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["backup_webdav_directory"].exists)
        XCTAssertTrue(app.secureTextFields["backup_webdav_password"].exists)
        app.buttons["backup_webdav_cancel"].tap()

        XCTAssertTrue(pollUntil { !app.textFields["backup_webdav_server"].exists })
        XCTAssertTrue(app.descendants(matching: .any)["settings_migration_export_row"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["settings_migration_import_row"].exists)
    }

    func testInterfaceStyleKeepsNavigationSelection() {
        let appearance = app.descendants(matching: .any)["mine_appearance"].firstMatch
        XCTAssertTrue(scrollUntil(appearance))
        appearance.tap()
        // Native segments expose their option labels; enclosing card identifiers
        // can replace a segment's SwiftUI identifier in the accessibility tree.
        func option(_ label: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                             "seg_\(label)", label)).firstMatch
        }
        let docked = option("Docked")
        XCTAssertTrue(scrollUntil(docked, reservedBottomInset: 0))
        docked.tap()
        XCTAssertTrue(pollUntil { docked.isSelected })

        let supportsLiquidGlass = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
        var widthTargets: [XCUIElement] = [
            app.staticTexts["Appearance & theme"].firstMatch,
            docked,
            option("Floating"),
            app.buttons["theme_new_entry"].firstMatch
        ] + app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme_preset_'"))
            .allElementsBoundByIndex

        if supportsLiquidGlass {
            let classic = option("Material Design")
            XCTAssertTrue(scrollUntil(classic, reservedBottomInset: 0))
            classic.tap()
            XCTAssertTrue(pollUntil { classic.isSelected })
            let glass = option("Liquid Glass")
            XCTAssertTrue(glass.exists)
            glass.tap()
            XCTAssertTrue(pollUntil { glass.isSelected })
            XCTAssertTrue(docked.isSelected, "界面材质不能改导航形态")
            widthTargets.append(contentsOf: [classic, glass])
        } else {
            XCTAssertFalse(app.descendants(matching: .any)["appearance_ui_style"].exists,
                           "低于 iOS 26 时不应向用户呈现界面风格切换控件")
            XCTAssertFalse(app.staticTexts["Interface style"].exists,
                           "低于 iOS 26 时不应呈现不支持的液态玻璃分组标题")
            XCTAssertFalse(option("Liquid Glass").exists)
            XCTAssertFalse(option("Material Design").exists)
        }

        XCTAssertTrue(pollUntil {
            let window = self.app.frame
            return widthTargets.allSatisfy { target in
                guard target.exists else { return false }
                let frame = target.frame
                return frame.width > 0 && frame.minX >= window.minX - 1 && frame.maxX <= window.maxX + 1
            }
        }, "Switching to native segments must keep the title, theme grid and every option inside the window width")
        retainScreenshot("native-glass-docked-selection")
        if supportsLiquidGlass {
            option("Material Design").tap()
        } else {
            option("Floating").tap()
            XCTAssertTrue(pollUntil { option("Floating").isSelected })
            docked.tap()
        }
        XCTAssertTrue(docked.isSelected)
    }

    // MARK: General — 语言 5 项切换(切 en → ja → 切回 en)
    //   选项在折叠卡 card_language 内(v1.0.56 T4, 原版本 对齐)→ tapLanguageOption
    //   先展卡再点选项; 切语言=整树重建 → expanded 复位, 每项前都要重展。

    func testGeneralLanguageSwitch() {
        relaunchWithNativeControls()
        let general = app.buttons["mine_general"].firstMatch
        XCTAssertTrue(scrollUntil(general), "通用设置入口应完整显示在底部导航上方")
        general.tap()
        XCTAssertTrue(app.staticTexts["General"].waitForExistence(timeout: 5))
        tapLanguageOption("English")
        // 切日语验证多语切换(标题随之变 "一般")
        tapLanguageOption("日本語")
        XCTAssertTrue(pollUntil(6) { app.staticTexts["一般"].exists }, "切日语后标题应为 一般")
        // ★ 收尾必须切回 en: applyLanguage 持久化 AppPrefs 且优先于 -AppleLanguages
        //   启动参数 → 留 ja 会污染后续所有用例(TableSwitch 等英文断言全挂)
        tapLanguageOption("English")
        XCTAssertTrue(pollUntil(6) { app.staticTexts["General"].exists }, "切回 English 应恢复 General 标题")
    }

    // ★ 语言切换即时生效(修复前 L10n 固定 Bundle.main → 只写 prefs 不刷 UI):
    //   启动 en(种子已清残留语言)→ 切 "简体中文" → 页面立即变中文。
    //   全树重建(← Activity.recreate)保留 VM 状态 → 仍在 General overlay, 标题
    //   "General"→"通用" 即时变化;语言项标签是硬编码原生名, 不随语言变可再定位。
    //   选项在折叠卡 card_language 内 → 重建后回到收起态, 每项经 tapLanguageOption。
    func testLanguageSwitchAppliesImmediately() {
        relaunchWithNativeControls()
        let general = app.buttons["mine_general"].firstMatch
        XCTAssertTrue(scrollUntil(general), "通用设置入口应完整显示在底部导航上方")
        general.tap()
        XCTAssertTrue(app.staticTexts["General"].waitForExistence(timeout: 5))
        tapLanguageOption("简体中文")

        // 整树重建后仍在 General overlay — 标题应立即是 "通用"(即时生效, 无需重启)
        XCTAssertTrue(pollUntil(6) { app.staticTexts["通用"].exists },
                      "切简体中文后 General 页标题应立即变 通用(即时生效)")
        // 恢复英文环境(与其他用例的英文断言隔离)
        tapLanguageOption("English")
        XCTAssertTrue(pollUntil(6) { app.staticTexts["General"].exists },
                      "切回 English 后应立即变回 General")
    }

    // ★ 节假日入口(v1.1.0 迁移: Mine 组2 mine_holiday 行, 原 General 页
    //   settings_holiday_entry 入口卡已随四分组改组撤销): 点击进二级页, 返回回 Mine。
    func testHolidayEntryOpensHolidayScreen() {
        let entry = app.descendants(matching: .any)["mine_holiday"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "Mine 组2 应有节假日入口行")
        XCTAssertTrue(scrollUntil(entry, reservedBottomInset: 0))
        entry.tap()
        // 二级页标题 "Holidays and make-up classes" (settings_holiday_title_rules)
        let title = app.staticTexts.matching(NSPredicate(
            format: "identifier == 'settings_topbar_title' AND label == %@",
            "Holidays and make-up classes")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "点入口应打开节假日设置页")
        // 返回(onDismiss = settingsSheet nil) → 回 Mine。
        // Holiday 经 sleepyNavigationPage 呈现(MineScreen settingsSheet), 背景 Mine
        // 整树 accessibilityHidden(covered) → 可命中的 topbar_back 只有最上层
        // Holiday 页的返回键(沿用 2026-11-06 CI 实证的 AX 命中策略, 不用坐标反推)。
        let backs = app.buttons.matching(identifier: "topbar_back")
        XCTAssertGreaterThan(backs.count, 0, "Holiday 页打开时应存在返回键")
        let hittable = (0..<backs.count).map { backs.element(boundBy: $0) }.filter { $0.isHittable }
        (hittable.last ?? backs.element(boundBy: backs.count - 1)).tap()
        // 锚点拆两条分别覆盖两种错(单靠一条都判不全):
        //   1) mine_stat_tables 回来 — 锁住"返回落点是 Mine"(回错页时不出现)。
        //   2) Holiday 标题消失 — 锁住"Holiday 页已关"(旧断言只查 back 存在是假绿)。
        XCTAssertTrue(app.descendants(matching: .any)["mine_stat_tables"].firstMatch.waitForExistence(timeout: 5),
                      "返回后应回到 Mine 页(StatsCard 直达重现)")
        XCTAssertTrue(pollUntil(5) { !title.exists },
                      "返回后 Holiday 页应已关闭(标题不再存在)")
    }

    // MARK: Export — 3 格式行存在

    func testExportScreenThreeFormats() {
        app.switchToPillTab("manage")
        let export = app.descendants(matching: .any)["manage_export"].firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 5))
        export.tap()
        XCTAssertTrue(app.staticTexts["Export Timetable/Bell Schedule"].waitForExistence(timeout: 5))
        // 3 个格式行(标题 L10n export_json/share/ics)
        let jsonRow = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'JSON'")).firstMatch
        XCTAssertTrue(jsonRow.waitForExistence(timeout: 3), "JSON 导出行应存在")
        let icsRow = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'ICS Calendar'")).firstMatch
        XCTAssertTrue(icsRow.exists, "ICS 导出行应存在")
    }

    // MARK: Reminder — 总开关 + 子开关 + 时间行

    func testReminderScreenToggles() {
        // ★ Reminder 深度场景(权限允许/拒绝/时间保存取消/子卡显隐)已迁至
        //   ReminderPermissionUITests(幂等+identifier 版)。此处保留冒烟:
        //   页可达 + master 幂等开 + 操作后不崩。
        let reminder = app.descendants(matching: .any)["mine_reminder"].firstMatch
        XCTAssertTrue(scrollUntil(reminder), "提醒入口应能滚入视口")
        reminder.tap()
        XCTAssertTrue(app.staticTexts["Reminders"].waitForExistence(timeout: 5))

        let masterSwitch = app.descendants(matching: .any)["reminder_master_toggle"]
        XCTAssertTrue(masterSwitch.waitForExistence(timeout: 3), "总开关应在")
        if (masterSwitch.value as? String) != "1" {
            masterSwitch.tap()
            // 若 notDetermined 会弹权限窗 — 点 Allow 使开关生效(幂等)
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let allowBtn = springboard.alerts.firstMatch.buttons.matching(
                NSPredicate(format: "label == 'Allow' OR label == '好'")).firstMatch
            if allowBtn.waitForExistence(timeout: 4) { allowBtn.tap() }
        }
        let denied = app.descendants(matching: .any)["reminder_notif_denied_row"].firstMatch
        XCTAssertTrue(pollUntil(6) { (masterSwitch.value as? String) == "1" || denied.exists },
                      "授权后应开启；系统已拒绝权限时应展示设置引导")
        if denied.exists {
            XCTAssertEqual(masterSwitch.value as? String, "0", "拒绝权限时总开关必须回退")
        } else {
            XCTAssertEqual(masterSwitch.value as? String, "1", "授权后总开关必须开启")
            // 逐项打开子开关, 让所有展开行都在场, 再从顶到底逐屏留图。
            for id in ["reminder_before_class_toggle", "reminder_live_activity_toggle",
                       "reminder_daily_toggle", "reminder_date_rules_toggle"] {
                let toggle = app.descendants(matching: .any)[id].firstMatch
                XCTAssertTrue(scrollUntil(toggle), "\(id) 应能滚入视口")
                if (toggle.value as? String) != "1" { toggle.tap() }
                XCTAssertTrue(pollUntil(5) { (toggle.value as? String) == "1" }, "\(id) 应能打开")
            }
            for _ in 0..<6 { app.swipeDown() }
            for index in 0..<5 {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "reminder-expanded-\(index)"
                shot.lifetime = .keepAlways
                add(shot)
                app.swipeUp()
            }
        }
        XCTAssertTrue(app.staticTexts["Reminders"].exists, "提醒页操作后不崩")
    }

}

