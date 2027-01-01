// AlignmentV110DisplaySettingsTests.swift — ← ScheduleDisplayScreen.kt / ScheduleDisplayGroups.kt
// (v1.1.0 #519) 显示设置折叠分组契约: 四折叠卡默认收起 + 视图节五项顺序金标 +
// 29 项控件清点(不丢一项) + 滑杆 epsilon/连续回显契约 + 四键五语文案。
// 结构断言走源码扫描(沿用 SleepyShareLinkCodecTests 先例, iOS 无 Compose semantics 树)。
//
// 29 项口径(release notes): 非条件控件, 显示星期按 7 个独立开关计:
//   Common 12 = startView + showViewSwitcher + 7×visibleDay + showDate + displayMode + nearestBusyDay 主开关
//   Week 4    = weekScale + twoColumn + hideEmpty + alias
//   Grid 9    = gridScale + cornerRatio + subInfo + alias + adaptiveHeight + pinchZoom + autoHideEvening + separators + longBreakSpacing
//   Conflict 1 = conflictStyle 三档分段
//   Holiday 3  = holiday + weekend + style 分段
// 条件控件(trigger 分段+6 范围开关/twoColumnMode/eveningStart/conflict inset 滑杆/workday)
// 另册保留, 不入 29 计数。

import XCTest
@testable import Sleepy

