// SchoolSelectScreen.swift — ← ui/screen/imports/SchoolSelectScreen.kt (824 行)
// 学校选择页 — 教务直连第一步。
// schools.json 145 所 + 拼音搜索(PinyinMatcher) + URL 直连识别(detectProtocolFromUrl)
// + issue #25 注册域映射目录条目(SchoolDomainMatch.matchSchool)
// + 「自定义教务链接」引导入口(CustomUrlEntryRow)
// + 首字母分组(sortKeyFull 拼音排序) + 右侧字母索引栏(点击/滑动跳转, 高亮随滚动派生)
// + 跨 stage 往返状态保持(SchoolSelectStateStore ← rememberSaveable/viewModel)。

import SwiftUI
import Combine
import CoreLocation
import UIKit

// ← looksLikeUrl
func looksLikeUrl(_ s: String) -> Bool {
    let t = s.trimmingCharacters(in: .whitespaces)
    if t.hasPrefix("http://") || t.hasPrefix("https://") { return true }
    // 域名形态
    if t.range(of: #"^[a-zA-Z0-9][-a-zA-Z0-9]{0,62}(\.[a-zA-Z0-9][-a-zA-Z0-9]{0,62})*\.[a-zA-Z]{2,}(:[0-9]+)?([/?#].*)?$"#,
               options: .regularExpression) != nil { return true }
    // IP 形态
    if t.range(of: #"^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}(:\d+)?(/.*)?$"#,
               options: .regularExpression) != nil { return true }
    return false
}

// ← normalizeUrl
func normalizeUrl(_ s: String) -> String {
    let t = s.trimmingCharacters(in: .whitespaces)
    return t.hasPrefix("http://") || t.hasPrefix("https://") ? t : "https://\(t)"
}

/// 学校首字母分组 ← SchoolSection
struct SchoolSection {
    let letter: String
    let schools: [JwSchoolInfo]
}

/// 跨 stage 往返状态仓 ← 原版本 rememberSaveable(query / resumeLocationAfterSettings /
/// rememberSaveable(city) expanded) + JwImportActivity stage 分支的 SaveableStateProvider
/// (列表滚动位置) + viewModel() 作用域(学校列表/定位状态随同一 VM 实例跨 stage 存活)。
///
/// JwImportFlow 在 selectSchool→webViewLogin→selectSchool 的 stage 切换里会整树销毁
/// SchoolSelectScreen 连同其 @State/@StateObject;「选校进 WebView 再返回, 搜索词也要
/// 跟着回来」要求这些状态存活于比 View 更久的载体。JwImportFlow.swift 不在本 agent
/// 可改文件集内, 故用文件级单例仓承载 — 语义对齐 Activity 存活期:
/// 同一次导入流程内往返完整保留, 返回键退出流程(onDismiss)清零。
/// (流程「新进入」也需要调 resetForNewEntry 对齐 Activity 重建 — 见交付报告的
///  needs_shared_wiring: JwImportFlow.onAppear 一行。)
final class SchoolSelectStateStore: ObservableObject {
    static let shared = SchoolSelectStateStore()

    /// ← var query by rememberSaveable { mutableStateOf("") }
    @Published var query = ""
    /// ← var resumeLocationAfterSettings by rememberSaveable { mutableStateOf(false) }
    @Published var resumeLocationAfterSettings = false
    /// ← rememberSaveable(city) { expanded } 键控 — 推荐卡展开态跨 stage 保留
    @Published var expandedCity = ""
    /// ← rememberLazyListState().firstVisibleItemIndex 的一维近似快照:
    ///   滚动派生的当前激活分组字母(返回时 scrollTo 对应组头; 组内偏移为近似)。
    ///   nil = 顶部区(推荐卡/入口行) → 返回时不滚动。
    var scrollLetter: String? = nil
    /// ← viewModel(): 同实例贯穿一次导入流程, WebView 返回不重载学校列表
    let viewModel = JwImportViewModel()

    private init() {}

    /// 新进入整个导入流程 → 等价 Activity 重建: saveable 状态清零
    func resetForNewEntry() {
        query = ""
        resumeLocationAfterSettings = false
        expandedCity = ""
        scrollLetter = nil
    }
}

/// 各分组 header 在滚动容器坐标系的 minY(LazyVStack 只测屏上 header;
/// 离屏回收的保留最后一次观测值 — header 越过顶边后该值恒 ≤0, 判定「已滚过」仍正确)
private struct SectionHeaderMinYKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// 滚动派生量宿主 ← rememberLazyListState + derivedStateOf。
/// @StateObject 承载: preference 回调只写这里, 不直接 @State — 每帧滚动的更新
/// 只重建依赖它的子树(与 原 derivedStateOf 只触发订阅者一致)。
final class SchoolSelectScrollModel: ObservableObject {
    @Published var headerYs: [String: CGFloat] = [:]

