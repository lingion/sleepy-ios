import ObjectiveC
import SwiftUI
import UIKit

/// Keep native swipe paging and make programmatic week changes explicitly animated.
/// The parent owns week selection; intermediate animation completions never publish it.
struct NativeWeekPager<Content: View>: UIViewControllerRepresentable {
    let selection: Int
    let maxWeek: Int
    var animationsEnabled = true
    var pageSignature: ((Int) -> AnyHashable)? = nil
    let onSelect: (Int) -> Void
    @ViewBuilder let content: (Int) -> Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// 测试注入点:生产恒为 PagingController;契约测试用追踪子类截获转场请求。
    var makeController: () -> UIPageViewController = {
        PagingController(transitionStyle: .scroll, navigationOrientation: .horizontal)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = makeController()
        controller.view.backgroundColor = .clear
        controller.view.isOpaque = false
        controller.view.clipsToBounds = true
        controller.view.accessibilityIdentifier = "schedule_week_pager"
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        context.coordinator.controller = controller
        // 首次 update 时视图还没进窗口, 预热会被跳过; 出现后补一个触发点。
        (controller as? PagingController)?.onDidAppear = { [weak coordinator = context.coordinator] in
            coordinator?.schedulePrewarm()
        }
        if let scrollView = controller.view.subviews.compactMap({ $0 as? UIScrollView }).first {
            context.coordinator.attachFallbackPan(to: controller, scrollView: scrollView)
        } else {
            // ← overscrollEffect = null(#530): 排队滚动视图可能晚于 make 创建,布局后补配置。
            (controller as? PagingController)?.onLayoutQueueScroll = { [weak coordinator = context.coordinator] scroll in
                coordinator?.configureQueueScroll(scroll)
            }
        }
        context.coordinator.update(self, environment: context.environment)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.update(self, environment: context.environment)
    }