final class AlignmentV110DisplaySettingsTests: XCTestCase {

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SleepyTests/
            .deletingLastPathComponent()   // 工程根
    }

    private func source(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 结构契约需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    /// 去掉 // 行注释与 /* */ 块注释后的代码文本(deferred minor 收口)。
    /// 折叠态断言原先扫含注释全文: 表达式被注释掉后注释里的同字符串仍能喂饱
    /// contains 断言, 「无论生产怎么写都过」。剥注释后只剩真实代码可满足。
    /// 已知边界(终审裁定 deferred): 逐行 // 剥离不识别字符串字面量, 若被扫源码
    /// 的字符串里含 //(如 URL), 该行字符串后半会被误截。当前锚点行均无此形态,
    /// 现实风险低, 故不做词法级剥离; 新增锚点若落在含 // 的字符串行需先核对该盲区。
    private func codeOnly(_ source: String) -> String {
        var text = source.replacingOccurrences(
            of: "/\\*[\\s\\S]*?\\*/", with: "", options: .regularExpression)
        text = text.components(separatedBy: "\n").map { line -> String in
            if let r = line.range(of: "//") { return String(line[..<r.lowerBound]) }
            return line
        }.joined(separator: "\n")
        return text
    }

    // MARK: - 折叠态: 默认全收起 + 独立键空间

    func testFoldStateStoreDefaultCollapsedAndIndependentKey() throws {
        let text = codeOnly(try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift"))
        // 独立键, 不与其他页 settings_expanded_sections 混用
        XCTAssertTrue(text.contains("static let KEY = \"settings_display_expanded_sections\""))
        XCTAssertFalse(text.contains("\"settings_expanded_sections\""),
                       "显示页折叠键混入了其他页键空间")
        // load 缺省 = 空集(全收起), 无默认展开注入 — 只认代码里的真实表达式, 注释不算
        XCTAssertTrue(text.contains("Set(AppPrefs.shared.sharedBackedStore.stringArray(forKey: KEY) ?? [])"))
        // 守卫式断言(修恒真断言): insert 全文件只允许一处, 且该处必须落在
        // toggleSection 函数体内(用户点按通路)。任何默认展开注入(@State 初值/
        // onAppear 预展开)都会使计数 > 1 或位置越界 → 红。剥注释后注释掉的旧
        // insert 也不再虚增计数。
        XCTAssertEqual(text.components(separatedBy: "expandedSections.insert(").count - 1, 1,
                       "expandedSections.insert 应只出现一次(默认展开注入即红)")
        guard let toggleStart = text.range(of: "private func toggleSection") else {
            return XCTFail("toggleSection 通路缺失")
        }
        // 用花括号配平取函数体全文, 不再用 300 字符窗 — 窗口是格式脆断源(注释/
        // 换行微调即误红), 函数体边界才是「insert 在点按通路内」的语义本体。
        guard let bodyStart = text.range(of: "{", range: toggleStart.upperBound..<text.endIndex) else {
            return XCTFail("toggleSection 声明后找不到函数体左花括号 — 生产源码形态异常(声明被截断或函数体缺失)")
        }
        var depth = 1
        var cursor = bodyStart.upperBound
        while depth > 0, cursor < text.endIndex {
            let ch = text[cursor]
            if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1 }
            cursor = text.index(after: cursor)
        }
        XCTAssertEqual(depth, 0, "toggleSection 函数体花括号不配平")
        let toggleBody = text[bodyStart.upperBound..<text.index(before: cursor)]
        XCTAssertTrue(toggleBody.contains("expandedSections.insert("),
                      "唯一 insert 必须位于 toggleSection 函数体内")
        XCTAssertTrue(text.contains("@State private var expandedSections: Set<String> = DisplayExpandedSectionsStore.load()"),
                      "折叠态初值必须来自 load()(默认空集)")
        // 变更即落库(rememberSaveable 等价)
        XCTAssertTrue(text.contains(".onChange(of: expandedSections) { DisplayExpandedSectionsStore.save($0) }"))
    }

    /// 折叠键存储行为级对账(deferred minor 收口): 真跑 DisplayExpandedSectionsStore,
    /// 默认空集(全收起)、save→load 往返、独立键空间 — 源码锚点之外的第二道真产物防线。
    /// 生产逻辑变异(默认展开注入/键混用/往返破坏)时本测试直接红。
    func testFoldStateStoreBehaviorDefaultCollapsedRoundTripAndKeyIsolation() throws {
        let store = AppPrefs.shared.sharedBackedStore
        let key = DisplayExpandedSectionsStore.KEY
        XCTAssertEqual(key, "settings_display_expanded_sections", "折叠键必须独立于其他页键空间")
        let previous = store.stringArray(forKey: key)
        let previousOther = store.array(forKey: "settings_expanded_sections")
        defer {
            if let previous { store.set(previous, forKey: key) } else { store.removeObject(forKey: key) }
            if let previousOther { store.set(previousOther, forKey: "settings_expanded_sections") }
            else { store.removeObject(forKey: "settings_expanded_sections") }
        }
        store.removeObject(forKey: key)
        XCTAssertTrue(DisplayExpandedSectionsStore.load().isEmpty, "无存储值时默认全收起")
        store.set(["week"], forKey: "settings_expanded_sections")
        XCTAssertTrue(DisplayExpandedSectionsStore.load().isEmpty, "其他页键空间的值不得渗入显示页")
        DisplayExpandedSectionsStore.save(["grid", "holiday"])
        XCTAssertEqual(DisplayExpandedSectionsStore.load(), ["grid", "holiday"], "save→load 必须往返保真")
        XCTAssertEqual(store.stringArray(forKey: key), ["grid", "holiday"], "save 必须落在独立键上")
        DisplayExpandedSectionsStore.save([])
        XCTAssertTrue(DisplayExpandedSectionsStore.load().isEmpty, "清空后回到全收起")
    }

    // MARK: - 页面结构: 共同节 + 视图节五项顺序金标

    func testDisplayPageSectionOrderGolden() throws {
        let text = try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift")
        let golden = ["settings_appearance_common",       // 共同设置节(first: true)
                      "settings_display_shared_footer",   // 公共页脚
                      "settings_display_views_section",   // 视图专属设置节
                      "settings_start_view_full",         // 折叠卡① 周视图
                      "settings_start_view_cards",        // 折叠卡② 网格
                      "appearance_period_header",         // 导航行(不折叠)
                      "settings_conflict_style",          // 折叠卡③ 冲突
                      "settings_appearance_holidays"]     // 折叠卡④ 节假日
        var cursor = text.startIndex
        for key in golden {
            // 页本体从 struct ScheduleDisplayScreen 起算, 排除内容体里的同名键
            if key == "settings_appearance_common" {
                guard let pageRange = text.range(of: "struct ScheduleDisplayScreen: View") else {
                    return XCTFail("ScheduleDisplayScreen 本体缺失")
                }
                cursor = pageRange.upperBound
            }
            let needle = "L10n.format(\"\(key)\")"
            guard let range = text.range(of: needle, range: cursor..<text.endIndex) else {
                return XCTFail("视图节顺序金标破坏: \(key) 缺失或错位")
            }
            cursor = range.upperBound
        }
        // 页锚点保留(XCUITest 依赖)
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"schedule_display_settings\")"))
        XCTAssertTrue(text.contains("accessibilityIdentifier(\"settings_period_header\")"))
        // 四折叠卡 expanded 全部走 expandedSections.contains, 无硬编码 true
        for section in ["week", "grid", "conflict", "holiday"] {
            XCTAssertTrue(text.contains("expanded: expandedSections.contains(\"\(section)\")"),
                          "折叠卡 \(section) 未接折叠态")
        }
    }

    func testDisplayPageEscapedGeneralSettingsForwarding() throws {
        let display = try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift")
        XCTAssertFalse(display.contains("GeneralSettingsScreen(onDismiss: onBack"),
                       "显示页仍在转发 GeneralSettingsScreen(.display)")
        let general = try source("Sleepy/ui/screen/mine/GeneralSettingsScreen.swift")
        XCTAssertFalse(general.contains("case display"), "通用页仍残留 .display 分支")
        XCTAssertFalse(general.contains("displaySettings"), "通用页仍残留 displaySettings 内容体")
        // 双 init 签名保留(SleepyApp onBack / WidgetSettingsScreen onDismiss)
        XCTAssertTrue(display.contains("init(onDismiss: @escaping () -> Void"))
        XCTAssertTrue(display.contains("init(onBack: @escaping () -> Void"))
    }

    // MARK: - 29 项控件清点(一项不丢)

    func testControlInventory29ItemsAllPresent() throws {
        let display = try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift")
        let holiday = try source("Sleepy/ui/screen/mine/HolidayDisplaySettings.swift")

        // Common 12(显示星期 7 开关 = ForEach 1...7 + SettingToggleRow)
        let commonKeys = ["settings_appearance_default_view", "settings_show_view_switcher",
                          "settings_appearance_header_date", "settings_display_mode",
                          "settings_nearest_busy_day"]
        for key in commonKeys {
            XCTAssertTrue(display.contains("L10n.format(\"\(key)\")"), "Common 控件缺失: \(key)")
        }
        XCTAssertTrue(display.contains("ForEach(1...7, id: \\.self)"), "显示星期 7 开关缺失")
        XCTAssertTrue(display.contains("SettingToggleRow(label: DateUtils.localizedDay(day)"),
                      "显示星期行未用 SettingToggleRow")
        XCTAssertTrue(display.contains("guard !next.isEmpty else { return }"), "至少留 1 天守卫丢失")

        // Week 4
        for key in ["settings_pill_week_scale", "settings_week_two_column",
                    "settings_week_hide_empty", "settings_week_alias"] {
            XCTAssertTrue(display.contains("L10n.format(\"\(key)\")") || display.contains("L10n.t(\"\(key)\")"),
                          "Week 控件缺失: \(key)")
        }
        // Grid 9
        for key in ["settings_pill_scale", "settings_pill_corner", "settings_grid_sub_info",
                    "settings_grid_alias", "settings_grid_adaptive_height", "settings_grid_pinch_zoom",
                    "settings_grid_auto_hide_evening", "settings_grid_show_separators",
                    "settings_grid_long_break_spacing"] {
            XCTAssertTrue(display.contains("L10n.format(\"\(key)\")") || display.contains("L10n.t(\"\(key)\")"),
                          "Grid 控件缺失: \(key)")
        }
        // Conflict 1(三档分段)
        for key in ["settings_conflict_stack", "settings_conflict_fold", "settings_conflict_rail"] {
            XCTAssertTrue(display.contains("L10n.t(\"\(key)\")"), "冲突分段缺档: \(key)")
        }
        // Holiday 3
        for key in ["settings_holiday_holiday", "settings_holiday_weekend", "settings_holiday_style"] {
            XCTAssertTrue(holiday.contains("L10n.format(\"\(key)\")"), "Holiday 控件缺失: \(key)")
        }

        // 条件控件另册(不入 29 计数, 同样一项不丢)
        for key in ["settings_nearest_busy_day_trigger", "settings_nearest_busy_day_scope_schedule",
                    "settings_nearest_busy_day_scope_today", "settings_nearest_busy_day_scope_widget_today",
                    "settings_nearest_busy_day_scope_widget_twoday", "settings_nearest_busy_day_scope_widget_weekgrid",
                    "settings_nearest_busy_day_scope_widget_weeklist",
                    "settings_week_two_column_days", "settings_week_two_column_balance",
                    "settings_grid_evening_start",
                    "settings_conflict_stack_inset", "settings_conflict_rail_inset", "settings_conflict_fold_size"] {
            XCTAssertTrue(display.contains("L10n.format(\"\(key)\")") || display.contains("L10n.t(\"\(key)\")"),
                          "条件控件缺失: \(key)")
        }
        XCTAssertTrue(holiday.contains("settings_appearance_workday_visible"), "条件控件缺失: workday")
    }

    // MARK: - 滑杆契约: epsilon 显式传递 + 玻璃连续回显 + 生产顺序

    func testSliderEpsilonAndGlassEchoContract() throws {
        let text = try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift")
        // 百分比杆 0.025 ×3, dp 杆 0.5 ×3
        XCTAssertEqual(text.components(separatedBy: "epsilon: 0.025").count - 1, 3,
                       "百分比滑杆 epsilon 0.025 应为 3 处")
        XCTAssertEqual(text.components(separatedBy: "epsilon: 0.5").count - 1, 3,
                       "dp 滑杆 epsilon 0.5 应为 3 处")
        // DisplaySlider 显式把 epsilon 传给基线容差
        XCTAssertTrue(text.contains("baselineTolerance: epsilon"))
        // 玻璃拖动中连续回显, 松手量化; classic 拖动中即量化
        XCTAssertTrue(text.contains("private var continuousGlassInput: Bool { uiStyle == .liquidGlass }"))
        XCTAssertEqual(text.components(separatedBy: "continuousGlassInput ? $0 :").count - 1, 6,
                       "六滑杆的连续回显分支缺失")
        // 生产顺序: gridScale → weekScale → cornerRatio(安卓 ALL/GRID/WEEK 分支序)
        let order = ["settings_pill_scale", "settings_pill_week_scale", "settings_pill_corner"]
        var cursor = text.startIndex
        for key in order {
            guard let range = text.range(of: "L10n.t(\"\(key)\")", range: cursor..<text.endIndex) else {
                return XCTFail("滑杆顺序破坏: \(key)")
            }
            cursor = range.upperBound
        }
        // 标签行两元素: label 左 + valueText 右
        XCTAssertTrue(text.contains("Text(valueText)"))
        XCTAssertFalse(text.contains("Text(\"\\(label)  \\(valueText)\")"), "旧拼接标签行仍在")
    }

    // MARK: - #524 行模型: header-only 折叠 + 行内距委托 + 分隔线语义

    func testSettingsCardHeaderOnlyToggleContract() throws {
        let text = try source("Sleepy/ui/component/SettingsCards.swift")
        // header: 标题自带 v8 + 外层 Row 上下内距 2 + min 48 + chevron 24 + stateDescription
        // (对齐安卓 v1.1.3 AccordionHeader contentPadding: start16/top2/end4/bottom2 的改法)
        XCTAssertTrue(text.contains(".padding(.vertical, 8)"))
        XCTAssertTrue(text.contains(".padding(.vertical, 2)"))
        XCTAssertTrue(text.contains(".frame(minHeight: 48)"))
        XCTAssertTrue(text.contains("AndroidSettingsIcon(name: .expandMore, size: 24)"))
        XCTAssertTrue(text.contains("accessibilityValue(L10n.format(expanded ? \"accordion_expanded\" : \"accordion_collapsed\"))"))
        // 内容 padding: 对齐安卓 v1.1.3 AccordionContent — 折叠卡本身只再提供水平
        // cardInset, 不补上下; 上下留白改由每个内容块(DisplayBlock/标准行)自带。
        if let contentStart = text.range(of: "if expanded {"),
           let contentEnd = text.range(of: "settingsGroupedSeparators", range: contentStart.upperBound..<text.endIndex) {
            let contentBody = text[contentStart.lowerBound..<contentEnd.upperBound]
            XCTAssertTrue(contentBody.contains(".padding(.horizontal, SettingsLayout.cardInset)"),
                          "展开区应保留水平 cardInset 内距")
            XCTAssertFalse(contentBody.contains(".padding(.top, SettingsLayout.headerGap)"),
                           "展开区不应再补顶部内距(已改由内容块自带)")
            XCTAssertFalse(contentBody.contains(".padding(.bottom, SettingsLayout.cardInset)"),
                           "展开区不应再补底部内距(已改由内容块自带)")
        } else {
            XCTFail("SettingsCard 展开区结构缺失")
        }
        // 行内距委托: SettingsGroupedList 提供 cardInset, 展开区归零(内容块自己读取)
        XCTAssertTrue(text.contains(".environment(\\.settingsOptionRowInset, SettingsLayout.cardInset)"))
        XCTAssertTrue(text.contains(".environment(\\.settingsOptionRowInset, 0)"))
        // 分隔线只在玻璃 grouped-list 绘制
        XCTAssertTrue(text.contains("showTopSeparator && groupedSeparators && uiStyle == .liquidGlass"))
        // 行分隔线默认水平内距 dividerInset(SettingsListRow 自成一体的场景走这个默认值)
        XCTAssertTrue(text.contains("var inset: CGFloat = SettingsLayout.dividerInset"))
        // 三种行组件共用一个分隔线视图, 颜色不叠透明度; DisplayModeOption/
        // SettingToggleRow 对齐安卓 v1.1.3 MaterialRowSeparator, 改传 settingsOptionRowInset
        // 环境值, 只有 SettingsListRow(没有安卓对应组件, 自带固定 16 水平内距)
        // 仍用无参数的默认内距。
        XCTAssertEqual(text.components(separatedBy: "SettingsRowDivider(").count - 1, 3,
                       "三种行组件应共用同一个 SettingsRowDivider")
        XCTAssertEqual(text.components(separatedBy: "SettingsRowDivider(inset: rowInset)").count - 1, 2,
                       "DisplayModeOption/SettingToggleRow 的分隔线内距应跟随 settingsOptionRowInset")
        XCTAssertFalse(text.contains("colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline)"))
        // 展开动效走 SleepyMotionPolicy, 减少动态效果时不做位移
        XCTAssertTrue(text.contains(".transition(SleepyMotionPolicy(reduceMotion: reduceMotion).expand)"))
        XCTAssertFalse(text.contains(".move(edge: .top)"))
        XCTAssertFalse(text.contains("sleepySettingsExpand"))
        // ← 对齐安卓 v1.1.3: DisplaySettingsGroup 已简化成裸转发 SettingsGroupedList,
        // 不再有 richContent 分支、也不再有专门垫 20/16 内距的 SettingsGroupedContent。
        XCTAssertFalse(text.contains("richContent"), "DisplaySettingsGroup 不应再有 richContent 参数")
        XCTAssertFalse(text.contains("SettingsGroupedContent"), "SettingsGroupedContent 应随 richContent 分支一并删除")
        XCTAssertTrue(text.contains("SettingsGroupedList(content: content)"),
                      "DisplaySettingsGroup 应直接转发 SettingsGroupedList")
    }

    // MARK: - 整行点击契约(glasmio SettingsPreferenceEntry onClick + visibleDays 旧通路)

    func testToggleRowWholeRowTapContract() throws {
        let cards = try source("Sleepy/ui/component/SettingsCards.swift")
        // 玻璃整行点击 = onCheckedChange(!checked)(安卓 onClickRole = Role.Switch);
        // classic 默认只有 Switch 可点(安卓 classic Row 无整行 onClick)。
        XCTAssertTrue(cards.contains("var classicRowTap: Bool = false"),
                      "classicRowTap 契约参数缺失")
        XCTAssertTrue(cards.contains(".contentShape(Rectangle())\n            .onTapGesture {\n                guard uiStyle == .liquidGlass || classicRowTap else { return }\n                onCheckedChange(!checked)\n            }"),
                      "SettingToggleRow 整行点击通路缺失或语义漂移")
        // visibleDays 行恢复旧 VisibleDayRow 两态整行通路(2026-10 XCUITest 修复不丢)
        let display = try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift")
        XCTAssertTrue(display.contains("classicRowTap: true"),
                      "visibleDays 行未接 classicRowTap(旧整行通路回归)")
        // 不做 a11y 合并(合并吞 switch 命中): SettingToggleRow 内不得出现 children: .combine
        if let rowStart = cards.range(of: "struct SettingToggleRow: View"),
           let rowEnd = cards.range(of: "// InfoCard", range: rowStart.upperBound..<cards.endIndex) {
            let rowBody = cards[rowStart.lowerBound..<rowEnd.lowerBound]
            XCTAssertFalse(rowBody.contains("children: .combine"),
                           "SettingToggleRow 引入 a11y 合并会吞 switch 命中(2026-10 实证)")
        } else {
            XCTFail("SettingToggleRow 结构缺失")
        }
    }

    // MARK: - 折叠卡内容 grouped 环境(visibleDays 玻璃顶分隔线可达)

    func testSettingsCardProvidesGroupedEnvironment() throws {
        let cards = try source("Sleepy/ui/component/SettingsCards.swift")
        // SettingsCard 内容区提供 grouped 分隔线语义(玻璃 true/classic false)+ 零行内距,
        // 否则卡内 SettingToggleRow(showTopSeparator: day > 1) 的顶线永不绘制。
        XCTAssertTrue(cards.contains(".environment(\\.settingsGroupedSeparators, uiStyle == .liquidGlass)"),
                      "SettingsCard 内容未提供 groupedSeparators 环境(玻璃 visibleDays 顶线丢失)")
        // Holiday 样式切换: 独占一行, 套 DisplayBlock+DisplayChoiceBlock(对齐安卓
        // v1.1.3 DisplayBlock{ DisplayChoiceBlock(title=holiday_style){control} }),
        // 标题到控件间距、整块垂直内距都由这两个共用块自带, 不在 Holiday 自己的
        // 文件里重复写字面值。
        let holiday = try source("Sleepy/ui/screen/mine/HolidayDisplaySettings.swift")
        XCTAssertTrue(holiday.contains("DisplayBlock {"), "Holiday 样式切换未套 DisplayBlock")
        XCTAssertTrue(holiday.contains("DisplayChoiceBlock(title: L10n.format(\"settings_holiday_style\"))"),
                      "Holiday 样式切换未用 DisplayChoiceBlock")
        XCTAssertTrue(holiday.contains("SettingsChoiceControl("), "Holiday 样式切换未用公共多选组件")
        // DisplayBlock/DisplayChoiceBlock 自身的内距在 ScheduleDisplayScreen.swift 里定义
        let groups = try source("Sleepy/ui/screen/mine/ScheduleDisplayScreen.swift")
        XCTAssertTrue(groups.contains("struct DisplayBlock<Content: View>: View"),
                      "DisplayBlock 共用块缺失")
        XCTAssertTrue(groups.contains("struct DisplayChoiceBlock<Control: View>: View"),
                      "DisplayChoiceBlock 共用块缺失")
        XCTAssertTrue(groups.contains(".padding(.vertical, SettingsLayout.rowInset)"),
                      "DisplayBlock 垂直内距缺失(对齐安卓 rowInset=12)")
    }

    // MARK: - UI 测试隔离: 折叠键复位(新旧两键都清)

    func testSeederResetsBothFoldKeys() throws {
        let seeder = try source("Sleepy/util/SleepyUITestSeeder.swift")
        XCTAssertTrue(seeder.contains("d.removeObject(forKey: \"settings_expanded_sections\")"),
                      "旧折叠键复位丢失")
        XCTAssertTrue(seeder.contains("d.removeObject(forKey: \"settings_display_expanded_sections\")"),
                      "新折叠键未复位(用例间折叠态渗漏)")
    }

    func testSectionTitleHorizontalInset() throws {
        let text = try source("Sleepy/ui/component/SettingsCards.swift")
        // #524 SettingsSection 标题 16pt 水平内距
        XCTAssertTrue(text.contains("SectionHeader(title: title)\n                .padding(.horizontal, SettingsLayout.cardInset)"))
    }

    // MARK: - 四键五语文案(settings_core.xml 原值逐字)

    func testDisplaySectionKeysInAllLocales() throws {
        let expected: [String: [String: String]] = [
            "en": ["settings_display_views_section": "View settings",
                   "settings_display_shared_footer": "Some basic display options also apply to Home Screen widgets.",
                   "accordion_expanded": "Expanded", "accordion_collapsed": "Collapsed"],
            "zh-Hans": ["settings_display_views_section": "视图专属设置",
                        "settings_display_shared_footer": "部分基础显示选项会同步应用到桌面小组件。",
                        "accordion_expanded": "已展开", "accordion_collapsed": "已收起"],
            "zh-Hant": ["settings_display_views_section": "檢視專屬設定",
                        "settings_display_shared_footer": "部分基礎顯示選項會同步套用到桌面小工具。",
                        "accordion_expanded": "已展開", "accordion_collapsed": "已收起"],
            "ja": ["settings_display_views_section": "ビュー別設定",
                   "settings_display_shared_footer": "一部の基本表示設定はホーム画面ウィジェットにも反映されます。",
                   "accordion_expanded": "展開済み", "accordion_collapsed": "折りたたみ済み"],
            "es": ["settings_display_views_section": "Ajustes por vista",
                   "settings_display_shared_footer": "Algunas opciones básicas de visualización también se aplican a los widgets.",
                   "accordion_expanded": "Expandido", "accordion_collapsed": "Contraído"],
        ]
        for (locale, keys) in expected {
            let text = try source("Sleepy/resources/\(locale).lproj/Localizable.strings")
            for (key, value) in keys {
                XCTAssertTrue(text.contains("\"\(key)\" = \"\(value)\";"),
                              "\(locale) 缺失或值不符: \(key) = \(value)")
            }
        }
    }

    // MARK: - 卡片文字页滑杆组内距

    func testGridTextSliderGroupKeepsCardInset() throws {
        let text = codeOnly(try source("Sleepy/ui/screen/mine/GridTextSettingsScreen.swift"))
        XCTAssertTrue(text.contains(".padding(SettingsLayout.cardInset)"),
                      "DisplaySettingsGroup 不带内距, 滑杆组必须自带 cardInset, 否则贴卡片边")
    }
}
