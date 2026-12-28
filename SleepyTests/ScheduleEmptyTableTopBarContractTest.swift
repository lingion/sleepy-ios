import XCTest

/// 对齐安卓 #566 fix(schedule): 当前课表无课时保留顶栏, 仅主体区换成空态。
/// 有表无课不能再和"有课"做顶栏的两个平级分支(旧结构会让顶栏连同撤回/切表/
/// 加课入口一起消失, 删到最后一门课后无法撤回也无法切表)。
/// 用源码契约锁住顺序: ScheduleTopBar 必须排在 `if !hasCourses` 判断之前,
/// 即顶栏在 hasTable 分支里对两种情况都成立, 无课判断只决定它下面的主体区。
/// 结构断言走源码扫描(沿用 AlignmentV110SettingsCleanupTests 先例)。
final class ScheduleEmptyTableTopBarContractTest: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ relativePath: String) throws -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 结构契约需在模拟器/主机构建运行: \(url.path)")
        }
        return text
    }

    func testNoCourseBranchComesAfterTheTopBar() throws {
        let text = try source("Sleepy/ui/screen/schedule/ScheduleScreen.swift")
        guard let bodyRange = text.range(of: "var body: some View {") else {
            XCTFail("ScheduleScreen.body not found"); return
        }
        let body = text[bodyRange.upperBound...]
        guard let topBarRange = body.range(of: "ScheduleTopBar(") else {
            XCTFail("ScheduleTopBar( not found in ScheduleScreen.body"); return
        }
        guard let noCoursesRange = body.range(of: "if !hasCourses {") else {
            XCTFail("if !hasCourses { not found in ScheduleScreen.body"); return
        }
        XCTAssertLessThan(topBarRange.lowerBound, noCoursesRange.lowerBound,
                          "ScheduleTopBar 必须排在 !hasCourses 判断之前, 让顶栏在有表时恒定可见")
    }
}
