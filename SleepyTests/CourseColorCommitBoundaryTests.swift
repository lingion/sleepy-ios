import XCTest
import GRDB
@testable import Sleepy

#if compiler(<5.9)
// Swift 5.8(本地 Xcode 14.3.1)无 MainActor.assumeIsolated(5.9+ 标准库 API)。
// 仅在旧编译器下提供同语义回退: 主线程前置断言后同步执行隔离闭包。
// CI Xcode 26.3(Swift 6.2)下此段整体不参与编译, 走标准库实现。
extension MainActor {
    static func assumeIsolated<T>(
        _ operation: @MainActor () throws -> T,
        file: StaticString = #file, line: UInt = #line
    ) rethrows -> T {
        precondition(Thread.isMainThread, "assumeIsolated 回退要求主线程", file: file, line: line)
        return try withoutActuallyEscaping(operation) { escapable in
            try unsafeBitCast(escapable, to: (() throws -> T).self)()
        }
    }
}
#endif

final class CourseColorCommitBoundaryTests: XCTestCase {
    /// 每例结束清场: CLASSIC 早退分支把单例刷回空快照, 不发通知, 零副作用;
    /// 避免本类残留 hueMap 影响后续测试类。
    @MainActor
    override func tearDown() async throws {
        await CourseHueStore.shared.refresh(mode: AppPrefs.COURSE_COLOR_MODE_CLASSIC, dao: nil)
    }

    /// 通知时刻同步捕获的快照日志。refresh 在同一 MainActor 临界区内赋值并发通知,
    /// queue: .main 的监听闭包在主线程同步执行,捕获值即该次刷新的快照,此后不可变;
    /// 断言不再读活单例,外来测试类的异步 refresh 覆盖不影响已捕获证据。
    private final class SnapshotLog: @unchecked Sendable {
        private let lock = NSLock()
        private var maps: [[String: Float]] = []
        func append(_ map: [String: Float]) {
            lock.lock(); maps.append(map); lock.unlock()
        }
        func contains(_ map: [String: Float]) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return maps.contains(map)
        }
    }

    @MainActor
    private func makeFixture() throws -> (UserDefaults, String, AppPrefs, AppDatabase) {
        let suite = "color-commit-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let prefs = AppPrefs(defaults: defaults)
        prefs.setCourseColorMode(AppPrefs.COURSE_COLOR_MODE_CUSTOM)
        prefs.setCourseColorSeedHue(120)
        return (defaults, suite, prefs, try AppDatabase.inMemory())
    }

    @MainActor
    func testRecalcWithInjectedPrefsRefreshesCommittedCache() async throws {
        let (defaults, suite, prefs, db) = try makeFixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        let gid = UUID().uuidString
        let log = SnapshotLog()
        let observer = NotificationCenter.default.addObserver(
            forName: .courseHueStoreChanged, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { log.append(CourseHueStore.shared.hueMap) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let count = CourseColorWriteGlue.recalcAll(dao: db.courseColorDao, gids: [gid], prefs: prefs)
        XCTAssertEqual(count, 1)
        let expected = try db.courseColorDao.getHueMap(CourseColorEntity.globalTableKey)
        XCTAssertFalse(expected.isEmpty)
        let deadline = Date().addingTimeInterval(2)
        while !log.contains(expected) {
            if Date() >= deadline {
                XCTFail("提交后 2s 内未捕获到注入 dao 的缓存快照; expected=\(expected)")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// 回归锁: 本例快照捕获后,外来 dao 的 refresh 覆盖活单例,已捕获证据不受影响。
    /// 旧实现(断言读活单例)在此场景必红;新实现只认通知时刻快照,必绿。
    @MainActor
    func testForeignRefreshAfterCaptureDoesNotInvalidateCapturedSnapshot() async throws {
        let (defaults, suite, prefs, db) = try makeFixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        let gid = UUID().uuidString
        let log = SnapshotLog()
        let observer = NotificationCenter.default.addObserver(
            forName: .courseHueStoreChanged, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { log.append(CourseHueStore.shared.hueMap) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        XCTAssertEqual(CourseColorWriteGlue.recalcAll(dao: db.courseColorDao, gids: [gid], prefs: prefs), 1)
        let expected = try db.courseColorDao.getHueMap(CourseColorEntity.globalTableKey)
        XCTAssertFalse(expected.isEmpty)
        let deadline = Date().addingTimeInterval(2)
        while !log.contains(expected) {
            if Date() >= deadline {
                XCTFail("提交后 2s 内未捕获到注入 dao 的缓存快照; expected=\(expected)")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        // 外来测试类的泄漏 refresh 等价物: 另一个 dao、另一组 gid,直接覆盖单例。
        let foreign = try AppDatabase.inMemory()
        let foreignGid = "foreign-\(UUID().uuidString)"
        XCTAssertEqual(CourseColorWriteGlue.recalcAll(dao: foreign.courseColorDao, gids: [foreignGid], prefs: prefs), 1)
        let foreignMap = try foreign.courseColorDao.getHueMap(CourseColorEntity.globalTableKey)
        await CourseHueStore.shared.refresh(mode: AppPrefs.COURSE_COLOR_MODE_CUSTOM, dao: foreign.courseColorDao)
        // 消抖: 外来 recalcAll 同样派发不等待的 invalidate Task, 可能晚于上面的
        // await refresh 再次覆盖单例; 带期限短轮询等 foreignMap 落地, 不做一次性硬断言。
        let foreignDeadline = Date().addingTimeInterval(2)
        while CourseHueStore.shared.hueMap != foreignMap {
            if Date() >= foreignDeadline {
                XCTFail("外来 refresh 后 2s 内单例未收敛到 foreignMap; foreignMap=\(foreignMap)")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(log.contains(expected), "外来 refresh 覆盖后,通知时刻捕获的本例快照必须仍在日志中")
    }
}
