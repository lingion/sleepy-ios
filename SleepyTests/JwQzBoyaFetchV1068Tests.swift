import XCTest
import WebKit
@testable import Sleepy

/// QZ_APP (强智移动) + BOYA_PP (博雅) fetch JS 对齐安卓 v1.0.68 回归 (差分红绿)。
/// 模式参照 JwYethanFetchTests: WKWebView + WKURLSchemeHandler 夹具页 + mock fetch
/// + 真生产 JS 注入 + 桥模拟 (window.__sleepyBridge.onWiseduResult → postMessage)。
/// 安卓真相 /tmp/android-v1068-JwWebViewLoginScreen.kt 1787-1866 (QZ_APP) /
/// 1868-1980 (BOYA_PP), 原文提取为资源 oracle (qzboya_*_android_v1068.js),
/// 同夹具同 mock 下断言 iOS payload 与请求序列和安卓逐字段一致。
final class JwQzBoyaFetchV1068Tests: XCTestCase {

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

    /// mock fetch 路由: URL 含 match 子串 → 回 status + 资源文件 JSON 文本
    private struct Route {
        let match: String
        let status: Int
        let file: String
    }

    private func resource(_ name: String, ext: String) throws -> String {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: ext)
            ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "resources"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func jsonResource(_ name: String) throws -> String {
        try resource(name, ext: "json")
    }