    static func dismantleUIViewController(_ controller: UIPageViewController, coordinator: Coordinator) {
        coordinator.invalidate()
        controller.delegate = nil
        controller.dataSource = nil
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        weak var controller: UIPageViewController?
        private weak var pagerScrollView: UIScrollView?
        private weak var fallbackPan: PagerFallbackPanGestureRecognizer?
        private var parent: NativeWeekPager?
        private var environment = EnvironmentValues()
        private var hosts: [Int: PageHost] = [:]
        private var hostLRUOrder: [Int] = []
        private let maxRetainedHosts = 8
        private var requestedWeek = 1
        private var weekCount = 1
        private var selectionRevision: UInt = 0
        private var interactiveRevision: UInt?
        private var transitionSource: Int?
        private var transitionTarget: Int?
        private var transitioning = false
        private var drainScheduled = false
        private var prewarmScheduled = false
        /// 最近一次翻页方向(+1 向后, -1 向前), 决定先预热哪一侧。
        private var lastPageDirection = 1
        private var active = true

        private var displayedWeek: Int? {
            (controller?.viewControllers?.first as? PageHost)?.week
        }

        func attachFallbackPan(to controller: UIPageViewController, scrollView: UIScrollView) {
            pagerScrollView = scrollView
            scrollView.delaysContentTouches = true
            scrollView.canCancelContentTouches = true
            let pan = PagerFallbackPanGestureRecognizer(target: self, action: #selector(handleFallbackPan(_:)))
            // Once gestureRecognizerShouldBegin confirms a horizontal page swipe,
            // cancel descendant touches so LessonRow taps/long-presses do not misfire on lift.
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            pan.require(toFail: scrollView.panGestureRecognizer)
            controller.view.addGestureRecognizer(pan)
            fallbackPan = pan
            configureQueueScroll(scrollView)
        }

        /// ← overscrollEffect = null(#530): 翻周容器无边界拉伸回弹;首末周之外不得露出橡皮筋空白。
        func configureQueueScroll(_ scroll: UIScrollView) {
            scroll.bounces = false
            scroll.alwaysBounceHorizontal = false
            scroll.alwaysBounceVertical = false
        }

        private struct EnvSignature: Equatable {
            let colors: WakeUpColorScheme
            let coursePalette: CoursePalette
            let navExtraBottom: CGFloat
            let uiStyle: SleepyUIStyle
            let nativeButtonSurface: Bool
            let systemColorSnapshot: SystemColorSnapshot?
            let colorScheme: ColorScheme
            let layoutDirection: LayoutDirection
            let sizeCategory: ContentSizeCategory
            let dynamicTypeSize: DynamicTypeSize
            let legibilityWeight: LegibilityWeight?
            let displayScale: CGFloat
            let horizontalSizeClass: UserInterfaceSizeClass?
            let verticalSizeClass: UserInterfaceSizeClass?
            let locale: Locale
            let calendar: Calendar
            let timeZone: TimeZone
            let scenePhase: ScenePhase
            let isEnabled: Bool
            let tabIsVisible: Bool

            init(_ env: EnvironmentValues) {
                colors = env.localWakeUpColors
                coursePalette = env.localCoursePalette
                navExtraBottom = env.localNavExtraBottomPadding
                uiStyle = env.sleepyUIStyle
                nativeButtonSurface = env.sleepyNativeButtonSurface
                systemColorSnapshot = env.systemColorSnapshot
                colorScheme = env.colorScheme
                layoutDirection = env.layoutDirection
                sizeCategory = env.sizeCategory
                dynamicTypeSize = env.dynamicTypeSize
                legibilityWeight = env.legibilityWeight
                displayScale = env.displayScale
                horizontalSizeClass = env.horizontalSizeClass
                verticalSizeClass = env.verticalSizeClass
                locale = env.locale
                calendar = env.calendar
                timeZone = env.timeZone
                scenePhase = env.scenePhase
                isEnabled = env.isEnabled
                tabIsVisible = env.sleepyTabIsVisible
            }
        }

        func update(_ parent: NativeWeekPager, environment: EnvironmentValues) {
            guard active else { return }
            let count = max(1, parent.maxWeek)
            let requested = min(max(1, parent.selection), count)
            if requested != requestedWeek || count != weekCount { selectionRevision &+= 1 }
            self.parent = parent
            self.environment = environment
            weekCount = count
            requestedWeek = requested
            let visible = environment.sleepyTabIsVisible
            controller?.view.isUserInteractionEnabled = visible
            if let visibleVC = controller?.viewControllers?.first as? PageHost {
                hosts[visibleVC.week] = visibleVC
            }
            let envSig = EnvSignature(environment)
            let eagerLower = max(1, requested - 1)
            let eagerUpper = min(count, requested + 1)
            let shownWeek = displayedWeek
            let scroll = queueScrollView
            // 拖课钉住源页、或手指正在横移时邻页可能露出, 仍需立即刷新。
            let neighborsMayShow = !parent.animationsEnabled
                || scroll?.isDragging == true || scroll?.isDecelerating == true
            // Updating a root retains each page's SwiftUI identity and scroll state,
            // while skipping rebuilds for unchanged signatures and deferring offscreen cached pages.
            // 看不见的页只做标记, 由空闲预热逐页刷新, 避免一次重建三页卡住主线程。
            for host in Array(hosts.values) {
                let sig = parent.pageSignature?(host.week)
                let changed = host.needsRefresh || sig == nil || host.contentSignature != sig || host.envSignature != envSig
                guard changed else { continue }
                let isVisibleNow = host.week == shownWeek
                    || host.week == transitionSource || host.week == transitionTarget
                    || (neighborsMayShow && (eagerLower...eagerUpper).contains(host.week))
                if isVisibleNow {
                    refresh(host, contentSignature: sig, envSignature: envSig)
                } else {
                    host.needsRefresh = true
                }
            }
            touchHost(requested)
            syncPageVisibility()
            drain()
            prune()
            schedulePrewarm()
        }

        func invalidate() {
            active = false
            parent = nil
            hosts.removeAll()
            hostLRUOrder.removeAll()
        }

        private func syncPageVisibility() {
            for host in hosts.values {
                let isSelected = (host.week == requestedWeek)
                if host.visibility.isSelected != isSelected {
                    host.visibility.isSelected = isSelected
                }
            }
        }

        private func touchHost(_ week: Int) {
            if let idx = hostLRUOrder.firstIndex(of: week) {
                hostLRUOrder.remove(at: idx)
            }
            hostLRUOrder.append(week)
        }

        private func rootView(for week: Int, visibility: PageVisibilityModel) -> AnyView {
            guard let parent else { return AnyView(EmptyView()) }
            // Copy public app/layout values, not container internals: copying
            // the whole environment can replay ancestor overlays inside each page.
            return AnyView(PageAccessibilityWrapper(visibility: visibility, content: parent.content(week))
                .ignoresSafeArea()
                .navigationBarHidden(true)
                .environment(\.localWakeUpColors, environment.localWakeUpColors)
                .environment(\.localCoursePalette, environment.localCoursePalette)
                .environment(\.localNavExtraBottomPadding, environment.localNavExtraBottomPadding)
                .environment(\.sleepyUIStyle, environment.sleepyUIStyle)
                .environment(\.sleepyNativeButtonSurface, environment.sleepyNativeButtonSurface)
                .environment(\.systemColorSnapshot, environment.systemColorSnapshot)
                .environment(\.colorScheme, environment.colorScheme)
                .environment(\.layoutDirection, environment.layoutDirection)
                .environment(\.sizeCategory, environment.sizeCategory)
                .environment(\.dynamicTypeSize, environment.dynamicTypeSize)
                .environment(\.legibilityWeight, environment.legibilityWeight)
                .environment(\.displayScale, environment.displayScale)
                .environment(\.horizontalSizeClass, environment.horizontalSizeClass)
                .environment(\.verticalSizeClass, environment.verticalSizeClass)
                .environment(\.locale, environment.locale)
                .environment(\.calendar, environment.calendar)
                .environment(\.timeZone, environment.timeZone)
                .environment(\.scenePhase, environment.scenePhase)
                .environment(\.isEnabled, environment.isEnabled)
                .tint(environment.localWakeUpColors.primary))
        }

        private func refresh(_ host: PageHost, contentSignature: AnyHashable?, envSignature: EnvSignature) {
            host.needsRefresh = false
            host.rootView = rootView(for: host.week, visibility: host.visibility)
            host.markContentReplaced()
            host.contentSignature = contentSignature
            host.envSignature = envSignature
        }

        private func host(for week: Int) -> PageHost {
            touchHost(week)
            let envSig = EnvSignature(environment)
            let sig = parent?.pageSignature?(week)
            if let existing = hosts[week] {
                if existing.needsRefresh || sig == nil || existing.contentSignature != sig || existing.envSignature != envSig {
                    refresh(existing, contentSignature: sig, envSignature: envSig)
                }
                let isSelected = (week == requestedWeek)
                if existing.visibility.isSelected != isSelected {
                    existing.visibility.isSelected = isSelected
                }
                return existing
            }
            let visibility = PageVisibilityModel(isSelected: week == requestedWeek)
            let host = PageHost(week: week, visibility: visibility,
                                rootView: rootView(for: week, visibility: visibility))
            host.contentSignature = sig
            host.envSignature = envSig
            hosts[week] = host
            return host
        }

        private func drain() {
            guard active, !transitioning, let controller, let parent else { return }
            let current = displayedWeek
            guard current != requestedWeek else { prune(); return }
            let target = requestedWeek
            let destination = host(for: target)
            syncPageVisibility()
            transitioning = true
            transitionSource = current
            transitionTarget = target
            if let current { lastPageDirection = target < current ? -1 : 1 }
            let direction: UIPageViewController.NavigationDirection = target < (current ?? target) ? .reverse : .forward
            let animated = current != nil && parent.animationsEnabled
                && !environment.accessibilityReduceMotion && controller.view.window != nil
            controller.setViewControllers([destination], direction: direction, animated: animated) { [weak self] _ in
                guard let self, self.active else { return }
                self.transitioning = false
                self.transitionSource = nil
                self.transitionTarget = nil
                self.prune()
                self.scheduleDrain()
                self.schedulePrewarm()
            }
            prune()
        }

        private func scheduleDrain() {
            guard active, !drainScheduled else { return }
            drainScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.drainScheduled = false
                self.drain()
            }
        }

        private var queueScrollView: UIScrollView? {
            pagerScrollView ?? controller?.view.subviews.compactMap({ $0 as? UIScrollView }).first
        }

        /// 手指起手时系统才来要邻页, 现场建页加首次布局会顿一下; 这里趁空闲提前建好。
        /// 合并到下一轮主队列执行, 不占用当前这次更新或转场收尾。
        func schedulePrewarm() {
            guard active, !prewarmScheduled else { return }
            prewarmScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.prewarmScheduled = false
                self.prewarmOnePage()
            }
        }