    func merge(_ patch: [String: CGFloat]) {
        guard !patch.isEmpty else { return }
        var merged = headerYs
        merged.merge(patch, uniquingKeysWith: { $1 })
        headerYs = merged
    }

    /// 跳转前清理陈旧观测: 滚动跳位后目标 header 锚定顶边、其后各组必然位于视口下方,
    /// 它们上一次深滚留下的 ≤1 值必为陈旧 → 删除, 防止派生高亮粘在旧底部字母
    /// (原 firstVisibleItemIndex 无陈旧态, 此为 preference 方案的对应补正;
    /// 被删条目重新进入视口时会重新上报, 删除本身不会漏判)。
    func dropHeaders(after letter: String, in order: [String]) {
        guard let idx = order.firstIndex(of: letter), idx + 1 < order.count else { return }
        let stale = Set(order[(idx + 1)...])
        headerYs = headerYs.filter { !stale.contains($0.key) }
    }
}

/// 完整拼音排序键(sortKeyFull 预生成; 缺失 fallback name) ← schoolSortKey
func schoolSortKey(_ s: JwSchoolInfo) -> String {
    let firstLetter = !s.sortKey.isEmpty && s.sortKey.first!.isLetter
        ? String(s.sortKey.first!).uppercased()
        : "★"
    return "\(firstLetter)|\(s.sortKeyFull.isEmpty ? s.name : s.sortKeyFull)"
}

/// 扁平列表 → 拼音排序 → 首字母分组 ← groupByLetter
func groupByLetter(_ schools: [JwSchoolInfo]) -> [SchoolSection] {
    if schools.isEmpty { return [] }
    // Kotlin compareBy 稳定排序(同键保原序); Swift sorted 不保证稳定 → 下标 tie-break 复刻
    let sorted = schools.enumerated().sorted { a, b in
        let ka = schoolSortKey(a.element), kb = schoolSortKey(b.element)
        if ka != kb { return ka < kb }
        return a.offset < b.offset
    }.map { $0.element }
    var groups: [String: [JwSchoolInfo]] = [:]
    var order: [String] = []
    for s in sorted {
        let letter = !s.sortKey.isEmpty && s.sortKey.first!.isLetter
            ? String(s.sortKey.first!).uppercased()
            : "★"
        if groups[letter] == nil { order.append(letter) }
        groups[letter, default: []].append(s)
    }
    return order.map { SchoolSection(letter: $0, schools: groups[$0]!) }
}

