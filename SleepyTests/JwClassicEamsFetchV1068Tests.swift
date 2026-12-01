import XCTest
import WebKit
@testable import Sleepy

/// CLASSIC_EAMS (经典正方) fetch 脚本与安卓 v1.0.68 合并式对齐回归 (红绿)。
/// 安卓真相: JwWebViewLoginScreen.kt v1.0.68 CLASSIC_EAMS_FETCH_JS (2318-2429),
/// 逐字落盘为 classic_eams_fetch_android_v1068.js 夹具 (sed 直取, 零转写)。
/// 模式 (同 JwYethanFetchTests / JwChaoxingFetchV1068Tests): WKWebView +
/// 自定义 scheme 夹具页 + mock fetch + 真生产脚本注入 + 行为断言。
/// 合并原则: 安卓两处领先行为 (南开 host 子串匹配 / 候选 POST fail-continue)
/// 移植后与安卓同场景逐项相等; iOS 既有优势 (深度 8 选帧 / 宽登录指纹 /
/// response.ok / 密码框 / 已含课表免冗余 POST) 全保留并锁绿。
final class JwClassicEamsFetchV1068Tests: XCTestCase {
    private struct Capture {
        let payload: [String: Any]
        let requests: [[String: Any]]
    }

    private struct FixtureLoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class Page: NSObject, WKURLSchemeHandler {
        /// path → 正文 HTML。嵌套帧测试用真实同源 URL 帧树 (about:blank/srcdoc 的
        /// origin 是 "null", sameOrigin 必拒), 每路径可注入不同正文。
        var bodies: [String: String] = [:]
        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            let path = urlSchemeTask.request.url?.path ?? "/"
            let inner = bodies[path] ?? ""
            let bytes = Data("<!doctype html><html><body>\(inner)</body></html>".utf8)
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
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "resources")
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "resources/classic_eams")
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "classic_eams"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func jsonLiteralString(_ value: String) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: [value])
        let wrapped = try XCTUnwrap(String(data: bytes, encoding: .utf8))
        // JSONSerialization 出的是数组包装 ["x"]; 数组是 truthy 对象, 直接内插会让
        // 夹具字段 (entry.url 等) 变数组, `entry.url || u` 取不中回退, new URL(array)
        // 强转 "" 抛 TypeError — entry 流曾因此全灭。必须剥壳成裸字符串字面量。
        return String(wrapped.dropFirst().dropLast())
    }

    // MARK: - Harness

    private func androidScript() throws -> String {
        try resource("classic_eams_fetch_android_v1068", ext: "js")
    }

    private struct ResponseSpec {
        let status: Int
        let url: String?
        let text: String
    }

    /// mock fetch 状态: entrySpec = GET courseTableForStd.action 的应答 (nil = 拒绝该请求);
    /// postQueue = POST courseTableForStd!courseTable.action 的应答序列 (按序 shift, 空 = 拒绝)。
    /// 未识别 URL 一律 reject (Unexpected fixture request)。
    private func run(_ script: String, host: String, path: String = "/",
                     bodyHtml: String,
                     entryResponse: ResponseSpec? = nil,
                     postResponses: [ResponseSpec] = [],
                     framePages: [String: String]? = nil) throws -> Capture {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        let page = Page()
        page.bodies = framePages ?? [:]
        configuration.setURLSchemeHandler(page, forURLScheme: "sleepy-classic")
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: "sleepy-classic://\(host)\(path)"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }

        var fixture = ""
        if framePages != nil {
            // 真实 URL 帧树: 主正文与帧创建同 eval 落位, 等最深帧 scope 就绪后再注
            // mock + 脚本 (第二 eval 不再重写主正文, 免把已建帧清掉)。
            let setup = "document.body.innerHTML = \(try jsonLiteralString(bodyHtml));"
                + "var f1=document.createElement('iframe');f1.src='/l1';document.body.appendChild(f1);"
            webView.evaluateJavaScript(setup) { _, _ in }
            guard waitForReady(webView, check: Self.frameReadyCheck) else {
                throw FixtureLoadError(message: "嵌套帧树未就绪")
            }
        } else {
            fixture += "document.body.innerHTML = \(try jsonLiteralString(bodyHtml));\n"
        }
        fixture += "window.__classicRequests = [];\n"
        fixture += "window.__sleepyBridge = {onWiseduResult:function(json){\n"
        fixture += "  window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});\n"
        fixture += "}};\n"
        if let entry = entryResponse {
            fixture += "window.__classicEntrySpec = {status:\(entry.status),"
            fixture += "url:\(try jsonLiteralString(entry.url ?? "")),"
            fixture += "text:\(try jsonLiteralString(entry.text))};\n"
        } else {
            fixture += "window.__classicEntrySpec = null;\n"
        }
        fixture += "window.__classicPostQueue = [\(try specsJS(postResponses))];\n"
        fixture += "window.fetch = function(url, options) {\n"
        fixture += "  options = options || {};\n"
        fixture += "  var u = String(url);\n"
        fixture += "  window.__classicRequests.push({url:u, method:options.method||'GET', credentials:options.credentials||'', headers:options.headers||{}, body:options.body||''});\n"
        fixture += "  if (u.indexOf('courseTableForStd!courseTable.action') >= 0) {\n"
        fixture += "    if (!window.__classicPostQueue.length) return Promise.reject(new Error('Unexpected fixture request: ' + u));\n"
        fixture += "    var spec = window.__classicPostQueue.shift();\n"
        fixture += "    return Promise.resolve({ok: spec.status >= 200 && spec.status < 300, status: spec.status,"
        fixture += "      url: spec.url || u, text:function(){return Promise.resolve(spec.text);}});\n"
        fixture += "  }\n"
        fixture += "  if (u.indexOf('courseTableForStd.action') >= 0) {\n"
        fixture += "    var entry = window.__classicEntrySpec;\n"
        fixture += "    if (!entry) return Promise.reject(new Error('Unexpected fixture request: ' + u));\n"
        fixture += "    return Promise.resolve({ok: entry.status >= 200 && entry.status < 300, status: entry.status,"
        fixture += "      url: entry.url || u, text:function(){return Promise.resolve(entry.text);}});\n"
        fixture += "  }\n"
        fixture += "  return Promise.reject(new Error('Unexpected fixture request: ' + u));\n"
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
        webView.evaluateJavaScript("window.__classicRequests") { result, error in
            XCTAssertNil(error); requests = result as? [[String: Any]]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    private func specsJS(_ specs: [ResponseSpec]) throws -> String {
        var parts: [String] = []
        for spec in specs {
            parts.append("{status:\(spec.status),url:\(try jsonLiteralString(spec.url ?? "")),text:\(try jsonLiteralString(spec.text))}")
        }
        return parts.joined(separator: ",")
    }

    /// 真实 URL 嵌套帧的就绪探针: 最深帧正文含 courseTableForStd 锚点即就绪。
    private static let frameReadyCheck = """
    (function(){
      try {
        var f1 = document.querySelector('iframe');
        if (!f1) return '0';
        var d1 = f1.contentDocument;
        if (!d1 || !d1.body) return '0';
        var f2 = d1.querySelector('iframe');
        if (!f2) return '0';
        var d2 = f2.contentDocument;
        if (!d2 || !d2.body) return '0';
        return d2.body.innerHTML.indexOf('courseTableForStd') >= 0 ? '1' : '0';
      } catch(e) { return '0'; }
    })()
    """

    /// 轮询等待嵌套帧树就绪 (真实路径帧异步加载, 必须等 scope 落位再注脚本)。
    private func waitForReady(_ webView: WKWebView, check: String, timeout: TimeInterval = 5) -> Bool {
        let ready = XCTestExpectation(description: "Nested frame tree ready")
        let deadline = Date().addingTimeInterval(timeout)
        var settled = false
        var ok = false
        func poll() {
            guard !settled else { return }
            webView.evaluateJavaScript(check) { result, _ in
                guard !settled else { return }
                if (result as? String) == "1" {
                    ok = true
                    settled = true
                    ready.fulfill()
                } else if Date() >= deadline {
                    settled = true
                    ready.fulfill()
                } else {
                    poll()
                }
            }
        }
        poll()
        wait(for: [ready], timeout: timeout + 5)
        return ok
    }

    // MARK: - 夹具

    private func entryPageHTML() throws -> String { try resource("nankai-entry-page", ext: "html") }
    private func courseTableHTML() throws -> String { try resource("nankai-course-table-action", ext: "html") }

    /// 门户桩页: 无 courseTableForStd 锚点、无课表 — 用户停在门户首页形态。
    private let portalStubHTML = """
    <html><head><title>门户</title></head><body>
    <p>综合信息门户欢迎您</p>
    <a href="/some/app">其他应用</a>
    </body></html>
    """

    /// 登录页形态: 含密码框, 无课表。
    private let loginPageHTML = """
    <html><head><title>统一身份认证</title></head><body>
    <form><input type="text" name="user"/><input type="password" name="pw"/></form>
    <p>会话已过期, 请重新登录</p>
    </body></html>
    """

    private let expiredSessionMessage = "登录态已失效，请在 WebView 内重新登录后再试"
    private let portalHint = "请先在门户进入教务管理→我的课表页面后再点导入"

    private let candidateA = "ignoreHead=1&setting.kind=std&startWeek=&project.id=1&semester.id=4384&ids=2023000001"
    private let candidateB = "ignoreHead=1&setting.kind=std&startWeek=&semester.id=4384&ids=2023000001"

    private func assertMatchesAndroid(_ ios: Capture, _ android: Capture) {
        XCTAssertEqual(NSDictionary(dictionary: ios.payload), NSDictionary(dictionary: android.payload))
        XCTAssertEqual(NSArray(array: ios.requests), NSArray(array: android.requests))
    }

    private func postRequests(_ capture: Capture) -> [[String: Any]] {
        capture.requests.filter { ($0["method"] as? String) == "POST" }
    }

    // MARK: - 移植行为 1: 南开 host 子串匹配 (WebVPN 改写域名) — 红绿

    /// 安卓 v1.0.68 (issue #236): hostname 含 eamis.nankai.edu.cn 即命中自动动线,
    /// 容纳 WebVPN 改写域名 (eamis.nankai.edu.cn.webvpn.nankai.edu.cn 形态)。
    /// 旧 iOS 严格相等拒绝该 host → 停门户直接报 hint, 入口 GET 从未发出 → 红。
    func testNankaiWebVpnRewrittenHostAutoEntersLikeAndroid() throws {
        let host = "eamis.nankai.edu.cn.webvpn.nankai.edu.cn"
        let entrySpec = ResponseSpec(status: 200, url: nil, text: try entryPageHTML())
        let postSpec = ResponseSpec(status: 200, url: nil, text: try courseTableHTML())
        let ios = try run(JwClassicEamsFetch.js, host: host, bodyHtml: portalStubHTML,
                          entryResponse: entrySpec, postResponses: [postSpec])
        let android = try run(try androidScript(), host: host, bodyHtml: portalStubHTML,
                              entryResponse: entrySpec, postResponses: [postSpec])
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        XCTAssertTrue(data.contains("new TaskActivity("))
        XCTAssertEqual(ios.payload["periods"] as? [String], [])
        let requests = ios.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0]["method"] as? String, "GET")
        XCTAssertTrue((requests[0]["url"] as? String)?.hasSuffix("/courseTableForStd.action") == true)
        XCTAssertEqual(requests[1]["method"] as? String, "POST")
        XCTAssertEqual(requests[1]["body"] as? String, candidateA)
    }

    /// 南开直连 host (严格相等旧形态) 行为不变: 桩页上仍自动 GET 入口页取 scope。
    func testNankaiDirectHostStillAutoEnters() throws {
        let entrySpec = ResponseSpec(status: 200, url: nil, text: try entryPageHTML())
        let postSpec = ResponseSpec(status: 200, url: nil, text: try courseTableHTML())
        let ios = try run(JwClassicEamsFetch.js, host: "eamis.nankai.edu.cn", bodyHtml: portalStubHTML,
                          entryResponse: entrySpec, postResponses: [postSpec])
        let android = try run(try androidScript(), host: "eamis.nankai.edu.cn", bodyHtml: portalStubHTML,
                              entryResponse: entrySpec, postResponses: [postSpec])
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        XCTAssertEqual(ios.requests.count, 2)
    }

    /// 非南开 host 的门户桩页不变: 不自动进入, 直接给精确动线 hint, 零请求。
    func testNonNankaiStubStillPromptsPortalHint() throws {
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: portalStubHTML)
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, portalHint)
        XCTAssertEqual(ios.requests.count, 0)
    }

    // MARK: - 移植行为 2: 候选 POST fail-continue — 红绿

    /// 安卓 v1.0.68 语义: 首候选响应不可用 (HTTP 404) 跳次候选继续, 不整体失败。
    /// 旧 iOS read() 对 !response.ok 抛错 → 整链 catch → 整体失败 → 红。
    func testFirstCandidate404ContinuesToSecondCandidateLikeAndroid() throws {
        let notFound = "<html><body><h1>404 page not found</h1></body></html>"
        let entryBody = try entryPageHTML()
        let courseBody = try courseTableHTML()
        // 主文档即课表入口页形态 (scope 直接命中, 不走入口动线) → 纯候选链对比。
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                          postResponses: [ResponseSpec(status: 404, url: nil, text: notFound),
                                          ResponseSpec(status: 200, url: nil, text: courseBody)])
        let android = try run(try androidScript(), host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                              postResponses: [ResponseSpec(status: 404, url: nil, text: notFound),
                                              ResponseSpec(status: 200, url: nil, text: courseBody)])
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        XCTAssertTrue(data.contains("new TaskActivity("))
        let posts = postRequests(ios)
        XCTAssertEqual(posts.count, 2)
        XCTAssertEqual(posts[0]["body"] as? String, candidateA)
        XCTAssertEqual(posts[1]["body"] as? String, candidateB)
    }

    /// 全部候选响应不可用 → 全部耗尽后才失败, 报「未返回课表数据」而非 HTTP 错误。
    /// 旧 iOS 首候选即报 HTTP 404 → 红。
    func testAllCandidatesUnavailableFailsOnlyAfterExhaustion() throws {
        let notFound = "<html><body><h1>404 page not found</h1></body></html>"
        let entryBody = try entryPageHTML()
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                          postResponses: [ResponseSpec(status: 404, url: nil, text: notFound),
                                          ResponseSpec(status: 500, url: nil, text: "server error")])
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(ios.payload["err"] as? String, "教务页未返回课表数据，请进入我的课表页面后重试")
        XCTAssertEqual(postRequests(ios).count, 2)
    }

    /// 既有质量闸保留: 候选一命中课表立即成功, 不再对剩余候选冗余 POST (与安卓一致)。
    func testFirstCandidateSuccessSkipsRemainingPostLikeAndroid() throws {
        let entryBody = try entryPageHTML()
        let courseBody = try courseTableHTML()
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                          postResponses: [ResponseSpec(status: 200, url: nil, text: courseBody)])
        let android = try run(try androidScript(), host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                              postResponses: [ResponseSpec(status: 200, url: nil, text: courseBody)])
        assertMatchesAndroid(ios, android)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        XCTAssertEqual(postRequests(ios).count, 1)
        XCTAssertEqual(postRequests(ios).first?["body"] as? String, candidateA)
    }

    /// iOS 优势保留: 顶层文档已含课表 (hasCourses) 直接成功, 零 POST。
    /// (安卓 findScope 无此短路, 同场景仍会冗余 POST 一次 — 差异为有意保留。)
    func testDocumentAlreadyContainingCoursesSucceedsWithZeroPost() throws {
        let courseBody = try courseTableHTML()
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: courseBody)
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        XCTAssertTrue(data.contains("new TaskActivity("))
        XCTAssertEqual(ios.requests.count, 0)
    }

    // MARK: - iOS 优势保留: 深度 8 选帧 — 锁绿

    /// 课表 scope 藏在二层嵌套同源 iframe (文档 → frame1 → frame2) 中,
    /// 深度 8 的 DFS 选帧必须命中。安卓 findScope 只看顶层+直接子帧, 此场景必败 —
    /// 差异为有意保留的 iOS 优势。
    func testCourseScopeFoundInNestedIframesWithinDepthEight() throws {
        // 真实同源 URL 帧树: 主文档 → /l1 → /l2, scope 在最深层。
        // (about:blank/srcdoc 的 origin 是 "null", context 的同源闸必拒, 不能用。)
        let scopeHTML = """
        <form name="courseTableForm" action="courseTableForStd!courseTable.action">
        <input type="hidden" name="project.id" value="1">
        <input type="hidden" name="semester.id" value="4384">
        <input type="hidden" name="ids" value="2023000001">
        </form>
        <script>addInput(form, "ids", "2023000001");jQuery("#halfSelect").semesterCalendar({onChange:"",value:"4384"},"searchTable()");</script>
        """
        let courseBody = try courseTableHTML()
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: portalStubHTML,
                          postResponses: [ResponseSpec(status: 200, url: nil, text: courseBody)],
                          framePages: ["/l1": "<iframe src=\"/l2\"></iframe>",
                                       "/l2": scopeHTML])
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        XCTAssertTrue(data.contains("new TaskActivity("))
        XCTAssertEqual(postRequests(ios).count, 1)
    }

    // MARK: - iOS 优势保留: 宽登录指纹 + 密码框检测 — 锁绿

    /// 候选响应 URL 含 /authserver/ (无 /login 路径段) → iOS 宽指纹立即中止;
    /// 安卓窄指纹 (/\login(\?|$)/) 不命中会继续试次候选 — 差异为有意保留。
    func testAuthserverResponseUrlAbortsAsSessionExpired() throws {
        let entryBody = try entryPageHTML()
        let authUrl = "sleepy-classic://jwxt.example.edu.cn/authserver/oauth2/authorize"
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                          postResponses: [ResponseSpec(status: 200, url: authUrl, text: loginPageHTML),
                                          ResponseSpec(status: 200, url: nil, text: try courseTableHTML())])
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertTrue((ios.payload["err"] as? String)?.contains(expiredSessionMessage) == true)
        XCTAssertEqual(postRequests(ios).count, 1)
    }

    /// 候选响应 URL 含 /cas/login (带尾径, 安卓 /\login(\?|$)/ 不命中) → 立即中止。
    func testCasLoginResponseUrlAbortsAsSessionExpired() throws {
        let entryBody = try entryPageHTML()
        let casUrl = "sleepy-classic://jwxt.example.edu.cn/cas/login;jsessionid=abc123"
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                          postResponses: [ResponseSpec(status: 200, url: casUrl, text: loginPageHTML),
                                          ResponseSpec(status: 200, url: nil, text: try courseTableHTML())])
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertTrue((ios.payload["err"] as? String)?.contains(expiredSessionMessage) == true)
        XCTAssertEqual(postRequests(ios).count, 1)
    }

    /// 候选响应 200 但正文是密码框登录页 (无课表) → 密码框检测立即中止。
    func testPasswordBoxResponseAbortsAsSessionExpired() throws {
        let entryBody = try entryPageHTML()
        let ios = try run(JwClassicEamsFetch.js, host: "jwxt.example.edu.cn", bodyHtml: entryBody,
                          postResponses: [ResponseSpec(status: 200, url: nil, text: loginPageHTML),
                                          ResponseSpec(status: 200, url: nil, text: try courseTableHTML())])
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertTrue((ios.payload["err"] as? String)?.contains(expiredSessionMessage) == true)
        XCTAssertEqual(postRequests(ios).count, 1)
    }

    /// 入口动线响应 URL 落到 /login (安卓 loginRe 同判) → 会话过期中止, 零候选 POST。
    func testEntryRedirectToLoginAbortsAsSessionExpired() throws {
        let loginUrl = "sleepy-classic://eamis.nankai.edu.cn.webvpn.nankai.edu.cn/login?next=%2Feams%2Fhome"
        let ios = try run(JwClassicEamsFetch.js, host: "eamis.nankai.edu.cn.webvpn.nankai.edu.cn",
                          bodyHtml: portalStubHTML,
                          entryResponse: ResponseSpec(status: 200, url: loginUrl, text: loginPageHTML))
        XCTAssertEqual(ios.payload["ok"] as? Bool, false)
        XCTAssertTrue((ios.payload["err"] as? String)?.contains(expiredSessionMessage) == true)
        XCTAssertEqual(ios.requests.count, 1)
    }

    // MARK: - 分发闸与生产契约

    /// 生产契约: 桥接拼写出现且仅一次 (scopeJwFetchScript 的替换目标),
    /// payload 键集与现有 handler 兼容 (ok/err/data/periods)。
    /// 分发闸 (enableFetch) 在 View 层, 单测不可达 — 通路走查与影响面见报告。
    func testProductionScriptBridgeContract() throws {
        let js = JwClassicEamsFetch.js
        let target = "window.webkit.messageHandlers.__sleepyBridge"
        XCTAssertEqual(js.components(separatedBy: target).count - 1, 1)
        XCTAssertTrue(js.contains("slice(0,3)"))
        XCTAssertTrue(js.contains("credentials:'same-origin'"))
        XCTAssertTrue(js.contains("courseTableForStd!courseTable.action"))
        XCTAssertTrue(js.contains("courseTableForStd.action"))
    }
}