        /// 每次只处理一页, 处理完再排下一轮, 让触摸事件能插进来。
        /// 条件不满足时直接放弃, 等下一个触发点, 不自行重试。
        private func prewarmOnePage() {
            guard active, !transitioning, let parent, parent.animationsEnabled,
                  environment.sleepyTabIsVisible,
                  let view = controller?.view, view.window != nil, !view.bounds.isEmpty,
                  let current = displayedWeek, current == requestedWeek else { return }
            if let scroll = queueScrollView,
               scroll.isTracking || scroll.isDragging || scroll.isDecelerating { return }
            let size = view.bounds.size
            for week in [current + lastPageDirection, current - lastPageDirection]
            where (1...weekCount).contains(week) && !isWarm(week, size: size) {
                let page = host(for: week)
                layoutForPrewarm(page, in: view, offset: week < current ? -size.width : size.width)
                page.prewarmedSize = size
                prune()
                schedulePrewarm()
                return
            }
        }

        /// 不在窗口里的 SwiftUI 宿主只接收根视图, 不会创建页面内的视图, 所以要短暂挂进窗口布局。
        /// 挂载与移除在同一轮主队列内完成, 中途不会上屏; 位置取翻页时邻页本来的左右侧,
        /// 页面期间上报的全局坐标不会盖住当前页。
        private func layoutForPrewarm(_ page: PageHost, in container: UIView, offset: CGFloat) {
            guard let pageView = page.view else { return }
            let borrowed = pageView.superview == nil
            UIView.performWithoutAnimation {
                if borrowed {
                    pageView.frame = container.bounds.offsetBy(dx: offset, dy: 0)
                    container.insertSubview(pageView, at: 0)
                }
                pageView.setNeedsLayout()
                pageView.layoutIfNeeded()
                if borrowed { pageView.removeFromSuperview() }
            }
        }

