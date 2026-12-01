import XCTest
import WebKit
@testable import Sleepy

/// ZF_NEW (新版正方) v1.0.68 对齐回归 — 红绿测试。
///
/// 安卓真相: /tmp/android-v1068-JwZfNewFetchJs.kt (247 行, 线上 tag 拉取),
/// 运行时形态字节级备份在 SleepyTests/resources/zf_new_fetch_android_v1068.js。
/// 锁定两件 iOS 缺失行为 (findings.md 第 1 条):
///   1) 被动捕获主路径 — jwgl.qdc.edu.cn 校验机制拒绝重放 fetch, 只复用页面已验证 XHR;
///   2) captureRecordedTimetable 记录复用兜底 — 三个消费点读 window.__sleepyDiagNetworkRecords。
/// 模式参照 JwYethanFetchTests: WKWebView + WKURLSchemeHandler 夹具页 + mock fetch +
/// 真生产 JS 注入 (iOS 侧走真实 scopeJwFetchScript 包裹, captureId 注入)。
final class JwZfNewFetchV1068Tests: XCTestCase {
    private let captureId = "zf-v1068"

    private struct Capture {
        let payload: [String: Any]
        let requests: [[String: Any]]
    }

    private struct FixtureLoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// 常量骨架页: 所有请求(含 POST)统一返回, DOM 由各场景 setup JS 注入。
    private final class Page: NSObject, WKURLSchemeHandler {
        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            let bytes = Data("<!doctype html><html><head><meta charset=\"utf-8\"></head><body></body></html>".utf8)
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

    // MARK: - Resources

