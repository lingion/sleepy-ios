import XCTest
@testable import Sleepy

/// 河海大学课表框架：门户外壳里的登录字样不算会话失效，真实登录步骤仍然拦下缓存课表。
/// ← app/src/test/java/com/lingion/sleepy/ui/screen/imports/JwHhuFrameSessionTest.kt
final class JwHhuFrameSessionTests: XCTestCase {
    private let hhu = JwSchoolInfo(sortKey: "H", name: "河海大学", type: JwProtocol.TYPE_URP, catalogId: "H_河海大学")

    // Synthetic WebVPN shell: links and messages appear in markup without presenting a login form.
    private let shell = """
        <html><head><script>var expired = "请重新登录"; var qz = "/logon.do";</script></head>
        <body><a href="/authserver/login">统一认证服务</a><iframe name="schedule"></iframe></body></html>
        """

    private func timetable() throws -> String {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "hhu_semester_grid_synthetic", withExtension: "html", subdirectory: "resources/hhu")
                ?? bundle.url(forResource: "hhu_semester_grid_synthetic", withExtension: "html", subdirectory: "hhu"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func capture(_ top: String, child: String, school: JwSchoolInfo) -> FrameCaptureResult {
        FrameTraversalTree.selectBestFrame(
            FrameSnapshotList(url: "https://vpn.example.test/app", declaredMaxDepth: 8, frames: [
                FrameSnapshot(frameName: "(top)", frameSrc: nil, depth: 0, parentPath: [], outerHTML: top, blockedDomain: nil),
                FrameSnapshot(frameName: "schedule", frameSrc: nil, depth: 1, parentPath: ["(top)"], outerHTML: child, blockedDomain: nil)
            ]),
            declaredType: school.type, school: school)
    }

    func testInactiveLoginMarkupDoesNotBlockTheTimetableFrame() throws {
        let child = try timetable()
        let inactive = [
            ("门户外壳", shell),
            ("隐藏的路由字段", """
                <form action="/Logon.do?method=login">
                    <input type="hidden" name="username" value="example">
                    <input type="hidden" name="mode" value="portal">
                    <input type="hidden" name="flow" value="example">
                </form>
                <script>var alternateRoute = "LoginToXk";</script>
                """),
            ("隐藏的登录模板", """
                <div style="display: none">
                    <form action="/authserver/login"><input name="username"><input type="password"></form>
                    <p>会话已超时，请重新登录</p>
                </div>
                """)
        ]
        for (name, top) in inactive {
            XCTAssertTrue(FrameTraversalTree.looksLikeLoginPage(top), name)
            let result = capture(top, child: child, school: hhu)
            XCTAssertEqual(result.status, .ok, name)
            XCTAssertEqual(result.selectedFramePath, ["(top)", "schedule"], name)
            XCTAssertGreaterThan(result.courseCount, 0, name)
        }
        let dormantScript = #"<script>var expired = "请重新登录"; var login = "/authserver/login";</script></html>"#
        let scripted = child.replacingOccurrences(of: "</html>", with: dormantScript)
        XCTAssertNotEqual(scripted, child)
        XCTAssertEqual(capture("<html><body>Portal</body></html>", child: scripted, school: hhu).status, .ok,
                       "课表自带未触发的登录脚本")
    }

    func testActiveLoginStepBlocksTheCachedTimetable() throws {
        let child = try timetable()
        for top in [
            #"<form action="/authserver/login"><input name="username"><input type="password"></form>"#,
            #"<form action="/Logon.do?method=login"><input name="username"></form>"#,
            "<p>会话已超时，请重新登录</p>",
            "<p>会话已超时</p>",
            "<script>window.parent.location.href='logout.aspx'</script>"
        ] {
            XCTAssertEqual(capture(top, child: child, school: hhu).status, .sessionExpired, top)
        }
    }

    func testOtherPagesAndSchoolsKeepTheOrdinaryExpiryHandling() throws {
        let otherPage = #"<table id="Table1"><tr><td>No course rows</td></tr></table>"#
        XCTAssertEqual(capture(shell, child: otherPage, school: hhu).status, .sessionExpired)
        let child = try timetable()
        for type in [JwProtocol.TYPE_QZ, JwProtocol.TYPE_URP, nil] {
            let other = JwSchoolInfo(sortKey: "X", name: "示例大学", type: type, catalogId: "X_示例大学")
            XCTAssertEqual(capture(shell, child: child, school: other).status, .sessionExpired, type ?? "nil")
        }
    }
}