        private func isWarm(_ week: Int, size: CGSize) -> Bool {
            guard let page = hosts[week], !page.needsRefresh, page.prewarmedSize == size else { return false }
            return page.envSignature == EnvSignature(environment)
                && page.contentSignature == parent?.pageSignature?(week)
        }

        private func prune() {
            guard let current = transitionSource ?? displayedWeek else { return }
            let anchor = min(max(current, 1), weekCount)
            var retained = Set(max(1, anchor - 1)...min(weekCount, anchor + 1))
            retained.insert(current)
            if let target = transitionTarget { retained.insert(target) }
            // Keep immediate neighbors pinned plus recent MRU pages up to bounded window for instant week reversals.
            var remainingBudget = max(0, maxRetainedHosts - retained.count)
            for week in hostLRUOrder.reversed() where !retained.contains(week) && (1...weekCount).contains(week) {
                if remainingBudget == 0 { break }
                retained.insert(week)
                remainingBudget -= 1
            }
            hosts = hosts.filter { retained.contains($0.key) }
            hostLRUOrder.removeAll { !retained.contains($0) }
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard active, let page = viewController as? PageHost, page.week > 1,
                  page.week - 1 <= weekCount else { return nil }
            let previous = host(for: page.week - 1)
            prune()
            return previous
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard active, let page = viewController as? PageHost,
                  page.week < weekCount else { return nil }
            let next = host(for: page.week + 1)
            prune()
            return next
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                willTransitionTo pendingViewControllers: [UIViewController]) {
            guard active, !transitioning else { return }
            transitioning = true
            interactiveRevision = selectionRevision
            transitionSource = displayedWeek
            if let pending = pendingViewControllers.first as? PageHost {
                touchHost(pending.week)
                let sig = parent?.pageSignature?(pending.week)
                let envSig = EnvSignature(environment)
                if pending.needsRefresh || sig == nil || pending.contentSignature != sig || pending.envSignature != envSig {
                    refresh(pending, contentSignature: sig, envSignature: envSig)
                }
                hosts[pending.week] = pending
                transitionTarget = pending.week
            }
            prune()
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard active, let revision = interactiveRevision else { return }
            interactiveRevision = nil
            transitioning = false
            if completed, let source = transitionSource, let week = displayedWeek, week != source {
                lastPageDirection = week < source ? -1 : 1
            }
            transitionSource = nil
            transitionTarget = nil
            if completed, revision == selectionRevision, let week = displayedWeek,
               (1...weekCount).contains(week) {
                requestedWeek = week
                syncPageVisibility()
                parent?.onSelect(week)
            }
            prune()
            scheduleDrain()
            schedulePrewarm()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === fallbackPan,
                  let pan = gestureRecognizer as? PagerFallbackPanGestureRecognizer,
                  active, !transitioning, weekCount > 1,
                  let view = controller?.view, view.window != nil,
                  let scroll = pagerScrollView, scroll.isScrollEnabled, scroll.panGestureRecognizer.isEnabled,
                  scroll.panGestureRecognizer.state != .began, scroll.panGestureRecognizer.state != .changed,
                  !scroll.isDragging, !scroll.isDecelerating,
                  !hasActiveDragGesture(from: view),
                  !hasActiveDescendantScroll(in: scroll) else { return false }
            let d = pan.displacement
            return abs(d.x) > abs(d.y) * 1.25 && abs(d.x) >= 6
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === fallbackPan else { return false }
            if otherGestureRecognizer.name == "sleepy.courseDrag"
                || otherGestureRecognizer.name == "sleepy.gridRowPinch"
                || otherGestureRecognizer is UIPinchGestureRecognizer {
                return false
            }
            if otherGestureRecognizer is UITapGestureRecognizer
                || otherGestureRecognizer is UILongPressGestureRecognizer {
                return false
            }
            if let otherPan = otherGestureRecognizer as? UIPanGestureRecognizer, otherPan.view is UIScrollView {
                return false
            }
            return true
        }