    private func resource(_ name: String, ext: String) throws -> String {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: ext)
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "resources"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func jsonLiteralString(_ value: String) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: [value])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    private func jsonLiteralObject(_ value: Any) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: value)
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    // MARK: - Shared fixture data

    private var kbListSource: String { try! resource("zf_new_kblist.sample", ext: "json") }
    private var rejectHTML: String { try! resource("zf_new_reject_html.sample", ext: "html") }
    private var androidScript: String { try! resource("zf_new_fetch_android_v1068", ext: "js") }

    /// 与安卓运行时 DIAGNOSTIC_NETWORK_INSTALL_JS 记录同构的已验证 XHR 记录。
    private func verifiedRecord(url: String = "/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151",
                                requestBody: String = "xnm=2025&xqm=3&kzlx=ck&xsdm=&kclbdm=&kclxdm=",
                                frame: String = "top",
                                status: Int = 200,
                                responseBody: String) -> [String: Any] {
        return ["source": "xhr", "url": url, "finalUrl": url, "method": "POST",
                "requestBody": requestBody,
                "requestHeaders": ["Content-Type": "application/x-www-form-urlencoded;charset=UTF-8"],
                "status": status, "responseHeaders": "", "frame": frame,
                "responseBody": responseBody]
    }

    private let qdcTermFieldsHTML = "<input id=\"xnm\" value=\"2025\"><input id=\"xqm\" value=\"3\">"

    // MARK: - Harness

    private enum PostBehavior {
        case body(status: Int, text: String)
        case rejects
    }

    private func run(hostname: String,
                     pathAndQuery: String,
                     domHTML: String = "",
                     records: [[String: Any]] = [],
                     post: PostBehavior,
                     useAndroidScript: Bool = false) throws -> Capture {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Page(), forURLScheme: "sleepy-zf-test")
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: "sleepy-zf-test://\(hostname)\(pathAndQuery)"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }

        let bodyLiteral = try jsonLiteralString(domHTML)
        let recordsLiteral = try jsonLiteralObject(records)
        let postConfig: String
        switch post {
        case .body(let status, let text):
            let textLiteral = try jsonLiteralString(text)
            postConfig = "var __postStatus = \(status); var __postBody = \(textLiteral)[0];"
        case .rejects:
            postConfig = "var __postStatus = null;"
        }

        // 夹具: 桥接模拟 (安卓 __sleepyBridge 语义经 messageHandlers 传输) + 诊断记录预置 + mock fetch。
        let fixture = """
        document.body.innerHTML = \(bodyLiteral);
        window.__sleepyBridge = {onWiseduResult:function(json){
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});
        }};
        window.__sleepyDiagNetworkRecords = \(recordsLiteral);
        window.__zfRequests = [];
        \(postConfig)
        window.fetch = function(url, options) {
          options = options || {};
          window.__zfRequests.push({
            url: String(url),
            method: String((options && options.method) || 'GET').toUpperCase(),
            credentials: options.credentials || '',
            headers: options.headers || {},
            body: (options && options.body != null) ? String(options.body) : ''
          });
          var isPost = String((options && options.method) || 'GET').toUpperCase() === 'POST';
          if (!isPost) { return Promise.reject(new Error('Unexpected fixture request: ' + url)); }
          if (__postStatus === null) { return Promise.reject(new Error('replay rejected by server validation')); }
          return Promise.resolve({ok: __postStatus >= 200 && __postStatus < 300, status: __postStatus,
            text: function(){ return Promise.resolve(__postBody); }});
        };
        """

        let script: String
        if useAndroidScript {
            // 安卓脚本调用 window.__sleepyBridge.onWiseduResult, 夹具桥接负责传输。
            script = androidScript
        } else {
            // iOS 生产注入路径: scopeJwFetchScript 包裹 (captureId 注入), 与
            // JwWebViewLoginScreen.evaluateFetchWithTimeout 同构。
            script = scopeJwFetchScript(JwZfNewFetchJs.js, captureId: captureId)
        }

        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + script) { _, error in XCTAssertNil(error); evaluated.fulfill() }
        wait(for: [evaluated, completed], timeout: 10)

        let payload = try XCTUnwrap(probe.payload, "脚本未回传 bridge 结果")
        let readRequests = expectation(description: "Read fetch attempts")
        var requests: [[String: Any]]?
        webView.evaluateJavaScript("window.__zfRequests") { result, error in
            XCTAssertNil(error); requests = result as? [[String: Any]]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    private func runPair(hostname: String,
                         pathAndQuery: String,
                         domHTML: String = "",
                         records: [[String: Any]] = [],
                         post: PostBehavior) throws -> (ios: Capture, android: Capture) {
        let ios = try run(hostname: hostname, pathAndQuery: pathAndQuery, domHTML: domHTML,
                          records: records, post: post)
        let android = try run(hostname: hostname, pathAndQuery: pathAndQuery, domHTML: domHTML,
                              records: records, post: post, useAndroidScript: true)
        return (ios, android)
    }

    private func assertParity(_ pair: (ios: Capture, android: Capture)) throws {
        var iosPayload = pair.ios.payload
        // 良性差异: scopeJwFetchScript 给 iOS payload 注入 captureId, 安卓 payload 无此键。
        iosPayload.removeValue(forKey: "captureId")
        XCTAssertEqual(NSDictionary(dictionary: iosPayload),
                       NSDictionary(dictionary: pair.android.payload),
                       "iOS payload 与安卓 v1.0.68 回传不一致")
        XCTAssertEqual(NSArray(array: pair.ios.requests),
                       NSArray(array: pair.android.requests),
                       "iOS 发出的请求与安卓不一致")
    }

    private func kbListCount(of payload: [String: Any]) throws -> Int {
        let data = try XCTUnwrap(payload["data"] as? String, "ok payload 缺 data 字符串")
        let obj = try XCTUnwrap((try? JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any],
                                "data 不是 JSON 对象")
        let kbList = try XCTUnwrap(obj["kbList"] as? [Any], "data.kbList 缺失")
        return kbList.count
    }

    // MARK: - 1) 被动捕获主路径 (jwgl.qdc.edu.cn)

    /// qdc 校验机制拒绝重放: 正确行为 = 零次 fetch, 复用页面已验证 XHR 记录。
    /// 旧 iOS (v1.0.60) 会重发 fetch 被拒后报误导性 SESSION_EXPIRED — 红转绿。
    func testQdcPassiveCaptureReusesVerifiedRecordWithoutRefetch() throws {
        let pair = try runPair(hostname: "jwgl.qdc.edu.cn",
                               pathAndQuery: "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151",
                               domHTML: qdcTermFieldsHTML,
                               records: [verifiedRecord(responseBody: kbListSource)],
                               post: .body(status: 200, text: rejectHTML))
        try assertParity(pair)
        let payload = pair.ios.payload
        XCTAssertEqual(payload["ok"] as? Bool, true)
        XCTAssertEqual(payload["format"] as? String, "zf_new")
        XCTAssertEqual(payload["captureId"] as? String, captureId)
        XCTAssertEqual(payload["xnm"] as? String, "2025")
        XCTAssertEqual(payload["xqm"] as? String, "3")
        XCTAssertEqual(payload["emptySemester"] as? Bool, false)
        XCTAssertEqual(try kbListCount(of: payload), 2)
        XCTAssertEqual(pair.ios.requests.count, 0, "被动捕获不允许重发任何 fetch")
    }

    /// qdc 无记录可复用 → NOT_ON_TIMETABLE + 页面操作指引, 且不发任何请求。
    /// 旧 iOS 重发 fetch → SESSION_EXPIRED — 红转绿。
    func testQdcPassiveCaptureWithoutRecordsGuidesAndDoesNotRefetch() throws {
        let pair = try runPair(hostname: "jwgl.qdc.edu.cn",
                               pathAndQuery: "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151",
                               domHTML: qdcTermFieldsHTML,
                               records: [],
                               post: .body(status: 200, text: rejectHTML))
        try assertParity(pair)
        let payload = pair.ios.payload
        XCTAssertEqual(payload["ok"] as? Bool, false)
        XCTAssertEqual(payload["kind"] as? String, "NOT_ON_TIMETABLE")
        XCTAssertTrue(((payload["err"] as? String)?.contains("请在学生课表页点击查询")) == true)
        XCTAssertEqual(pair.ios.requests.count, 0)
    }

    /// 记录匹配前必须先从页面 (#xnm/#xqm) 拿到学期, 页面没有 → NOT_ON_TIMETABLE。
    func testQdcPassiveCaptureRequiresTermFieldsFromPage() throws {
        let capture = try run(hostname: "jwgl.qdc.edu.cn",
                              pathAndQuery: "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151",
                              domHTML: "<p>学期控件缺失</p>",
                              records: [verifiedRecord(responseBody: kbListSource)],
                              post: .body(status: 200, text: rejectHTML))
        XCTAssertEqual(capture.payload["ok"] as? Bool, false)
        XCTAssertEqual(capture.payload["kind"] as? String, "NOT_ON_TIMETABLE")
        XCTAssertEqual(capture.requests.count, 0)
    }

    /// kzlx != ck 的记录是别的操作 (控制类型), 不得复用。
    func testRecordWithKzlxNotCkIsSkipped() throws {
        let capture = try run(hostname: "jwgl.qdc.edu.cn",
                              pathAndQuery: "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151",
                              domHTML: qdcTermFieldsHTML,
                              records: [verifiedRecord(requestBody: "xnm=2025&xqm=3&kzlx=jk&xsdm=&kclbdm=&kclxdm=",
                                                       responseBody: kbListSource)],
                              post: .body(status: 200, text: rejectHTML))
        XCTAssertEqual(capture.payload["ok"] as? Bool, false)
        XCTAssertEqual(capture.payload["kind"] as? String, "NOT_ON_TIMETABLE")
        XCTAssertEqual(capture.requests.count, 0)
    }

    /// 安卓语义: 从新到旧扫, 第一条参数匹配的记录 status != 200 → 直接 return null
    /// (不继续翻更旧的记录 — 只信页面验证过的响应)。
    func testNewestMatchingRecordWithNon200StatusBlocksReuse() throws {
        let capture = try run(hostname: "jwgl.qdc.edu.cn",
                              pathAndQuery: "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151",
                              domHTML: qdcTermFieldsHTML,
                              records: [
                                verifiedRecord(responseBody: kbListSource),
                                verifiedRecord(status: 500, responseBody: rejectHTML)
                              ],
                              post: .body(status: 200, text: rejectHTML))
        XCTAssertEqual(capture.payload["ok"] as? Bool, false)
        XCTAssertEqual(capture.payload["kind"] as? String, "NOT_ON_TIMETABLE")
        XCTAssertEqual(capture.requests.count, 0)
    }

    /// top 帧无记录时下探 frame 帧记录。
    func testFrameRecordUsedWhenNoTopRecord() throws {
        let capture = try run(hostname: "jwgl.qdc.edu.cn",
                              pathAndQuery: "/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151",
                              domHTML: qdcTermFieldsHTML,
                              records: [verifiedRecord(frame: "frame", responseBody: kbListSource)],
                              post: .body(status: 200, text: rejectHTML))
        XCTAssertEqual(capture.payload["ok"] as? Bool, true)
        XCTAssertEqual(try kbListCount(of: capture.payload), 2)
        XCTAssertEqual(capture.requests.count, 0)
    }

    // MARK: - 2) captureRecordedTimetable 记录复用兜底 (非 qdc 主路径三个消费点)

    /// 消费点 b: 主 POST 响应非 JSON (网关改写/校验拒绝) → 复用记录, 不再报误导性
    /// SESSION_EXPIRED。主 POST 仍然发生 (requests == 1), 与安卓一致。
    func testParseFailureFallsBackToRecordedResponse() throws {
        let pair = try runPair(hostname: "jw.demo.edu.cn",
                               pathAndQuery: "/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151&xnm=2025&xqm=3",
                               records: [verifiedRecord(responseBody: kbListSource)],
                               post: .body(status: 200, text: rejectHTML))
        try assertParity(pair)
        let payload = pair.ios.payload
        XCTAssertEqual(payload["ok"] as? Bool, true)
        XCTAssertEqual(payload["emptySemester"] as? Bool, false)
        XCTAssertEqual(try kbListCount(of: payload), 2)
        XCTAssertEqual(pair.ios.requests.count, 1)
        XCTAssertEqual(pair.ios.requests.first?["method"] as? String, "POST")
    }

    /// 消费点 c: 主 POST 响应是合法 JSON 但没有 kbList → 复用记录而非误报空学期。
    func testMissingKbListFallsBackToRecordedResponse() throws {
        let pair = try runPair(hostname: "jw.demo.edu.cn",
                               pathAndQuery: "/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151&xnm=2025&xqm=3",
                               records: [verifiedRecord(responseBody: kbListSource)],
                               post: .body(status: 200, text: "{\"success\":true,\"msg\":\"ok\"}"))
        try assertParity(pair)
        let payload = pair.ios.payload
        XCTAssertEqual(payload["ok"] as? Bool, true)
        XCTAssertEqual(payload["emptySemester"] as? Bool, false)
        XCTAssertEqual(try kbListCount(of: payload), 2)
    }

    // MARK: - 3) 主路径既有行为回归 (旧 iOS 已满足, 锁定不回退)

    /// 正常 fetch 路径 (无记录可复用): 请求形状与回传 payload 与安卓一致。
    func testNormalFetchPathUnchanged() throws {
        let pair = try runPair(hostname: "jw.demo.edu.cn",
                               pathAndQuery: "/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151&xnm=2025&xqm=3",
                               records: [],
                               post: .body(status: 200, text: kbListSource))
        try assertParity(pair)
        let payload = pair.ios.payload
        XCTAssertEqual(payload["ok"] as? Bool, true)
        XCTAssertEqual(payload["xnm"] as? String, "2025")
        XCTAssertEqual(payload["xqm"] as? String, "3")
        XCTAssertEqual(payload["emptySemester"] as? Bool, false)
        XCTAssertEqual(try kbListCount(of: payload), 2)
        XCTAssertEqual(pair.ios.requests.count, 1)
        let request = try XCTUnwrap(pair.ios.requests.first)
        XCTAssertEqual(request["method"] as? String, "POST")
        XCTAssertEqual(request["body"] as? String, "xnm=2025&xqm=3&kzlx=ck&xsdm=&kclbdm=&kclxdm=")
        let headers = try XCTUnwrap(request["headers"] as? [String: Any])
        XCTAssertEqual(headers["X-Requested-With"] as? String, "XMLHttpRequest")
        XCTAssertEqual(headers["Content-Type"] as? String, "application/x-www-form-urlencoded;charset=UTF-8")
        XCTAssertEqual((request["url"] as? String)?.contains("/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151"), true)
    }

    /// 主 POST 返回空 kbList → emptySemester=true, 不走记录兜底路径的文案分支。
    func testEmptySemesterKbListUnchanged() throws {
        let capture = try run(hostname: "jw.demo.edu.cn",
                              pathAndQuery: "/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151&xnm=2025&xqm=3",
                              records: [],
                              post: .body(status: 200, text: "{\"kbList\":[]}"))
        XCTAssertEqual(capture.payload["ok"] as? Bool, true)
        XCTAssertEqual(capture.payload["emptySemester"] as? Bool, true)
        XCTAssertEqual(try kbListCount(of: capture.payload), 0)
    }

    /// 登录页嗅探 (login_slogin+csrftoken+密码框) 优先于记录兜底 — 安卓 v1.0.68
    /// 在 looksLikeLogin 分支直接 fail 不查记录, 双端一致。
    func testLoginSniffStillFailsFastWithoutFallback() throws {
        let loginPage = "<html><body><form action=\"login_slogin\">"
            + "<input type=\"hidden\" name=\"csrftoken\" value=\"abc\">"
            + "<input type=\"password\" name=\"mm\">请输入密码</form></body></html>"
        let pair = try runPair(hostname: "jw.demo.edu.cn",
                               pathAndQuery: "/jwglxt/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151&xnm=2025&xqm=3",
                               records: [verifiedRecord(responseBody: kbListSource)],
                               post: .body(status: 200, text: loginPage))
        try assertParity(pair)
        let payload = pair.ios.payload
        XCTAssertEqual(payload["ok"] as? Bool, false)
        XCTAssertEqual(payload["kind"] as? String, "SESSION_EXPIRED")
        XCTAssertEqual(pair.ios.requests.count, 1)
    }

    // MARK: - 4) 跨语言 invariant (SOP 铁律 3)

    /// 安卓 Kotlin raw string 的正则在 JS 运行时形态逐字符相等 (6 条),
    /// 纯字符串断言, 防移植转义走样。
    func testRegexLiteralsMatchAndroidRuntimeForms() throws {
        let literals = [
            "/\\/http\\/[0-9a-f]{4,8}\\//",
            "/<option\\b([^>]*)>([^<]*)<\\/option>/gi",
            "/\\bvalue=[\"']([^\"']*)[\"']/i",
            "/\\bselected(?:\\s*=\\s*[\"'][^\"']*[\"'])?/i",
            "/<select[^>]*id=[\"']xnm[\"'][^>]*>([\\s\\S]*?)<\\/select>/i",
            "/<select[^>]*id=[\"']xqm[\"'][^>]*>([\\s\\S]*?)<\\/select>/i"
        ]
        for literal in literals {
            XCTAssertTrue(androidScript.contains(literal), "安卓基准脚本缺正则 \(literal)")
            XCTAssertTrue(JwZfNewFetchJs.js.contains(literal), "iOS 脚本缺正则 \(literal)")
        }
    }

    /// v1.0.68 新增接线在 iOS 脚本里存在: 诊断记录消费、被动捕获主机表、端点后缀。
    func testDiagnosticRecordConsumptionWiringPresent() throws {
        XCTAssertTrue(JwZfNewFetchJs.js.contains("__sleepyDiagNetworkRecords"))
        XCTAssertTrue(JwZfNewFetchJs.js.contains("PASSIVE_CAPTURE_HOSTS"))
        XCTAssertTrue(JwZfNewFetchJs.js.contains("jwgl.qdc.edu.cn"))
        XCTAssertTrue(JwZfNewFetchJs.js.contains("captureRecordedTimetable"))
        XCTAssertTrue(JwZfNewFetchJs.js.contains("KB_ENDPOINT_SUFFIX"))
        XCTAssertTrue(JwZfNewFetchJs.js.contains("/kbcx/xskbcx_cxXsgrkb.html"))
    }
}
