import XCTest
import WebKit
@testable import Sleepy

/// CHAOXING (超星综合教务) fetch JS 对齐安卓 v1.0.68 行为回归 (红绿)。
/// 安卓对照脚本取自 v1.1.3 JwWebViewLoginScreen.kt 的 CHAOXING_FETCH_JS,
/// 原样保存为 chaoxing_fetch_android_v113.js (含学生端接口回退)。
/// 模式 (同 JwYethanFetchTests): WKWebView + 自定义 scheme 夹具页 + mock fetch +
/// 真生产脚本注入 + 行为断言。同一 harness 同时跑 iOS 生产脚本与安卓脚本,
/// 断言 payload 与请求序列逐项相等 (跨语言 invariant), 另加安卓 v1.0.68
/// 新增守卫的定向断言。
final class JwChaoxingFetchV1068Tests: XCTestCase {
    private struct Capture {
        let payload: [String: Any]
        let requests: [[String: Any]]
    }

    private struct FixtureLoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class Page: NSObject, WKURLSchemeHandler {
        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            let bytes = Data("<!doctype html><html><body></body></html>".utf8)
            urlSchemeTask.didReceive(URLResponse(url: urlSchemeTask.request.url!,
                                                 mimeType: "text/html",
                                                 expectedContentLength: bytes.count,
                                                 textEncodingName: "utf-8"))
            urlSchemeTask.didReceive(bytes)
            urlSchemeTask.didFinish()
        }
        func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    }

    private final class Probe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let loaded: XCTestExpectation
        let completed: XCTestExpectation
        var payload: [String: Any]?
        private(set) var loadFailure: String?
        private var loadSettled = false
        init(loaded: XCTestExpectation, completed: XCTestExpectation) {
            self.loaded = loaded; self.completed = completed
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { settleLoad(webView) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            settleLoad(webView, failure: "didFail: \(error as NSError)")
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            settleLoad(webView, failure: "didFailProvisionalNavigation: \(error as NSError)")
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            settleLoad(webView, failure: "Web content process terminated")
        }
        private func settleLoad(_ webView: WKWebView, failure: String? = nil) {
            if let failure = failure, loadFailure == nil {
                loadFailure = "\(failure); callbackURL=\(webView.url?.absoluteString ?? "<nil>")"
            }
            guard !loadSettled else { return }
            loadSettled = true
            loaded.fulfill()
        }
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any], let json = body["json"] as? String {
                payload = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
            }
            completed.fulfill()
        }
    }

    private func resource(_ name: String, ext: String) throws -> String {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: ext)
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "resources"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func jsonLiteral(_ name: String) throws -> String {
        // The fetch mock returns this as response text, so embed the raw JSON text as a JS string.
        return try jsonLiteralString(resource(name, ext: "json"))
    }

    private func jsonLiteralString(_ value: String) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: [value])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    // MARK: - Harness

    private func androidScript() throws -> String {
        try resource("chaoxing_fetch_android_v113", ext: "js")
    }

    /// responses 键: menu / grdb / xsd / sdp / clock, 缺键请求一律 reject
    /// (Unexpected fixture request), 由脚本 catch 后走 finish({ok:false})。
    private func run(_ script: String, path: String = "/admin", query: String? = nil,
                     bodyHtml: String, iframeBody: String? = nil,
                     responses: [String: (text: String, status: Int)],
                     sdpSideEffect: String = "") throws -> Capture {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Page(), forURLScheme: "sleepy-chaoxing")
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        var urlString = "sleepy-chaoxing://jwxt.jlbtc.edu.cn" + path
        if let query = query { urlString += "?" + query }
        let fixtureURL = try XCTUnwrap(URL(string: urlString))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }

        var fixture = "document.body.innerHTML = \(try jsonLiteralString(bodyHtml));\n"
        if let iframeBody = iframeBody {
            fixture += "var __f = document.createElement('iframe');\n"
            fixture += "__f.style.display = 'none';\n"
            fixture += "document.body.appendChild(__f);\n"
            fixture += "__f.contentDocument.body.innerHTML = \(try jsonLiteralString(iframeBody));\n"
        }
        fixture += "window.__cxRequests = [];\n"
        fixture += "window.__sleepyBridge = {onWiseduResult:function(json){\n"
        fixture += "  window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});\n"
        fixture += "}};\n"
        fixture += "window.__cxFixtures = {\(try fixturesJS(responses))};\n"
        fixture += "window.__cxSdpSideEffect = \(sdpSideEffect.isEmpty ? "null" : "function(){\(sdpSideEffect)}");\n"
        fixture += "window.fetch = function(url, options) {\n"
        fixture += "  options = options || {};\n"
        fixture += "  var u = String(url);\n"
        fixture += "  window.__cxRequests.push({url:u, method:options.method||'GET', credentials:options.credentials||'', headers:options.headers||{}});\n"
        fixture += "  var key = u.indexOf('getMenuList') >= 0 ? 'menu'\n"
        fixture += "    : u.indexOf('queryKbForGrdb') >= 0 ? 'grdb'\n"
        fixture += "    : u.indexOf('queryKbForXsd') >= 0 ? 'xsd'\n"
        fixture += "    : u.indexOf('sdpkkbList') >= 0 ? 'sdp'\n"
        fixture += "    : u.indexOf('getZclistByXnxq') >= 0 ? 'clock' : null;\n"
        fixture += "  if (!key || !window.__cxFixtures[key]) return Promise.reject(new Error('Unexpected fixture request: ' + u));\n"
        fixture += "  if (key === 'sdp' && window.__cxSdpSideEffect) window.__cxSdpSideEffect();\n"
        fixture += "  var spec = window.__cxFixtures[key];\n"
        fixture += "  var s = spec.status;\n"
        fixture += "  return Promise.resolve({ok: s >= 200 && s < 300, status: s, url: u,\n"
        fixture += "    text:function(){return Promise.resolve(spec.text);}});\n"
        fixture += "};\n"

        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + script) { _, error in
            XCTAssertNil(error)
            evaluated.fulfill()
        }
        wait(for: [evaluated, completed], timeout: 10)
        let payload = try XCTUnwrap(probe.payload)
        let readRequests = expectation(description: "Read requests")
        var requests: [[String: Any]]?
        webView.evaluateJavaScript("window.__cxRequests") { result, error in
            XCTAssertNil(error); requests = result as? [[String: Any]]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    private func fixturesJS(_ responses: [String: (text: String, status: Int)]) throws -> String {
        var parts: [String] = []
        for (key, pair) in responses {
            let literal = String(try jsonLiteralString(pair.text).dropFirst().dropLast())
            parts.append("\(key):{text:\(literal),status:\(pair.status)}")
        }
        return parts.joined(separator: ",")
    }

    // MARK: - Fixtures

    private func menuJSON() throws -> String { try resource("chaoxing-menu", ext: "json") }
    private func grdbJSON() throws -> String { try resource("chaoxing-grdb", ext: "json") }
    private func sdpkkbJSON() throws -> String { try resource("chaoxing-sdpkkb", ext: "json") }
    private func clockJSON() throws -> String { try resource("chaoxing-clock", ext: "json") }
    private func legacyPageHTML() throws -> String { try resource("chaoxing-querykbxsd", ext: "html") }
    private func multiSelectedPageHTML() throws -> String { try resource("chaoxing-querykbxsd-multi-selected", ext: "html") }

    // MARK: - 常量与夹具页构造

    private let xhidLowercase = "xhid_JiLinGongShang_2026_A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0U1v2W3x4"
    private let xhidLegacyPage = "legacy_JiLinGongShang_2026_A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0U1v2W3x4"
    private let xhidMainDoc = "maindoc_JiLinGongShang_2026_A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0U1"
    private let xhidIframe = "iframe_JiLinGongShang_2026_B1c2D3e4F5g6H7i8J9k0L1m2N3o4P5q6R7s8T9u0V1w2"
    private let xhidUpper = "XHIDJILIN2026A1B2C3D4E5F6G7H8I9J0K1L2M3N4O5P6Q7R8S9T0U1V2W3X4Y5Z6"

    /// 主文档构造: #xqdm 输入 + 单 option 学期下拉 (浏览器自动选中);
    /// 给 xhid 时同时放 input (context() 读) 与 script 文本 (body 正则场景)。
    private func contextBody(_ xhid: String?) -> String {
        var html = "<input type=\"hidden\" id=\"xqdm\" value=\"1\" />"
        html += "<select id=\"xnxq1\"><option value=\"2026-2027-1\">2026-2027-1</option></select>"
        if let xhid = xhid {
            html += "<input type=\"hidden\" id=\"xhid\" value=\"\(xhid)\" />"
            html += "<script>var xhid = '\(xhid)';</script>"
        }
        return html
    }

    private let loginPageHTML = """
    <html><head><title>统一身份认证</title></head><body>
    <form><input type="text" name="user"/><input type="password" name="pw"/></form>
    <p>会话已过期, 请重新登录</p>
    </body></html>
    """

    private let notFoundHTML = "<html><body><h1>404 page not found</h1></body></html>"

    /// 旧版入口缺学期场景的主文档: 下拉首位 option 无值 → live xnxq 空, 无 xhid。
    private let placeholderTermBody = """
    <input type="hidden" id="xqdm" value="1" />
    <select id="xnxq1"><option value=""></option><option value="2026-2027-1">2026-2027-1</option></select>
    """

    /// 跨语言 invariant: 同 harness 下 iOS 生产脚本与安卓脚本 payload/请求逐项相等。
    private func assertMatchesAndroid(_ ios: Capture, _ android: Capture) {
        XCTAssertEqual(NSDictionary(dictionary: ios.payload), NSDictionary(dictionary: android.payload))
        XCTAssertEqual(NSArray(array: ios.requests), NSArray(array: android.requests))
    }

    // MARK: - 红绿回归测试

    func testHappyPathAdminDeploymentMatchesAndroid() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (try grdbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: contextBody(nil), responses: responses)
        let android = try run(try androidScript(), bodyHtml: contextBody(nil), responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        let dataObj = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any])
        XCTAssertEqual(dataObj["xnxq"] as? String, "2026-2027-1")
        XCTAssertEqual((dataObj["dqzc"] as? NSNumber)?.intValue, 3)
        let periods = try XCTUnwrap(ios.payload["periods"] as? [[String: Any]])
        XCTAssertEqual(periods.count, 5)
        XCTAssertEqual(periods.first?["start"] as? String, "8:00")
        XCTAssertEqual(periods.first?["node"] as? NSNumber, NSNumber(value: 1))
        let rows = try XCTUnwrap(dataObj["rows"] as? [Any])
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(try JwChaoxingParser(data).generateCourseList().count, 2)
    }

    func testNoPrefixDeploymentMatchesAndroid() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (try grdbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let ios = try run(ChaoxingFetchJs.js, path: "/pkgl/xskb/queryKbForXsd", bodyHtml: contextBody(nil), responses: responses)
        let android = try run(try androidScript(), path: "/pkgl/xskb/queryKbForXsd", bodyHtml: contextBody(nil), responses: responses)
        assertMatchesAndroid(ios, android)
        let requests = ios.requests.compactMap { ($0["url"] as? String) }
        XCTAssertEqual(requests.first?.hasSuffix("/api/getMenuList"), true)
        XCTAssertTrue(requests.allSatisfy { !$0.contains("/admin/") })
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
    }

    /// 锁 v1.0.68 xhid 正则放宽: body 文本里含小写/下划线的 60+ 位 xhid 必须被识别。
    /// 旧 iOS 正则 [A-Z0-9]{60,} 拒绝 → 红; 移植后 → 绿。
    func testLowercaseXhidFromBodyAcceptedLikeAndroid() throws {
        let body = contextBody(nil) + "<script>var xhid = '\(xhidLowercase)';</script>"
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (notFoundHTML, 404),
                         "sdp": (try sdpkkbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: body, responses: responses)
        let android = try run(try androidScript(), bodyHtml: body, responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let sdpURL = try XCTUnwrap(ios.requests.compactMap { $0["url"] as? String }
            .first { $0.contains("sdpkkbList") })
        XCTAssertTrue(sdpURL.contains("xhid=" + xhidLowercase))
    }

    /// v1.0.68 旧版入口 DOMParser 回退: grdb 404 + 主文档无 xhid/无学期 →
    /// queryKbForXsd 页面解析 xhid + 明确选中学期 → sdpkkbList。旧 iOS 无此回退 → 红。
    func testLegacyPageFallbackViaQueryKbForXsdLikeAndroid() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (notFoundHTML, 404),
                         "xsd": (try legacyPageHTML(), 200),
                         "sdp": (try sdpkkbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: placeholderTermBody, responses: responses)
        let android = try run(try androidScript(), bodyHtml: placeholderTermBody, responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let sdpURL = try XCTUnwrap(ios.requests.compactMap { $0["url"] as? String }
            .first { $0.contains("sdpkkbList") })
        XCTAssertTrue(sdpURL.contains("xhid=" + xhidLegacyPage))
        XCTAssertTrue(sdpURL.contains("xnxq=2026-2027-1"))
        XCTAssertTrue(sdpURL.contains("xqdm=1"))
    }

    /// v1.0.68 loginHtml 守卫: 接口响应是登录页 HTML (密码框/统一身份认证/会话过期)
    /// → 会话过期错误, 旧 iOS 会把它当 404 继续走 fallback → 误报成功 → 红。
    func testLoginHtmlResponseAbortsAsSessionExpired() throws {
        let query = "xhid=" + xhidUpper
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (loginPageHTML, 200)]
        let ios = try run(ChaoxingFetchJs.js, query: query, bodyHtml: contextBody(nil), responses: responses)
        let android = try run(try androidScript(), query: query, bodyHtml: contextBody(nil), responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, "登录态已失效，请重新登录后导入")
        let urls = ios.requests.compactMap { $0["url"] as? String }
        XCTAssertFalse(urls.contains { $0.contains("sdpkkbList") })
    }

    /// v1.0.68 401/403 状态校验: HTTP 401 → 会话过期; 旧 iOS 报「课表为空」→ 红。
    func test401StatusAbortsAsSessionExpired() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": ("{\"code\":401}", 401)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: contextBody(nil), responses: responses)
        let android = try run(try androidScript(), bodyHtml: contextBody(nil), responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["err"] as? String, "登录态已失效，请重新登录后导入")
    }

    /// v1.0.68 json() 业务码守卫: getMenuList 业务 code 403 → 会话过期中断
    /// (optional 只放行非会话类错误); 旧 iOS 吞掉 menu 失败继续导入 → 红。
    func testMenuCode403AbortsAsSessionExpired() throws {
        let responses = ["menu": ("{\"code\":403}", 200)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: contextBody(nil), responses: responses)
        let android = try run(try androidScript(), bodyHtml: contextBody(nil), responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, "登录态已失效，请重新登录后导入")
        XCTAssertEqual(ios.requests.count, 1)
    }

    /// 多帧一致性: 同源 iframe 也是课表页(带学期选择框)且 xhid 与主文档冲突 → 拒绝且零请求。
    /// iframe 用同步 about:blank doc.write 注入, 无时序竞态。
    func testMismatchedXhidAcrossFramesRejected() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (notFoundHTML, 404),
                         "sdp": (try sdpkkbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let iframe = "<input type=\"hidden\" id=\"xqdm\" value=\"1\" />"
            + "<select id=\"xnxq1\"><option value=\"2026-2027-1\">2026-2027-1</option></select>"
            + "<input type=\"hidden\" id=\"xhid\" value=\"\(xhidIframe)\" />"
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: contextBody(xhidMainDoc), iframeBody: iframe, responses: responses)
        let android = try run(try androidScript(), bodyHtml: contextBody(xhidMainDoc), iframeBody: iframe, responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, "课表页面的学生、校区或学期信息不一致，请重新选择后导入")
        XCTAssertEqual(ios.requests.count, 0)
    }

    /// 门户首页 iframe 里的 xhid 是账号编号, 没有学期选择框时不当作学生编号, 不得误报冲突。
    func testXhidInFrameWithoutTermSelectIsIgnored() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (notFoundHTML, 404),
                         "sdp": (try sdpkkbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let iframe = "<input type=\"hidden\" id=\"xhid\" value=\"\(xhidIframe)\" />"
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: contextBody(xhidMainDoc), iframeBody: iframe, responses: responses)
        let android = try run(try androidScript(), bodyHtml: contextBody(xhidMainDoc), iframeBody: iframe, responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true, "\(ios.payload["err"] ?? "")")
        XCTAssertGreaterThan(ios.requests.count, 0)
    }

    /// v1.0.68 sameContext 复查: 采集期间学期选择被改 → 拒绝; 旧 iOS 无复查 → 红。
    /// (sdpkkbList mock 副作用把下拉 option 值清空, 结束前 liveContext 复查必命中。)
    func testContextChangeDuringCaptureRejected() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (notFoundHTML, 404),
                         "sdp": (try sdpkkbJSON(), 200),
                         "clock": (try clockJSON(), 200)]
        let sideEffect = "var s=document.querySelector('#xnxq1'); if (s && s.options.length) s.options[0].value='';"
        let ios = try run(ChaoxingFetchJs.js, query: "xhid=" + xhidUpper, bodyHtml: contextBody(nil),
                          responses: responses, sdpSideEffect: sideEffect)
        let android = try run(try androidScript(), query: "xhid=" + xhidUpper, bodyHtml: contextBody(nil),
                              responses: responses, sdpSideEffect: sideEffect)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, "采集期间页面或学期已改变，请重新导入")
    }

    /// v1.0.68 selectedTerm: 旧版页有两个显式 selected 学期 → 拒绝; 旧 iOS 不解析旧版页 → 红。
    func testMultipleSelectedTermsRejected() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": (notFoundHTML, 404),
                         "xsd": (try multiSelectedPageHTML(), 200)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: placeholderTermBody, responses: responses)
        let android = try run(try androidScript(), bodyHtml: placeholderTermBody, responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, "课表页存在多个已选学期")
    }

    /// v1.0.68 空课表报错文案与安卓逐字对齐。
    func testEmptyRowsErrorMessageParity() throws {
        let responses = ["menu": (try menuJSON(), 200),
                         "grdb": ("{\"data\":[]}", 200)]
        let ios = try run(ChaoxingFetchJs.js, bodyHtml: contextBody(nil), responses: responses)
        let android = try run(try androidScript(), bodyHtml: contextBody(nil), responses: responses)
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["err"] as? String, "课表为空或响应格式无效，请先打开我的课表后导入")
    }
}