        @objc private func handleFallbackPan(_ sender: UIPanGestureRecognizer) {
            guard let pan = sender as? PagerFallbackPanGestureRecognizer,
                  pan.state == .ended, active, !transitioning,
                  let controller, let view = controller.view, view.window != nil,
                  let parent else { return }
            let d = pan.displacement
            let vel = pan.velocity(in: view)
            guard abs(d.x) > abs(d.y),
                  abs(d.x) >= 24 || abs(vel.x) >= 250 else { return }
            let current = displayedWeek ?? requestedWeek
            let horizontal = abs(d.x) >= 24 ? d.x : vel.x
            let target = current + (horizontal > 0 ? -1 : 1)
            guard (1...weekCount).contains(target), target != current else { return }
            let destination = host(for: target)
            let swipeRevision = selectionRevision
            transitioning = true
            transitionSource = current
            transitionTarget = target
            lastPageDirection = target < current ? -1 : 1
            let direction: UIPageViewController.NavigationDirection = target < current ? .reverse : .forward
            let animated = parent.animationsEnabled && !environment.accessibilityReduceMotion
            controller.setViewControllers([destination], direction: direction, animated: animated) { [weak self] _ in
                guard let self, self.active else { return }
                self.transitioning = false
                self.transitionSource = nil
                self.transitionTarget = nil
                if swipeRevision == self.selectionRevision,
                   let week = self.displayedWeek,
                   (1...self.weekCount).contains(week) {
                    self.requestedWeek = week
                    self.syncPageVisibility()
                    self.parent?.onSelect(week)
                }
                self.prune()
                self.scheduleDrain()
                self.schedulePrewarm()
            }
            prune()
        }

