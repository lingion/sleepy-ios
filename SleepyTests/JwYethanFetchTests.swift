import XCTest
import WebKit
@testable import Sleepy

final class JwYethanFetchTests: XCTestCase {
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

    private func run(_ script: String, schedule: String, config: String,
                     cookieToken: String?, localStorageToken: String?,
                     html: String = "", status: Int = 200) throws -> Capture {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Page(), forURLScheme: "sleepy-yethan")
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: "sleepy-yethan://yhxt.swjtu.edu.cn/"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }
        let scheduleLiteral = try jsonLiteral(schedule)
        let configLiteral = try jsonLiteral(config)
        let cookieLiteral = cookieToken.map { "\"" + $0 + "\"" } ?? "null"
        let storageLiteral = localStorageToken.map { "\"" + $0 + "\"" } ?? "null"
        let bodyLiteral = try jsonLiteralString(html)
        let fixture = """
        document.body.innerHTML = \(bodyLiteral);
        Object.defineProperty(document, 'cookie', {
          configurable: true,
          get: function(){ return \(cookieLiteral) === null ? '' : 'ytoken=' + \(cookieLiteral); },
          set: function(v){}
        });
        try {
          if (\(storageLiteral) !== null) localStorage.setItem('ytoken', \(storageLiteral));
          else localStorage.removeItem('ytoken');
        } catch (e) {}
        window.__yethanRequests = [];
        window.__sleepyBridge = {onWiseduResult:function(json){
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});
        }};
        window.fetch = function(url, options) {
          options = options || {};
          window.__yethanRequests.push({url:String(url), method:options.method || 'GET', credentials:options.credentials || '', headers:options.headers || {}});
          var body;
          if (String(url).indexOf('student-course-schedule') >= 0) body = \(scheduleLiteral)[0];
          else if (String(url).indexOf('common-config') >= 0) body = \(configLiteral)[0];
          else return Promise.reject(new Error('Unexpected fixture request: ' + url));
          return Promise.resolve({ok: \(status >= 200 && status < 300 ? "true" : "false"), status: \(status), text:function(){return Promise.resolve(body);}});
        };
        """
        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + script) { _, error in XCTAssertNil(error); evaluated.fulfill() }
        wait(for: [evaluated, completed], timeout: 10)
        let payload = try XCTUnwrap(probe.payload)
        let readRequests = expectation(description: "Read requests")
        var requests: [[String: Any]]?
        webView.evaluateJavaScript("window.__yethanRequests") { result, error in
            XCTAssertNil(error); requests = result as? [[String: Any]]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    private let androidScript: String = "// Exact Android v1.0.67 YETHAN_FETCH_JS (tag d0567a260)." + "\n" + "// Android bridge spelling is preserved; the test harness supplies its transport." + "\n" + "" + "\n" + "(function(){" + "\n" + "  try {" + "\n" + "    if (location.hostname !== 'yhxt.swjtu.edu.cn') {" + "\n" + "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录西南交通大学逐专平台后再点导入'}));" + "\n" + "      return;" + "\n" + "    }" + "\n" + "    // ytoken 取法（2026-10-08 诊断包实锤）：逐专平台的 JWT 只存在 **Cookie**，" + "\n" + "    // localStorage 里根本没有（storage.json 全空；同刻平台自身请求带有效 JWT" + "\n" + "    // 但无任何 JS 干预 → 只能是 Cookie 自动携带）。旧实现只读 localStorage，" + "\n" + "    // 取到空串后误判\"未登录\"提前 return，课表请求从未发出。" + "\n" + "    // 顺序：cookie → localStorage 兜底（兼容未来平台改存储方式）。" + "\n" + "    // 若 ytoken 为 HttpOnly，两者都读不到 → 不发 ytoken 头，靠 credentials:'include'" + "\n" + "    // 自动携带 Cookie（该路径已被平台自身请求证明可行）。因此**不因取不到 token 就" + "\n" + "    // 提前 return**，而是照常发请求，用接口返回码判定登录态（比猜存储位置可靠）。" + "\n" + "    var token = '';" + "\n" + "    try {" + "\n" + "      var cm = document.cookie.match(/(?:^|;\\s*)ytoken=([^;]+)/);" + "\n" + "      if (cm) token = decodeURIComponent(cm[1]);" + "\n" + "    } catch(e) {}" + "\n" + "    if (!token) {" + "\n" + "      try { token = localStorage.getItem('ytoken') || ''; } catch(e) {}" + "\n" + "    }" + "\n" + "    // token 有值才发 ytoken 头；无值仅靠 Cookie，同样能通过鉴权" + "\n" + "    var headers = {Accept:'application/json'};" + "\n" + "    if (token) headers['ytoken'] = token;" + "\n" + "" + "\n" + "    /** 登录页文案提示（仅在确认未登录时使用） */" + "\n" + "    var loginHint = function() {" + "\n" + "      var pageHint = '';" + "\n" + "      try {" + "\n" + "        var lower = (document.body ? document.body.innerText : '') || '';" + "\n" + "        if (lower.indexOf('使用微信扫一扫登录') >= 0 || lower.indexOf('微信登录') >= 0) {" + "\n" + "          pageHint = '当前停在微信扫码登录页：请用微信扫码并确认，或点「微信登录」旁的切换按钮改用账号密码登录，登录完成后再点导入';" + "\n" + "        } else if (document.querySelector('input[type=\"password\"]')) {" + "\n" + "          pageHint = '当前停在账号密码登录页：请输入学号密码和验证码完成登录，登录完成后再点导入';" + "\n" + "        }" + "\n" + "      } catch(e2) {}" + "\n" + "      return pageHint || '未取到登录凭据，请先登录逐专平台后再点导入';" + "\n" + "    };" + "\n" + "" + "\n" + "    var get = function(path) {" + "\n" + "      return fetch(path, {method:'GET', credentials:'include', headers:headers}).then(function(r) {" + "\n" + "        return r.text().then(function(txt) {" + "\n" + "          if (!r.ok) throw new Error('HTTP ' + r.status);" + "\n" + "          return txt;" + "\n" + "        });" + "\n" + "      });" + "\n" + "    };" + "\n" + "    Promise.all([" + "\n" + "      get('/yethan/common/course-schedule/student-course-schedule')," + "\n" + "      get('/yethan/common-config')" + "\n" + "    ]).then(function(values){" + "\n" + "      var schedule = JSON.parse(values[0]);" + "\n" + "      var config = JSON.parse(values[1]);" + "\n" + "      if (!schedule || (schedule.code !== '00000' && schedule.code !== 0)) {" + "\n" + "        var code = schedule && schedule.code ? String(schedule.code) : 'unknown';" + "\n" + "        // 失效码 401/A0230/A0422 → 登录态过期；无 code → 多半是未登录（接口返回登录页）" + "\n" + "        if (code === '401' || code === 'A0230' || code === 'A0422') {" + "\n" + "          throw new Error('登录态已过期（' + code + '），请刷新重登后再点导入');" + "\n" + "        }" + "\n" + "        if (code === 'unknown') {" + "\n" + "          throw new Error(loginHint());" + "\n" + "        }" + "\n" + "        throw new Error('课表接口返回 ' + code + '（登录态可能已过期，请刷新重登）');" + "\n" + "      }" + "\n" + "      // config 业务码回传（2026-10-08 实测：该平台失败用 HTTP 200 + 业务 401 包裹，" + "\n" + "      // 只查 schedule.code 会静默放行 config 失败 → 节次时间静默缺失）。" + "\n" + "      // config 失败不阻断导入（课表已到手），回传码供 Kotlin 端提示\"手填节次\"。" + "\n" + "      var configCode = '';" + "\n" + "      try { configCode = config && config.code != null ? String(config.code) : ''; } catch(e3) {}" + "\n" + "      window.__sleepyBridge.onWiseduResult(JSON.stringify({" + "\n" + "        ok:true," + "\n" + "        data:values[0]," + "\n" + "        yethanConfig:config," + "\n" + "        yethanConfigCode:configCode" + "\n" + "      }));" + "\n" + "    }).catch(function(e){" + "\n" + "      window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));" + "\n" + "    });" + "\n" + "  } catch(err) {" + "\n" + "    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));" + "\n" + "  }" + "\n" + "})();" + "\n" + ""

    func testIOSCookieOnlyTokenFetchesScheduleAndConfigLikeAndroid() throws {
        let ios = try run(YethanFetchJs.js, schedule: "yethan-schedule-live-20261008", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        let android = try run(androidScript, schedule: "yethan-schedule-live-20261008", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        XCTAssertEqual(NSDictionary(dictionary: ios.payload), NSDictionary(dictionary: android.payload))
        XCTAssertEqual(NSArray(array: ios.requests), NSArray(array: android.requests))
        XCTAssertEqual(ios.requests.count, 2)
        XCTAssertEqual((ios.requests.first?["headers"] as? [String: Any])?["ytoken"] as? String, "cookie-jwt")
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        XCTAssertEqual(try JwYethanParser(data).generateCourseList().count, 98)
    }

    func testIOSNoTokenStillFetchesScheduleUsingCookieCredentials() throws {
        let ios = try run(YethanFetchJs.js, schedule: "yethan-schedule-live-20261008", config: "yethan-config-empty", cookieToken: nil, localStorageToken: nil)
        let android = try run(androidScript, schedule: "yethan-schedule-live-20261008", config: "yethan-config-empty", cookieToken: nil, localStorageToken: nil)
        XCTAssertEqual(NSDictionary(dictionary: ios.payload), NSDictionary(dictionary: android.payload))
        XCTAssertEqual(NSArray(array: ios.requests), NSArray(array: android.requests))
        XCTAssertEqual(ios.requests.count, 2)
        XCTAssertNil((ios.requests.first?["headers"] as? [String: Any])?["ytoken"])
    }

    func testIOSExpiredCodeAndLoginPageUseAndroidDiagnostics() throws {
        let expired = try run(YethanFetchJs.js, schedule: "yethan-schedule-expired", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        XCTAssertEqual(expired.payload["ok"] as? Bool, false)
        XCTAssertTrue(((expired.payload["err"] as? String)?.contains("A0230")) == true)
        let login = try run(YethanFetchJs.js, schedule: "yethan-schedule-login-page", config: "yethan-config-empty", cookieToken: nil, localStorageToken: nil, html: "使用微信扫一扫登录")
        XCTAssertEqual(login.payload["ok"] as? Bool, false)
        XCTAssertTrue(((login.payload["err"] as? String)?.contains("微信扫码登录页")) == true)
    }

    func testIOSReturnsConfigBusinessCodeForDiagnostics() throws {
        let capture = try run(YethanFetchJs.js, schedule: "yethan-schedule-live-20261008", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        XCTAssertEqual(capture.payload["yethanConfigCode"] as? String, "00000")
    }

    // MARK: - 2026-12-02 西南交大候选仓检索实测 (jw-cross-verify-sop Step 2 检索矩阵实测批次)
    //
    // 证据源(致谢已落 LicenseScreen school-swjtu 与 foundational shiguang 条目):
    // 拾光 swjtu_yhxt.js (MIT, sha256 ba2b0afa), Sonnety14/qqbot-plugin-courses parser.py (MIT,
    // 2026-10 活体旁证), Sonnety14/qqbot-plugin-chato course-capture.js (Apache-2.0),
    // IMSX3D/Classy 与 chapwpzip/EasyKeBiao SwjtuPeriodFallback.kt (GPL-3.0),
    // 官方公告 news.swjtu.edu.cn/info/1020/80965.htm。
    // 多源零分歧印证现行实现: 端点 / cookie-first ytoken / 00000 业务码 / classTime1..40 上界 /
    // 13 节官方兜底作息(四方实现与官方公告逐分钟一致)。候选仓揭示的宽文法形态(data.list 包裹 /
    // 课名 courseName||name||kcmc 回退 / staffNameOther / campusName 地点回退 / 逗号分号周段 /
    // 波浪线至区间 / 单双周 / 括号单双周 / 可选第字 / 多段 finditer / borrow 二进制位图周课表)
    // 双端(iOS 与 Android v1.0.68)均不处理, 属双端共同协议范围而非 iOS 回归;
    // 宽化归安卓侧协议扩展批次, iOS 随后对齐。本批不锁双端共同的未支持形态。

    func testCandidateClassTimeUpperBound40EndToEnd() throws {
        let ios = try run(YethanFetchJs.js, schedule: "yethan-schedule-candidate-ct40", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        let android = try run(androidScript, schedule: "yethan-schedule-candidate-ct40", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        XCTAssertEqual(NSDictionary(dictionary: ios.payload), NSDictionary(dictionary: android.payload))
        XCTAssertEqual(NSArray(array: ios.requests), NSArray(array: android.requests))
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
        let data = try XCTUnwrap(ios.payload["data"] as? String)
        let courses = try JwYethanParser(data).generateCourseList()
        XCTAssertEqual(courses.count, 1)
        let c = try XCTUnwrap(courses.first)
        XCTAssertEqual(c.name, "候选校验课")
        XCTAssertEqual(c.teacher, "教师甲")
        XCTAssertEqual(c.room, "X404")
        XCTAssertEqual(c.day, 4)
        XCTAssertEqual(c.startNode, 9)
        XCTAssertEqual(c.endNode, 9)
        XCTAssertEqual(c.startWeek, 10)
        XCTAssertEqual(c.endWeek, 12)
    }

    func testCandidateOfficialFallbackTableMatchesFourIndependentSources() throws {
        let expected: [(Int, String, String)] = [
            (1, "08:00", "08:45"), (2, "08:50", "09:35"), (3, "09:50", "10:35"),
            (4, "10:40", "11:25"), (5, "11:30", "12:15"), (6, "14:00", "14:45"),
            (7, "14:50", "15:35"), (8, "15:40", "16:25"), (9, "16:40", "17:25"),
            (10, "17:30", "18:15"), (11, "19:30", "20:15"), (12, "20:20", "21:05"),
            (13, "21:10", "21:55")
        ]
        XCTAssertEqual(JwYethanPeriods.fallback.map { "\($0.0)|\($0.1)|\($0.2)" },
                       expected.map { "\($0.0)|\($0.1)|\($0.2)" })
    }

    func testCandidateConfigTermLessonStrBuildsPeriodsAndStartDate() throws {
        let configText = try resource("yethan-config-candidate", ext: "json")
        let obj = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(configText.utf8))) as? [String: Any])
        let result = JwYethanPeriods.from(config: obj)
        XCTAssertEqual(result.startDate, "2026-09-07")
        let expected: [(Int, String, String)] = [
            (1, "08:00", "08:45"), (2, "08:50", "09:35"), (3, "09:50", "10:35"),
            (4, "10:40", "11:25"), (5, "11:30", "12:15"), (6, "14:00", "14:45"),
            (7, "14:50", "15:35"), (8, "15:40", "16:25"), (9, "16:40", "17:25"),
            (10, "17:30", "18:15"), (11, "19:30", "20:15"), (12, "20:20", "21:05"),
            (13, "21:10", "21:55")
        ]
        XCTAssertEqual(result.periods.map { "\($0.0)|\($0.1)|\($0.2)" },
                       expected.map { "\($0.0)|\($0.1)|\($0.2)" })
    }

    func testCandidateEnvelopeDataListFetchStageParity() throws {
        // data.list 包裹形态: 抓取层双端原样透传(桥输出逐字段一致)。解析层宽度属双端共同
        // 协议范围, 本批不锁, 备案与决策记录见 docs/swjtu-candidate-retrieval-20261202/。
        let ios = try run(YethanFetchJs.js, schedule: "yethan-schedule-candidate-datalist", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        let android = try run(androidScript, schedule: "yethan-schedule-candidate-datalist", config: "yethan-config-empty", cookieToken: "cookie-jwt", localStorageToken: nil)
        XCTAssertEqual(NSDictionary(dictionary: ios.payload), NSDictionary(dictionary: android.payload))
        XCTAssertEqual(NSArray(array: ios.requests), NSArray(array: android.requests))
        XCTAssertEqual(ios.payload["ok"] as? Bool, true)
    }
}