    /// 字符串 → JS 字符串字面量 (JSON 编码去外层中括号, 与 scopeJwFetchScript 同法)
    private func jsLiteral(_ raw: String) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: [raw])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8).map { String($0.dropFirst().dropLast()) })
    }

    private func loadOracle(_ name: String) throws -> String {
        try resource(name, ext: "js")
    }

    private func run(_ script: String, scheme: String, host: String,
                     sessionStorageToken: String? = nil, cookieToken: String? = nil,
                     routes: [Route], line: UInt = #line) throws -> Capture {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Bridge result delivered")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Page(), forURLScheme: scheme)
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: scheme + "://" + host + "/"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }

        var routeDefs: [String] = []
        for route in routes {
            let body = try jsonResource(route.file)
            routeDefs.append("{m:\(try jsLiteral(route.match)),s:\(route.status),t:\(try jsLiteral(body))}")
        }
        let tokenLit = sessionStorageToken.map { try? jsLiteral($0) } ?? nil
        let tokenArg = tokenLit ?? "null"
        let cookieArg: String
        let cookieSetup: String
        if let cookieToken {
            cookieArg = try jsLiteral("token=\(cookieToken); path=/")
            cookieSetup = """
                  try {
                    Object.defineProperty(document, 'cookie', {
                      configurable: true,
                      get: function(){ return \(cookieArg); },
                      set: function(v){}
                    });
                  } catch(e) {}
                """
        } else {
            cookieSetup = ""
        }

        let fixture = """
            window.__sleepyRequests = [];
            window.__sleepyRoutes = [\(routeDefs.joined(separator: ","))];
            window.__sleepyBridge = {onWiseduResult:function(json){
              window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});
            }};
            window.fetch = function(url, options){
              options = options || {};
              var u = String(url);
              window.__sleepyRequests.push({url:u, method:(options.method||'GET'), credentials:(options.credentials||''), headers:(options.headers||{})});
              for (let i = 0; i < window.__sleepyRoutes.length; i++) {
                let r = window.__sleepyRoutes[i];
                if (u.indexOf(r.m) >= 0) {
                  let st = r.s;
                  let body = r.t;
                  return Promise.resolve({ok: (st >= 200 && st < 300), status: st,
                    text: function(){ return Promise.resolve(body); },
                    json: function(){ return Promise.resolve(JSON.parse(body)); }});
                }
              }
              throw new Error('Unexpected fixture request: ' + u);
            };
            try { sessionStorage.clear(); } catch(e) {}
            try { if (\(tokenArg) !== null) sessionStorage.setItem('Token', \(tokenArg)); } catch(e) {}
            \(cookieSetup)
            """
        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + script) { _, error in
            XCTAssertNil(error); evaluated.fulfill()
        }
        wait(for: [evaluated, completed], timeout: 10)
        let payload = try XCTUnwrap(probe.payload)
        let readRequests = expectation(description: "Read requests")
        var requests: [[String: Any]]?
        webView.evaluateJavaScript("window.__sleepyRequests") { result, error in
            XCTAssertNil(error); requests = result as? [[String: Any]]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    private func assertMatchesAndroid(_ prod: Capture, _ oracle: Capture,
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(NSDictionary(dictionary: prod.payload), NSDictionary(dictionary: oracle.payload),
                       "payload 与安卓 v1.0.68 不一致", file: file, line: line)
        XCTAssertEqual(NSArray(array: prod.requests), NSArray(array: oracle.requests),
                       "请求序列与安卓 v1.0.68 不一致", file: file, line: line)
    }

    // MARK: - QZ_APP (强智移动)

    private func qzRun(teachingWeek: String, token: String? = "qz-jwt",
                       weeks: [(w: String, file: String, status: Int)],
                       line: UInt = #line) throws -> (prod: Capture, oracle: Capture) {
        var routes: [Route] = [
            Route(match: "serverconfig.json", status: 200, file: "qzboya-qz-serverconfig"),
            Route(match: "teachingWeek", status: 200, file: teachingWeek),
        ]
        for wk in weeks {
            routes.append(Route(match: "curriculum?week=\(wk.w)&", status: wk.status, file: wk.file))
        }
        let oracle = try loadOracle("qzboya_qz_app_fetch_android_v1068")
        let prod = try run(QzAppFetchJs.js, scheme: "sleepy-qz", host: "jwpt.example.edu.cn",
                           sessionStorageToken: token, routes: routes, line: line)
        let oracleCapture = try run(oracle, scheme: "sleepy-qz", host: "jwpt.example.edu.cn",
                                    sessionStorageToken: token, routes: routes, line: line)
        return (prod, oracleCapture)
    }

    private func weeksPayload(_ capture: Capture) throws -> [Any] {
        let data = try XCTUnwrap(capture.payload["data"] as? String)
        let obj = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any])
        return try XCTUnwrap(obj["weeks"] as? [Any])
    }

    func testQzAppWeekListDedupeAndPerWeekFetchMatchesAndroid() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week", weeks: [
            ("16", "qzboya-qz-curriculum-w16", 200),
            ("2", "qzboya-qz-curriculum-w2", 200),
            ("1", "qzboya-qz-curriculum-w1", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.requests.count, 5)  // serverconfig + teachingWeek + 3 周
        for request in prod.requests.dropFirst(2) {
            XCTAssertEqual((request["headers"] as? [String: Any])?["token"] as? String, "qz-jwt")
        }
        XCTAssertEqual(try weeksPayload(prod).count, 3)
        let data = try XCTUnwrap(prod.payload["data"] as? String)
        let courses = try JwQzAppParser(data).generateCourseList()
        XCTAssertEqual(courses.count, 3)
        // 仅出现在第 16 周的课必须活着 — 只抓当前周会整门丢 (2026-09-11 学校反馈实锤)
        XCTAssertTrue(courses.contains { $0.name == "体育四" && $0.startWeek == 16 && $0.endWeek == 16 })
    }

    func testQzAppInvalidWeekEntryFailsLikeAndroid() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week-invalid", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "教学周列表格式异常")
        XCTAssertEqual(prod.requests.count, 2)  // 不发任何 curriculum 请求
    }

    func testQzAppEmptyWeekListFailsWithoutFabricatingWeekOne() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week-empty", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "未取得完整教学周列表，请进入本学期课表后重试")
        XCTAssertEqual(prod.requests.count, 2)
        XCTAssertFalse(prod.requests.contains { ($0["url"] as? String)?.contains("curriculum") == true })
    }

    func testQzAppBadWeekStructureFailsLikeAndroid() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week-two", weeks: [
            ("1", "qzboya-qz-curriculum-w1", 200),
            ("2", "qzboya-qz-curriculum-bad", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "第2周课表结构异常，请重试")
    }

    func testQzAppBusinessCode500FailsLikeAndroid() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week-single", weeks: [
            ("1", "qzboya-qz-curriculum-code500", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "课表接口返回异常")
    }

    func testQzAppHttp401AbortsLikeAndroid() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week-single", weeks: [
            ("1", "qzboya-qz-curriculum-401", 401)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "登录已过期: 请重新登录后再点导入")
    }

    func testQzAppMissingTokenFailsBeforeAnyRequest() throws {
        let (prod, oracle) = try qzRun(teachingWeek: "qzboya-qz-teaching-week-single", token: nil, weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "未取到登录令牌: 请先登录移动教务后再点导入")
        XCTAssertEqual(prod.requests.count, 0)
    }

    // MARK: - BOYA_PP (博雅研究生平台)

    private func boyaRun(currentUserStatus: Int = 200,
                         currentUserFile: String = "qzboya-boya-current-user",
                         termFile: String, settingFile: String = "qzboya-boya-class-setting",
                         cookieToken: String? = "boya-jwt", host: String = "yjsxt.ysu.edu.cn",
                         weeks: [(w: Int, file: String, status: Int)],
                         line: UInt = #line) throws -> (prod: Capture, oracle: Capture) {
        var routes: [Route] = [
            Route(match: "login/currentUser", status: currentUserStatus, file: currentUserFile),
            Route(match: "microForm/term", status: 200, file: termFile),
            Route(match: "class/setting/current", status: 200, file: settingFile),
        ]
        for wk in weeks {
            routes.append(Route(match: "whichWeek=\(wk.w)&", status: wk.status, file: wk.file))
        }
        let oracle = try loadOracle("qzboya_boya_pp_fetch_android_v1068")
        let prod = try run(BoyaPpFetchJs.js, scheme: "sleepy-boya", host: host,
                           cookieToken: cookieToken, routes: routes, line: line)
        let oracleCapture = try run(oracle, scheme: "sleepy-boya", host: host,
                                    cookieToken: cookieToken, routes: routes, line: line)
        return (prod, oracleCapture)
    }

    func testBoyaPpWeekEndCountFetchMatchesAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list", weeks: [
            (1, "qzboya-boya-byweek-1", 200),
            (2, "qzboya-boya-byweek-2", 200),
            (3, "qzboya-boya-byweek-3", 200),
            (4, "qzboya-boya-byweek-4", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.requests.count, 7)  // currentUser + term + setting + 4 周
        XCTAssertEqual(prod.payload["startDate"] as? String, "2026-09-07")
        let periods = try XCTUnwrap(prod.payload["periods"] as? [[String: Any]])
        XCTAssertEqual((periods.first?["start"] as? String), "07:30")  // 夹具乱序回传, 锁 node 排序
        let data = try XCTUnwrap(prod.payload["data"] as? String)
        let rowsObj = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any])
        XCTAssertEqual((rowsObj["rows"] as? [Any])?.count, 4)
        let courses = try JwBoyaPpParser(data).generateCourseList()
        XCTAssertEqual(courses.count, 3)  // 线代两节合并 + 大学英语 + 学术英语
        XCTAssertTrue(courses.contains { $0.name == "学术英语" && $0.startWeek == 4 && $0.endWeek == 4 })
    }

    func testBoyaPpInclusiveEndDateComputesMaxWeekLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list-dated", weeks: [
            (1, "qzboya-boya-byweek-1", 200),
            (2, "qzboya-boya-byweek-2", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.requests.count, 5)  // currentUser + term + setting + 2 周 (期末日含端点)
        XCTAssertEqual(prod.payload["startDate"] as? String, "2026-09-01")
    }

    func testBoyaPpNonNumericWeekEndFailsLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list-bad-weekend", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "学期周数格式异常")
        XCTAssertEqual(prod.requests.count, 2)  // 周数校验先于 setting/逐周请求
    }

    func testBoyaPpOutOfRangeWeekEndFailsLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list-bad-weekend-range", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "学期周数格式异常")
        XCTAssertEqual(prod.requests.count, 2)
    }

    func testBoyaPpPerWeekHttpFailureAbortsLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list", weeks: [
            (1, "qzboya-boya-byweek-1", 200),
            (2, "qzboya-boya-byweek-2", 500),
            (3, "qzboya-boya-byweek-3", 200),
            (4, "qzboya-boya-byweek-4", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["ok"] as? Bool, false)
        XCTAssertEqual(prod.payload["err"] as? String, "接口请求失败 HTTP 500")
        XCTAssertEqual(prod.requests.count, 7)
    }

    func testBoyaPpPerWeekStructureViolationAbortsLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list", weeks: [
            (1, "qzboya-boya-byweek-1", 200),
            (2, "qzboya-boya-byweek-bad", 200),
            (3, "qzboya-boya-byweek-3", 200),
            (4, "qzboya-boya-byweek-4", 200)])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "逐周课表结构异常，请重试")
    }

    func testBoyaPpBusiness401StopsAsLoginExpiryLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(currentUserFile: "qzboya-boya-401",
                                         termFile: "qzboya-boya-401", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "登录态已失效，请重新登录研究生平台后再点导入")
        XCTAssertEqual(prod.requests.count, 1)
    }

    func testBoyaPpNonArrayTermListFailsLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list-notarray", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "学期列表结构异常")
        XCTAssertEqual(prod.requests.count, 2)
    }

    func testBoyaPpDuplicateCurrentTermConflictFailsLikeAndroid() throws {
        let (prod, oracle) = try boyaRun(currentUserStatus: 500,
                                         currentUserFile: "qzboya-boya-byweek-bad",
                                         termFile: "qzboya-boya-term-list-conflict", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "学期选择存在冲突，请重新进入本学期课表")
        XCTAssertEqual(prod.requests.count, 2)
    }

    func testBoyaPpOffPlatformDomainGateMatchesAndroid() throws {
        let (prod, oracle) = try boyaRun(termFile: "qzboya-boya-term-list", host: "cer.ysu.edu.cn", weeks: [])
        assertMatchesAndroid(prod, oracle)
        XCTAssertEqual(prod.payload["err"] as? String, "请先完成统一身份认证登录并进入研究生平台后再点导入")
        XCTAssertEqual(prod.requests.count, 0)
    }
}