        private func hasActiveDragGesture(from view: UIView) -> Bool {
            var cur: UIView? = view
            while let v = cur {
                if (v.gestureRecognizers ?? []).contains(where: {
                    $0.name == "sleepy.courseDrag" && ($0.state == .began || $0.state == .changed)
                }) {
                    return true
                }
                cur = v.superview
            }
            return false
        }

        private func hasActiveDescendantScroll(in view: UIView) -> Bool {
            for child in view.subviews {
                if let scroll = child as? UIScrollView,
                   scroll.isDragging || scroll.panGestureRecognizer.state == .began || scroll.panGestureRecognizer.state == .changed {
                    return true
                }
                if hasActiveDescendantScroll(in: child) { return true }
            }
            return false
        }

        private final class PageVisibilityModel: ObservableObject {
            @Published var isSelected: Bool
            init(isSelected: Bool) { self.isSelected = isSelected }
        }

        private struct PageAccessibilityWrapper<PageContent: View>: View {
            @ObservedObject var visibility: PageVisibilityModel
            let content: PageContent
            var body: some View {
                content.accessibilityHidden(!visibility.isSelected)
            }
        }

        private final class PageHost: UIHostingController<AnyView> {
            let week: Int
            let visibility: PageVisibilityModel
            var contentSignature: AnyHashable?
            var envSignature: EnvSignature?
            var needsRefresh = false
            /// 预热时用的页面尺寸; nil 表示还没预热过。
            var prewarmedSize: CGSize?
            private var needsScrollConfiguration = true
            private var lastConfiguredSize: CGSize = .zero
            private var lastLegacyLayoutSize: CGSize = .zero

            init(week: Int, visibility: PageVisibilityModel, rootView: AnyView) {
                self.week = week
                self.visibility = visibility
                super.init(rootView: rootView)
                automaticallyAdjustsScrollViewInsets = false
                edgesForExtendedLayout = []
                viewRespectsSystemMinimumLayoutMargins = false
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

            override func viewDidLoad() {
                super.viewDidLoad()
                view.backgroundColor = .clear
                view.isOpaque = false
                view.clipsToBounds = true
                view.insetsLayoutMarginsFromSafeArea = false
                if #available(iOS 16.4, *) {
                    safeAreaRegions = []
                } else {
                    SleepyLegacyHostingSafeArea.disable(for: view)
                }
            }

            /// 内容被替换后滚动视图可能重建, 下一次布局需要重新配置。
            func markContentReplaced() {
                needsScrollConfiguration = true
                viewIfLoaded?.setNeedsLayout()
            }

            /// 屏外预热时做过的配置, 挂上窗口后再核对一次。
            override func viewWillAppear(_ animated: Bool) {
                super.viewWillAppear(animated)
                needsScrollConfiguration = true
                view.setNeedsLayout()
            }

            override func viewDidLayoutSubviews() {
                super.viewDidLayoutSubviews()
                // 遍历整棵子视图树有开销, 只在尺寸或内容变化后做, 找到滚动视图即停。
                if view.bounds.size != lastConfiguredSize {
                    lastConfiguredSize = view.bounds.size
                    needsScrollConfiguration = true
                }
                if needsScrollConfiguration, Self.disableScrollViewInsetAdjustment(in: view) {
                    needsScrollConfiguration = false
                }
                if #unavailable(iOS 16.4) {
                    let size = view.bounds.size
                    if size != lastLegacyLayoutSize {
                        lastLegacyLayoutSize = size
                        view.setNeedsUpdateConstraints()
                    }
                }
            }