struct SchoolSelectScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.localWakeUpColors) private var colors
    @Environment(\.scenePhase) private var scenePhase
    let onSchoolSelected: (JwSchoolInfo) -> Void
    let onDismiss: () -> Void
    // ← 原版本 SchoolSelectScreen onDiagnoseSchool: 排错测试入口(列表行尾排错图标点击),
    // 不导入, 只做一次抓取+解析展示结果(JwImportFlow.openDiagnosticSchool)。
    var onDiagnoseSchool: (JwSchoolInfo) -> Void = { _ in }

    /// ← rememberSaveable(query / resumeLocationAfterSettings / expanded) + JwImportActivity
    /// stage 分支 SaveableStateProvider(滚动位置) + viewModel() 作用域(学校列表跨 stage 存活):
    /// 全部状态存放于比 View 更久的单例仓, 选校进 WebView 再返回不再被整树销毁重置。
    @StateObject private var store = SchoolSelectStateStore.shared
    /// @ObservedObject 直订共享 VM — 其 @Published schools/schoolLocation 更新驱动本屏刷新
    @ObservedObject private var viewModel = SchoolSelectStateStore.shared.viewModel
    /// ← rememberLazyListState + derivedStateOf: 滚动位置派生高亮字母的宿主
    @StateObject private var scrollModel = SchoolSelectScrollModel()
    /// ← searchFocusRequester.requestFocus() + keyboard?.show(): 「自定义教务链接」入口
    /// 点击聚焦搜索框, iOS 上设置 focus 即自动弹键盘
    @FocusState private var searchFocused: Bool
    @State private var topScrolled = false

    /// ← resumeLocationAfterSettings: 仅当「设置」按钮打开过系统设置, 返回时才续定位
    ///   (存于跨 stage 仓, WebView 往返不清)
    private var resumeLocationAfterSettings: Bool {
        get { store.resumeLocationAfterSettings }
        set { store.resumeLocationAfterSettings = newValue }
    }
    /// query 同样读自跨 stage 仓(写入只在 TextField 绑定处)
    private var query: String { store.query }
    /// ← rememberSaveable(city) expanded 键控(跨 stage 保留)
    private var expandedCityBinding: Binding<String> {
        Binding(get: { store.expandedCity }, set: { store.expandedCity = $0 })
    }

    /// ← 原 `remember(schools) { SchoolSearchIndex(schools) }` +
    ///   `remember(searchIndex, query) { searchIndex.search(query) }`:
    ///   索引由 ViewModel 按 schools 变更时重建, 每次按键只做匹配。
    ///   (索引缓存放在 VM — schools 是 VM 的 @Published, 索引与它同生命周期)
    private var filtered: [JwSchoolInfo] {
        viewModel.searchSchools(query)
    }

    private var isUrl: Bool { looksLikeUrl(query) }
    private var urlProtocol: String? { isUrl ? JwImportViewModel.detectProtocolFromUrl(query) : nil }
    /// ← 原 `SchoolDomainMatch.selectionsForUrl(normalizeUrl(query.trim()), schools, urlProtocol, "自定义教务")`:
    ///   精确命中的目录条目原样返回(多条 → 让用户选), 未命中才回退到单条自定义条目。
    ///   目录身份必须保留 — 否则用户输 URL 会绕过未验证学校的准入提示。
    private var urlSelections: [JwSchoolInfo] {
        guard isUrl else { return [] }
        return SchoolDomainMatch.selectionsForUrl(
            normalizeUrl(query.trimmingCharacters(in: .whitespaces)),
            viewModel.schools,
            protocolType: urlProtocol,
            customName: L10n.t("jw_custom_school_name")
        )
    }

    private var sections: [SchoolSection] { groupByLetter(filtered) }
    private var showIndexBar: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty && sections.count > 1 }
    private var showRecommendations: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }
    /// ← derivedStateOf { firstVisibleItemIndex in headerIdx..lastSchoolIdx }:
    ///   高亮 = 已滚过滚动容器顶边的最后一个分组 header(其分组正占据视口顶边);
    ///   列表顶部区(推荐卡/入口行)无任何 header 越线 → nil, 与 原版本 顶部无高亮一致。
    ///   离屏回收的 header 保留最后一次观测值(越过顶边后恒 ≤0)。
    private var activeLetter: String? {
        var letter: String? = nil
        for section in sections {
            if let y = scrollModel.headerYs[section.letter], y <= 1 { letter = section.letter }
        }
        return letter
    }
    private var recentSchools: [JwSchoolInfo] {
        RecentJwSchools.resolve(AppPrefs.shared.recentJwSchoolKeys, schools: viewModel.schools)
    }
    private var recommendedSchools: [JwSchoolInfo] {
        guard case .ready(let city) = viewModel.schoolLocation else { return [] }
        return SchoolCityIndex.schoolsInCity(viewModel.schools, city: city)
    }
    private var hasLocationPermission: Bool {
        CLLocationManager.authorizationStatus() == .authorizedWhenInUse
            || CLLocationManager.authorizationStatus() == .authorizedAlways
    }
    private var openPermissionSettings: () -> Void {
        {
            // ← 原 openPermissionSettings 不碰 resume 标志(仅 locationDisabled 分支设)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
    private var retryLocation: () -> Void {
        {
            // ← 原版本 retryLocation: LocationDisabled → 开系统设置 + resume 标志;
            //   其余 → requestLocation(): 有权限直接定位, 无权限走授权结果回调定位。
            if CLLocationManager.locationServicesEnabled() {
                if hasLocationPermission {
                    viewModel.locateSchoolCity()
                } else {
                    // ← launcher.launch 等价: 授权回调(granted)里直接 locateSchoolCity,
                    //   不设 resume 标志 — 授权框不离开本 app, 无需「返回续定位」
                    viewModel.locator.requestPermission { granted in
                        if granted { viewModel.locateSchoolCity() }
                    }
                }
            } else {
                // 计算属性 setter 在 struct self 的逃逸闭包里不可变 — 直写 store(真相源)
                store.resumeLocationAfterSettings = true
                // iOS 无公开 API 打开「定位服务」总开关页; app 设置页是最近可达点
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsTopBar(title: L10n.format("select_school"), leadingStyle: .close, scrolled: topScrolled, onBack: onDismiss)

            // 搜索框 ← query 存于 SchoolSelectStateStore(rememberSaveable 语义),
            // 跨 WebView 往返不丢; focusRequester 等价 = @FocusState
            TextField(L10n.format("search_school_url"), text: Binding(
                get: { store.query },
                set: { store.query = $0 }
            ))
                .focused($searchFocused)
                .accessibilityIdentifier("school_search")
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(colors.surfaceContainerHighest)   // ← fieldColors 容器色 surfaceContainerHighest
                .cornerRadius(SleepyTheme.fieldShape)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

            Text(L10n.format("school_pinyin_hint"))
                .font(.system(size: 12))   // ← M3 supportingText bodySmall 12sp
                .foregroundColor(colors.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
                // ← M3 supporting 文案缩进 = 字段内 16 + 屏幕边 16 = 32
                .padding(.leading, 32)
                .padding(.trailing, 16)
                .padding(.bottom, 2)

            // 计数行 ← 原版本 jw_catalog_counts(总数 / 已支持且可导入 / 待验证)
            HStack {
                Text(L10n.format("jw_catalog_counts",
                                 viewModel.schools.count,
                                 viewModel.schools.filter { $0.isSupported && $0.canImport }.count,
                                 viewModel.schools.filter { $0.isUnverified }.count))
                    .font(.system(size: 12))
                    .foregroundColor(colors.onSurfaceVariant)
                Spacer()
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(L10n.format("jw_school_match_count", filtered.count))
                        .font(.system(size: 12))
                        .foregroundColor(colors.primary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 4)

            if isUrl {
                // ← 原版本: 单条 → UrlDirectRow; 多条 → 240dp 高的候选列表(让用户选)
                if urlSelections.count == 1 {
                    let school = urlSelections[0]
                    UrlDirectRow(url: query.trimmingCharacters(in: .whitespaces),
                                 protocolType: urlProtocol,
                                 matchedSchool: viewModel.schools.contains(school) ? school : nil,
                                 canDiagnose: school.canImport,
                                 onDiagnoseSchool: { onDiagnoseSchool(school) }) {
                        onSchoolSelected(school)
                    }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(urlSelections, id: \.stableKey) { school in
                                SchoolRow(school: school, onDiagnoseSchool: { onDiagnoseSchool(school) }) {
                                    onSchoolSelected(school)
                                }
                                DividerRow()
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .frame(maxHeight: 240)
                }
            }

            if filtered.isEmpty && !isUrl {
                Text(viewModel.schools.isEmpty ? L10n.format("loading") : L10n.format("no_school_found"))
                    .font(.system(size: 16))   // ← 原 无 style 参数 = bodyLarge 16
                    .foregroundColor(colors.onSurfaceVariant)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !(isUrl && filtered.isEmpty) {
                // 布局回归修复(本会话引入): ScrollViewReader 的内容闭包是普通 ViewBuilder,
                // 把 AlphabetIndexBar 与 ScrollView 并列为它的两个子节点 = 隐式 VStack 堆叠
                // → 索引栏整条沉到列表下方(iPhone 6 实测「跑到页面底部」)。
                // 原版本 真值 SchoolSelectScreen.kt: Row { LazyColumn(Modifier.weight(1f));
                // AlphabetIndexBar(Modifier.width(32.dp).fillMaxSize()) } — 索引栏是贴右缘的
                // 水平并列兄弟。此处把整个 HStack 包进 ScrollViewReader(proxy 对尾部索引栏
                // 仍可见), 恢复 HEAD 的兄弟结构。
                ScrollViewReader { proxy in
                    HStack(alignment: .top, spacing: 0) {
                        // 学校列表
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                if showRecommendations && !recentSchools.isEmpty {
                                    Text(L10n.t("jw_recent_schools"))
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(colors.onSurfaceVariant)
                                        .padding(.top, 12)
                                    ForEach(recentSchools, id: \.stableKey) { school in
                                        SchoolRow(school: school, onDiagnoseSchool: { onDiagnoseSchool(school) }) {
                                            onSchoolSelected(school)
                                        }
                                    }
                                    DividerRow()
                                }
                                if showRecommendations {
                                    PossibleSchoolsCard(
                                        state: viewModel.schoolLocation,
                                        schools: recommendedSchools,
                                        isLoadingSchools: viewModel.schools.isEmpty,
                                        onLocate: retryLocation,
                                        onPermissionSettings: openPermissionSettings,
                                        onSchoolSelected: onSchoolSelected,
                                        onDiagnoseSchool: onDiagnoseSchool,
                                        expanded: expandedCityBinding
                                    )
                                    .padding(.vertical, 8)
                                }
                                // 自定义教务链接入口 — 位于推荐卡后、A 分组前,
                                // 不随搜索过滤消失; 点击聚焦搜索框弹键盘输 URL
                                CustomUrlEntryRow(onClick: { searchFocused = true })
                                DividerRow()
                                ForEach(sections, id: \.letter) { section in
                                    SchoolSectionHeader(letter: section.letter)
                                        .id("header_\(section.letter)")
                                    ForEach(section.schools, id: \.stableKey) { school in
                                        SchoolRow(school: school, onDiagnoseSchool: { onDiagnoseSchool(school) }) {
                                            onSchoolSelected(school)
                                        }
                                        DividerRow()
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                            // ← SleepySubpageScaffold 滚动联动: 复用既有 schoolList 命名坐标系
                            .background(SettingsTopBarScrollProbe(scrolled: $topScrolled, space: "schoolList"))
                        }
                        .scrollDismissesKeyboardImmediatelyCompat()
                        .coordinateSpace(name: "schoolList")
                        .onPreferenceChange(SectionHeaderMinYKey.self) { scrollModel.merge($0) }
                        .onAppear {
                            // ← SaveableStateProvider 恢复 firstVisibleItemIndex 的一维近似:
                            //   返回本 stage 时跳回上次激活分组
                            if let letter = store.scrollLetter {
                                proxy.scrollTo("header_\(letter)", anchor: .top)
                            }
                        }
                        .onChange(of: activeLetter) { store.scrollLetter = $0 }

                        // 字母索引栏(点击+滑动) — 高亮随滚动派生; 点击直接滚动,
                        // 同字母重复点击也能重新跳转
                        if showIndexBar {
                            AlphabetIndexBar(
                                letters: sections.map { $0.letter },
                                activeLetter: activeLetter,
                                onLetterSelect: { letter, isContinuousDrag in
                                    if searchFocused { searchFocused = false }
                                    scrollModel.dropHeaders(after: letter,
                                                            in: sections.map { $0.letter })
                                    if isContinuousDrag {
                                        // Direct synchronous jump during continuous dragging: zero stutter
                                        proxy.scrollTo("header_\(letter)", anchor: .top)
                                    } else {
                                        // Smooth spring animation on discrete tap or gesture end
                                        withAnimation(reduceMotion ? nil : SleepyMotionPolicy(reduceMotion: reduceMotion).defaultEffects) {
                                            proxy.scrollTo("header_\(letter)", anchor: .top)
                                        }
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
        .background(colors.background)
        // ← 原版本 DisposableEffect: ON_STOP 取消; ON_RESUME 且来自设置页 → 续定位
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                viewModel.cancelSchoolLocation()
            } else if resumeLocationAfterSettings {
                store.resumeLocationAfterSettings = false
                viewModel.locateSchoolCity()
            }
        }
        .onDisappear {
            viewModel.cancelSchoolLocation()
            // 清掉未完成的授权回调(引用 viewModel, 滞留会挡 VM 释放)
            viewModel.locator.requestPermission(completion: nil)
        }
    }
}

// ← PossibleSchoolsCard(原版本 434-530): 同城推荐单卡 — 标题/8 态副标题/定位按钮/
// Ready 空表→loading|no_matches/有表→city_hint+行(expanded?全部:take 5)+分隔线/
// 底部 FlowRow: Ready&&>5 展开/收起 + 恒显权限设置。行走 SchoolRow 原点击路径。
private struct PossibleSchoolsCard: View {
    @Environment(\.localWakeUpColors) private var colors
    let state: SchoolLocationState
    let schools: [JwSchoolInfo]
    let isLoadingSchools: Bool
    let onLocate: () -> Void
    let onPermissionSettings: () -> Void
    let onSchoolSelected: (JwSchoolInfo) -> Void
    var onDiagnoseSchool: (JwSchoolInfo) -> Void = { _ in }
    @Binding var expanded: String

    // expanded 键控城市(rememberSaveable(city) 语义): 城市变了就回到收起态
    private var isExpanded: Bool { expanded == cityKey }
    private var cityKey: String {
        if case .ready(let city) = state { return city }
        return ""
    }

    private var subtitle: String {
        switch state {
        case .ready(let city):
            let count = schools.count
            return L10n.plural("school_location_city", count, city, count)
        case .locating: return L10n.t("school_location_loading")
        case .permissionDenied: return L10n.t("school_location_denied")
        case .accuracyInsufficient: return L10n.t("school_location_accuracy_insufficient")
        case .locationDisabled: return L10n.t("school_location_disabled")
        case .positionUnavailable: return L10n.t("school_location_no_fix")
        case .unavailable: return L10n.t("school_location_unavailable")
        case .idle: return L10n.t("school_location_hint")
        }
    }

    private var actionLabel: String {
        switch state {
        case .idle: return L10n.t("school_location_locate")
        case .permissionDenied: return L10n.t("school_location_enable")
        case .locationDisabled: return L10n.t("school_location_settings")
        default: return L10n.t("school_location_retry")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("possible_schools"))
                        .font(.system(size: 16, weight: .medium))   // ← titleMedium 16sp
                        .foregroundColor(colors.primary)
                    Text(subtitle)
                        .font(.system(size: 12))                    // ← bodySmall 12sp
                        .foregroundColor(colors.onSurfaceVariant)
                }
                Spacer()
                if state == .locating {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.7)                           // ← 20dp 圈
                        .padding(8)
                } else {
                    Button(action: onLocate) {
                        Text(actionLabel)
                    }
                    .sleepyPlatformButtonStyle(cornerRadius: 20)
                }
            }

            if case .ready = state {
                if schools.isEmpty {
                    Text(isLoadingSchools ? L10n.t("loading") : L10n.t("school_location_no_matches"))
                        .font(.system(size: 12))
                        .padding(.top, 8)
                } else {
                    Text(L10n.t("school_location_city_hint"))
                        .font(.system(size: 12))
                        .foregroundColor(colors.onSurfaceVariant)
                        .padding(.top, 8)
                    let visible = isExpanded ? schools : Array(schools.prefix(5))
                    ForEach(visible, id: \.stableKey) { school in
                        // ← 原版本 卡内行走共享 SchoolRow(含 badge/URL 行), 非独立 inline
                        SchoolRow(school: school, onDiagnoseSchool: { onDiagnoseSchool(school) }) {
                            onSchoolSelected(school)
                        }
                        DividerRow()
                    }
                }
            }

            let showFlowRow: Bool = {
                switch state {
                case .permissionDenied, .accuracyInsufficient: return true
                case .ready: return true
                default: return false
                }
            }()
            if showFlowRow {
                HStack(spacing: 8) {
                    if case .ready = state, schools.count > 5 {
                        Button(action: { expanded = isExpanded ? "" : cityKey }) {
                            Text(isExpanded ? L10n.t("school_location_collapse")
                                            : L10n.t("school_location_show_all"))
                        }
                        .sleepyPlatformButtonStyle(cornerRadius: 20)
                    }
                    Button(action: onPermissionSettings) {
                        Text(L10n.t("school_location_permission_settings"))
                    }
                    .sleepyPlatformButtonStyle(cornerRadius: 20)
                }
            }
        }
        .padding(12)
        .background(colors.surface)
        .overlay(
            // ← M3 OutlinedCard 默认边框 = outlineVariant 满 alpha 1dp(非 hairline 分隔线)
            RoundedRectangle(cornerRadius: SleepyShapes.medium)
                .stroke(colors.outlineVariant, lineWidth: 1)
        )
        .cornerRadius(SleepyShapes.medium)   // ← OutlinedCard
    }
}

// ← SectionHeader(首字母)
private struct SchoolSectionHeader: View {
    @Environment(\.localWakeUpColors) private var colors
    let letter: String

    var body: some View {
        Text(letter)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(colors.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(colors.primaryContainer.opacity(SleepyTheme.Alpha.hairline))
            .cornerRadius(SleepyShapes.extraSmall)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            // 滚动派生高亮的观测点: 上报 header 在列表坐标系的 minY(← firstVisibleItemIndex)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: SectionHeaderMinYKey.self,
                                           value: [letter: geo.frame(in: .named("schoolList")).minY])
                }
            )
    }
}

// ← AlphabetIndexBar (iOS native HIG aligned gesture isolation & throttle)
private struct AlphabetIndexBar: View {
    @Environment(\.localWakeUpColors) private var colors
    let letters: [String]
    let activeLetter: String?
    let onLetterSelect: (_ letter: String, _ isContinuousDrag: Bool) -> Void

    @State private var lastReportedLetter: String? = nil
    @State private var lastDragTimestamp: TimeInterval = 0

    private let itemHeight: CGFloat = 15
    private let barWidth: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let totalHeight = CGFloat(letters.count) * itemHeight
            let effectiveItemHeight = totalHeight > geo.size.height && !letters.isEmpty
                ? max(11, geo.size.height / CGFloat(letters.count))
                : itemHeight
            let containerHeight = effectiveItemHeight * CGFloat(letters.count)

            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    let isActive = letter == activeLetter
                    Text(letter)
                        .font(.system(size: 10, weight: isActive ? .bold : .medium))
                        .foregroundColor(isActive ? colors.primary : colors.onSurfaceVariant)
                        .frame(width: barWidth, height: effectiveItemHeight)
                        .background(isActive
                            ? colors.primaryContainer.opacity(SleepyTheme.Alpha.inactive)
                            : Color.clear)
                        .cornerRadius(SleepyShapes.extraSmall)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            lastReportedLetter = letter
                            onLetterSelect(letter, false)
                        }
                }
            }
            .frame(width: barWidth, height: containerHeight)
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .local)
                    .onChanged { g in
                        // Horizontal constraint: release touch if finger drifted into list area
                        guard g.location.x >= -12 && g.location.x <= barWidth + 12 else { return }
                        // Must start within the letter column container
                        guard g.startLocation.y >= 0 && g.startLocation.y <= containerHeight else { return }

                        let ratio = min(max(g.location.y / containerHeight, 0), 0.999)
                        let idx = Int(ratio * Double(letters.count))
                        guard letters.indices.contains(idx) else { return }

                        let letter = letters[idx]
                        guard letter != lastReportedLetter else { return }

                        // Throttle rapid drag updates to 40ms (~25fps)
                        let now = CACurrentMediaTime()
                        guard now - lastDragTimestamp >= 0.04 else { return }

                        lastDragTimestamp = now
                        lastReportedLetter = letter
                        onLetterSelect(letter, true)
                    }
                    .onEnded { g in
                        let ratio = min(max(g.location.y / containerHeight, 0), 0.999)
                        let idx = Int(ratio * Double(letters.count))
                        if letters.indices.contains(idx) {
                            let letter = letters[idx]
                            lastReportedLetter = letter
                            onLetterSelect(letter, false)
                        }
                    }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(width: 22)
        .padding(.trailing, 2)
    }
}

/// ← 原版本 DiagnoseSchoolButton(Icons.Outlined.BugReport, 44dp 圆形点击区)
private struct DiagnoseSchoolButton: View {
    @Environment(\.localWakeUpColors) private var colors
    let name: String
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            Image(systemName: "ladybug")
                .font(.system(size: 18))
                .foregroundColor(colors.onSurfaceVariant)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityLabel(L10n.format("jw_diag_school_action", name))
        .accessibilityIdentifier("school_diagnose")
    }
}

// ← SchoolRow
private struct SchoolRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let school: JwSchoolInfo
    var onDiagnoseSchool: () -> Void = {}
    let onClick: () -> Void

    /// ← 原版本 SchoolRow: `val isClickable = school.canImport`
    ///   (已支持, 或未验证且该协议有 parser, 并且有可用 URL)。
    ///   该标志在 原版本 只影响校名文字颜色 — 行本身永远可点(noRippleClickable 恒挂 onClick),
    ///   待适配条目照样进 onSchoolSelected, 由 JwImportFlow 弹「待适配」告知框。
    ///   iOS 若把 Button 门禁绑到该标志上, 待适配行将永远点不动 → 少了 catalogNotice 那一路。
    private var isClickable: Bool {
        school.canImport
    }

    var body: some View {
        // ← 原版本: 行恒可点(availability 只由文字颜色表达), 准入判定在 Activity 侧。
        HStack(spacing: 0) {
            Button(action: onClick) {
                rowContent
            }
            .buttonStyle(SleepyButtonStyle())
            // ← 原版本 diagnoseTrailing: 没有可用教务入口的学校无法抓取, 不提供排错按钮。
            if school.canImport {
                DiagnoseSchoolButton(name: school.name, onClick: onDiagnoseSchool)
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            AndroidSettingsIcon(name: .school, size: 20)   // ← 原 Icons.Outlined.School
                .foregroundColor(colors.onPrimaryContainer)
                .frame(width: 36, height: 36)
                .background(colors.primaryContainer)
                .cornerRadius(SleepyShapes.small)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    schoolStatusBadge
                    Text(school.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(isClickable ? colors.onSurface : colors.onSurfaceVariant)
                }
                if !school.url.isEmpty {
                    Text(JwProtocol.displayName(school.type) + " · " +
                         school.url.replacingOccurrences(of: "https://", with: "")
                             .replacingOccurrences(of: "http://", with: "")
                             .trimmingCharacters(in: CharacterSet(charactersIn: "/")))
                        .font(.system(size: 12))
                        .foregroundColor(colors.onSurfaceVariant)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 4)
    }

    /// ← 原版本 SchoolRow: `if (school.status != STATUS_SUPPORTED && !school.isUnverified)`
    ///   — supported 与 unverified 都不渲染徽章(未验证占列表绝大多数, 满屏徽章会淹没其余信号;
    ///   提示职责移到点进前的 catalogNotice 确认 + 导入成功后的报告弹窗)。
    @ViewBuilder
    private var schoolStatusBadge: some View {
        if school.status == JwSchoolInfo.STATUS_SUPPORTED || school.isUnverified {
            EmptyView()
        } else {
            switch school.status {
            case JwSchoolInfo.STATUS_PENDING:
                badge(label: L10n.t("jw_pending_pending"),
                      background: colors.tertiaryContainer,
                      foreground: colors.onTertiaryContainer)
            case JwSchoolInfo.STATUS_GRAD_PENDING:
                badge(label: L10n.t("jw_pending_pending") + " · " + L10n.t("jw_pending_grad"),
                      background: colors.tertiaryContainer,
                      foreground: colors.onTertiaryContainer)
            case JwSchoolInfo.STATUS_GRAD_SUPPORTED:
                badge(label: L10n.t("jw_pending_grad"),
                      background: colors.secondaryContainer,
                      foreground: colors.onSecondaryContainer)
            case JwSchoolInfo.STATUS_LEGACY:
                badge(label: L10n.t("jw_pending_legacy"),
                      background: colors.surfaceVariant,
                      foreground: colors.onSurfaceVariant)
            default:
                EmptyView()
            }
        }
    }

    private func badge(label: String, background: Color, foreground: Color) -> some View {
        Text(label)
            .font(.system(size: 11))
            .foregroundColor(foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background)
            .cornerRadius(SleepyShapes.small)
    }
}

// ← CustomUrlEntryRow(原版本 520-565): 「自定义教务链接」引导入口 —
// 与 UrlDirectRow 同构(Link 图标 + primary 色)但语义是引导: 点击不导入,
// 聚焦搜索框弹键盘, 用户把教务 URL 输进去后搜索框下方出现 UrlDirectRow 完成导入。
private struct CustomUrlEntryRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 12) {
                AndroidSettingsIcon(name: .link, size: 20)
                    .foregroundColor(colors.onPrimary)
                    .frame(width: 36, height: 36)
                    .background(colors.primary)
                    .cornerRadius(SleepyShapes.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.format("custom_url_entry"))
                        .font(.system(size: 16, weight: .medium))   // ← bodyLarge Medium 16sp
                        .foregroundColor(colors.primary)
                    Text(L10n.format("custom_url_entry_hint"))
                        .font(.system(size: 12))                    // ← bodySmall 12sp
                        .foregroundColor(colors.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
        }
        .buttonStyle(SleepyButtonStyle())
        .accessibilityIdentifier("custom_url_entry_row")
    }
}

// ← UrlDirectRow
private struct UrlDirectRow: View {
    @Environment(\.localWakeUpColors) private var colors
    let url: String
    let protocolType: String?
    /// ← issue #25: 非 nil = 输入 URL 的注册域命中目录条目
    let matchedSchool: JwSchoolInfo?
    let canDiagnose: Bool
    let onDiagnoseSchool: () -> Void
    let onClick: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            importButton
            if canDiagnose {
                DiagnoseSchoolButton(name: matchedSchool?.name ?? url, onClick: onDiagnoseSchool)
            }
        }
    }

    private var importButton: some View {
        Button(action: onClick) {
            HStack(spacing: 12) {
                AndroidSettingsIcon(name: .link, size: 20)
                    .foregroundColor(colors.onPrimary)
                    .frame(width: 36, height: 36)
                    .background(colors.primary)
                    .cornerRadius(SleepyShapes.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.format("url_direct_login"))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(colors.primary)
                        .accessibilityIdentifier("url_direct_row")
                    Text(url)
                        .font(.system(size: 12))
                        .foregroundColor(colors.onSurfaceVariant)
                        .lineLimit(1)
                    if let matched = matchedSchool {
                        // issue #25: 域名映射命中目录条目时, 显示学校名, 比协议名更可确认
                        Text(L10n.format("url_match_school", matched.name))
                            .font(.system(size: 11))   // ← labelSmall 11sp 常规
                            .foregroundColor(colors.primary)
                    } else if let proto = protocolType {
                        Text("\(L10n.format("url_detected")) \(JwProtocol.displayName(proto))")
                            .font(.system(size: 11))   // ← labelSmall 11sp 常规
                            .foregroundColor(colors.primary)
                    } else {
                        Text(L10n.format("url_auto_detect"))
                            .font(.system(size: 11))   // ← labelSmall 11sp 常规
                            .foregroundColor(colors.onSurfaceVariant)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
        }
        .buttonStyle(SleepyButtonStyle())
    }
}

private struct DividerRow: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
            .frame(height: 1)
    }
}