            private static func disableScrollViewInsetAdjustment(in root: UIView) -> Bool {
                var found = false
                for child in root.subviews {
                    if let scroll = child as? UIScrollView {
                        found = true
                        if scroll.contentInsetAdjustmentBehavior != .never {
                            scroll.contentInsetAdjustmentBehavior = .never
                        }
                        if !scroll.delaysContentTouches { scroll.delaysContentTouches = true }
                        if !scroll.canCancelContentTouches { scroll.canCancelContentTouches = true }
                    }
                    if disableScrollViewInsetAdjustment(in: child) { found = true }
                }
                return found
            }
        }
    }
}

/// Prevent UIPageViewController's internal _UIQueuingScrollView from adjusting
/// top/bottom insets or drifting vertically when embedded inside NavigationController on iOS 15.
/// 非 private:契约测试以追踪子类走 makeUIViewController 真实配置路径。
class PagingController: UIPageViewController {
    /// 排队滚动视图晚建时的补配置回调(边界回弹抑制,← overscrollEffect = null)。
    var onLayoutQueueScroll: ((UIScrollView) -> Void)?
    var onDidAppear: (() -> Void)?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onDidAppear?()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        automaticallyAdjustsScrollViewInsets = false
        edgesForExtendedLayout = []
        configureQueueScrollView()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        configureQueueScrollView()
    }

    private func configureQueueScrollView() {
        for case let scroll as UIScrollView in view.subviews {
            onLayoutQueueScroll?(scroll)
            if scroll.contentInsetAdjustmentBehavior != .never {
                scroll.contentInsetAdjustmentBehavior = .never
            }
            if scroll.alwaysBounceVertical {
                scroll.alwaysBounceVertical = false
            }
            if scroll.showsVerticalScrollIndicator {
                scroll.showsVerticalScrollIndicator = false
            }
            if !scroll.isDirectionalLockEnabled {
                scroll.isDirectionalLockEnabled = true
            }
            if abs(scroll.contentOffset.y) > 0.5 {
                scroll.contentOffset.y = 0
            }
            if abs(scroll.contentInset.top) > 0.5 || abs(scroll.contentInset.bottom) > 0.5 {
                var inset = scroll.contentInset
                inset.top = 0
                inset.bottom = 0
                scroll.contentInset = inset
            }
        }
    }
}

/// Polyfill `UIHostingController.safeAreaRegions = []` on iOS < 16.4 so embedded
/// pager pages never pick up ancestor navigation or status bar safe-area insets.
@MainActor
enum SleepyLegacyHostingSafeArea {
    static func disable(for view: UIView) {
        guard let viewClass = object_getClass(view) else { return }
        let baseName = String(cString: class_getName(viewClass))
        guard !baseName.hasSuffix("_SleepyIgnoreSafeArea") else { return }
        let subclassName = "\(baseName)_SleepyIgnoreSafeArea"
        if let existing = NSClassFromString(subclassName) {
            object_setClass(view, existing)
            return
        }
        guard let cName = (subclassName as NSString).utf8String,
              let subclass = objc_allocateClassPair(viewClass, cName, 0) else { return }
        if let method = class_getInstanceMethod(UIView.self, #selector(getter: UIView.safeAreaInsets)) {
            let zeroSafeArea: @convention(block) (AnyObject) -> UIEdgeInsets = { _ in .zero }
            class_addMethod(subclass, #selector(getter: UIView.safeAreaInsets),
                            imp_implementationWithBlock(zeroSafeArea),
                            method_getTypeEncoding(method))
        }
        objc_registerClassPair(subclass)
        object_setClass(view, subclass)
    }
}

private final class PagerFallbackPanGestureRecognizer: UIPanGestureRecognizer {
    private var startLocation: CGPoint?
    private var latestLocation: CGPoint?

    var displacement: CGPoint {
        guard let startLocation, let latestLocation else { return .zero }
        return CGPoint(x: latestLocation.x - startLocation.x, y: latestLocation.y - startLocation.y)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first {
            let point = touch.location(in: view)
            startLocation = point
            latestLocation = point
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first {
            latestLocation = touch.location(in: view)
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        startLocation = nil
        latestLocation = nil
        super.reset()
    }
}
