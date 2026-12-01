import XCTest
import WebKit
@testable import Sleepy

/// WHUT (武汉理工) 安卓 v1.0.68 行为回归 — 红绿锁 (script 侧 + parser 侧)。
///
/// 安卓真相:
/// - 脚本: JwWebViewLoginScreen.kt WHUT_FETCH_JS (v1.0.68, 1982-2075)。契约:
///   JS 透传 jcjcx.do 动态映射与原始 DM, payload 附 `sleepyWhutSectionMap`,
///   "Kotlin owns the only DM-to-period conversion" — JS 禁改写 KSJC/JSJC。
///   v1.0.68 还新增 legacyFrame 取帧: `#xqkb .table-class-even` 旧版页面
///   (含 hostname 守卫之前) 直接回传整页 HTML。
/// - parser: JwWhutParser.kt — dynamicSections 优先, SECTION_DM_TO_NODE 兜底,
///   表外 DM 原值直通; legacy HTML 物理节次不再按 DM 换算。
///
/// 差分方法: 安卓 v1.0.68 原文脚本 (安卓桥拼写原文保留, 桥传输由夹具供给的
/// window.__sleepyBridge shim 提供) 与 iOS WhutFetchJs 同跑同一 WKWebView
/// 夹具, payload 与请求序列逐字段相等 (SOP 铁律 3 跨端差分锁)。
/// parser 侧断言与安卓 JwWhutExplicitPeriodTest / JwWhutCollectorIntegrityTest /
/// JwWhutParserTest 同款。
final class JwWhutFetchV1068Tests: XCTestCase {

    // MARK: - WKWebView 夹具 (参照 JwYethanFetchTests 模式)

    private struct Capture {
        let payload: [String: Any]
        let requests: [[String: Any]]
        var dataText: String? { payload["data"] as? String }
    }

    private struct FixtureLoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class Page: NSObject, WKURLSchemeHandler {
        let pages: [String: String]
        init(_ pages: [String: String]) { self.pages = pages }
        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            guard let url = urlSchemeTask.request.url else { return }
            let html = pages[url.path] ?? pages["*"] ?? "<!doctype html><html><body></body></html>"
            let bytes = Data(html.utf8)
            urlSchemeTask.didReceive(URLResponse(url: url, mimeType: "text/html",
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
            if let failure, loadFailure == nil {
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

    private func jsonLiteralString(_ value: String) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: [value])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    /// 跑一条脚本并回收 payload + 请求记录。fetch 按子串路由到夹具 JSON;
    /// changeAppRole.do 故意不路由 (fetch reject → `.catch(function(){})` 吞掉 →
    /// 链继续), 同时锁 "角色切换失败不阻断" 分支。
    private func run(_ script: String, host: String = "whut.edu.cn", pageHtml: String? = nil,
                     jcjcx: String? = nil, schedule: String? = nil, fallback: String? = nil,
                     user: String? = nil) throws -> Capture {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Page(["/": pageHtml ?? "<!doctype html><html><body></body></html>"]),
                                          forURLScheme: "sleepy-whut")
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: "sleepy-whut://\(host)/"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }
        func lit(_ text: String?) throws -> String {
            guard let text else { return "null" }
            return "JSON.parse(" + (try jsonLiteralString(text)) + ")"
        }
        let fixture = """
        window.__sleepyBridge = {onWiseduResult:function(json){
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});
        }};
        window.__whutRequests = [];
        window.fetch = function(url, options) {
          options = options || {};
          window.__whutRequests.push({url:String(url), method:options.method || 'GET', body:String(options.body || '')});
          var u = String(url), body = null;
          if (u.indexOf('jcjcx.do') >= 0) body = \(try lit(jcjcx));
          else if (u.indexOf('cxxszhxqkb.do') >= 0) body = \(try lit(schedule));
          else if (u.indexOf('cxxskcb.do') >= 0) body = \(try lit(fallback));
          else if (u.indexOf('currentUser.do') >= 0) body = \(try lit(user));
          else return Promise.reject(new Error('Unexpected fixture request: ' + u));
          return Promise.resolve({ok:true, status:200,
            text:function(){return Promise.resolve(JSON.stringify(body));},
            json:function(){return Promise.resolve(body);}});
        };
        """
        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + script) { _, error in
            XCTAssertNil(error); evaluated.fulfill()
        }
        wait(for: [evaluated, completed], timeout: 10)
        let payload = try XCTUnwrap(probe.payload)
        let readRequests = expectation(description: "Read requests")
        var requests: [[String: Any]]?
        webView.evaluateJavaScript("window.__whutRequests") { result, error in
            XCTAssertNil(error); requests = result as? [[String: Any]]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    private func runBoth(host: String = "whut.edu.cn", pageHtml: String? = nil,
                         jcjcx: String? = nil, schedule: String? = nil, fallback: String? = nil,
                         user: String? = nil) throws -> (ios: Capture, android: Capture) {
        let ios = try run(WhutFetchJs.js, host: host, pageHtml: pageHtml, jcjcx: jcjcx,
                          schedule: schedule, fallback: fallback, user: user)
        let android = try run(androidScript, host: host, pageHtml: pageHtml, jcjcx: jcjcx,
                              schedule: schedule, fallback: fallback, user: user)
        return (ios, android)
    }

    /// 安卓 v1.0.68 WHUT_FETCH_JS 原文 (raw string 逐字符; 桥拼写保留安卓形态)。
    private let androidScript =
        """
        (function(){
          try {
            function legacyFrame(w, depth) {
              if (!w || depth > 8) return null;
              try {
                if (w.document.querySelector('#xqkb .table-class-even')) return w;
                for (var i=0; i<w.frames.length; i++) {
                  var found = legacyFrame(w.frames[i], depth+1);
                  if (found) return found;
                }
              } catch(e) {}
              return null;
            }
            var legacy = legacyFrame(window, 0);
            if (legacy) {
              window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:legacy.document.documentElement.outerHTML, periods:[]}));
              return;
            }
            if (location.hostname.indexOf('whut.edu.cn') < 0) {
              window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:'请先登录并进入武汉理工教务后再点导入'}));
              return;
            }
            var post = function(url, body){
              return fetch(url, {
                method:'POST',
                headers:{'Content-Type':'application/x-www-form-urlencoded; charset=UTF-8','X-Requested-With':'XMLHttpRequest'},
                body: body || '',
                credentials:'include'
              }).then(function(r){ return r.json(); });
            };
            // 0) 切到本科生角色 (EMAP homeapp 角色机制; 值为 WHUT 全站固定的本科生 appRole GUID,
            //    与 iwut 掌上吾理 bachelor-import 一致)。失败不阻断 — 有些账号可能只有单角色。
            fetch('/jwapp/sys/homeapp/api/home/changeAppRole.do?appRole=ef212c48c8f84be79acbd9d81b090f51',
              {method:'POST', credentials:'include', headers:{'Content-Type':'application/x-www-form-urlencoded; charset=UTF-8','X-Requested-With':'XMLHttpRequest'}})
            .catch(function(){})
            .then(function(){
            // 1) 当前学期 (学号在 wdkbby 通道不需要 — 服务端按会话返回本人数据)
            return fetch('/jwapp/sys/homeapp/api/home/currentUser.do', {credentials:'include'})
            .then(function(r){ return r.json(); })
            .then(function(u){
              var d = u.datas || {};
              var xh = d.userId || '';
              var xnxq = (d.welcomeInfo && d.welcomeInfo.xnxqdm) || '';
              if (!xnxq) throw new Error('未取到当前学期, 请确认已登录本科教务');
              // 2) 节次 DM→物理节映射: jcjcx.do 按名称含"节"计数 (中课1/晚课等不带"节"的跳过)。
              //    2026-09 采集包实锤: DM 表 = 1..5,8..12,14..16, 与 fallback 一致。
              var fallbackMap = {"1":1,"2":2,"3":3,"4":4,"5":5,"8":6,"9":7,"10":8,"11":9,"12":10,"14":11,"15":12,"16":13};
              var sectionMap = {};
              var mapReady = post('/jwapp/sys/wdkbby/modules/dzkz/jcjcx.do', '').then(function(j){
                try {
                  var rows = (j.datas && j.datas.jcjcx && j.datas.jcjcx.rows) || [];
                  var n = 0;
                  for (var i = 0; i < rows.length; i++) {
                    var mc = String(rows[i].MC || '');
                    if (mc.indexOf('节') >= 0) { n += 1; sectionMap[String(rows[i].DM)] = n; }
                  }
                  if (n < 10) sectionMap = fallbackMap;
                } catch(e) { sectionMap = fallbackMap; }
              }).catch(function(){ sectionMap = fallbackMap; });
              return mapReady.then(function(){
                // 3) 主通道: wdkbby/学生课程表 cxxszhxqkb.do (2026-09 用户采集包实锤 —
                //    学生"我的课表"页面走这条: POST XNXQDM → datas.cxxszhxqkb.rows[],
                //    字段 KCM/SKXQ/KSJC/JSJC/SKZC 与解析内核同构, KSJC 为 DM 值)。
                //    旧 kcbcxby/cxxskcb.do 是"教室课表"(教师端)微应用, 学生账号常 403/空。
                return post('/jwapp/sys/wdkbby/modules/xskcb/cxxszhxqkb.do', 'XNXQDM=' + encodeURIComponent(xnxq))
                .then(function(k){
                  var rows = (k.datas && k.datas.cxxszhxqkb && k.datas.cxxszhxqkb.rows) || [];
                  if (rows.length > 0) {
                    // Preserve raw DM values. Kotlin owns the only DM-to-period conversion.
                    k.sleepyWhutSectionMap = sectionMap;
                    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:JSON.stringify(k), periods:[]}));
                    return null;
                  }
                  // 4) 兜底: 老 kcbcxby/cxxskcb.do 通道 (部分老版本部署仍用它)
                  return post('/jwapp/sys/kcbcxby/modules/xskcb/cxxskcb.do', 'XH=' + encodeURIComponent(xh) + '&XNXQDM=' + encodeURIComponent(xnxq))
                  .then(function(k2){
                    var rows2 = (k2.datas && k2.datas.cxxskcb && k2.datas.cxxskcb.rows) || [];
                    if (rows2.length === 0) throw new Error('课表为空: 请确认已在教务"我的课表"页可见本学期课程');
                    k2.sleepyWhutSectionMap = sectionMap;
                    window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:true, data:JSON.stringify(k2), periods:[]}));
                  });
                });
              });
            });
            })
            .catch(function(e){
              window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(e)}));
            });
          } catch(err) {
            window.__sleepyBridge.onWiseduResult(JSON.stringify({ok:false, err:String(err)}));
          }
        })();
        """

    // MARK: - 夹具装载

    private func liveFixture() throws -> String { try resource("whut-cxxszhxqkb-live", ext: "json") }
    private func dynamicFixture() throws -> String { try resource("whut-collector-dynamic", ext: "json") }
    private func jcjcfFixture() throws -> String { try resource("whut-jcjcx", ext: "json") }
    private func legacyFixture() throws -> String { try resource("whut-legacy-table", ext: "html") }
    private static let emptyRowsSchedule = #"{"datas":{"cxxszhxqkb":{"rows":[]}}}"#
    private static let emptyRowsFallback = #"{"datas":{"cxxskcb":{"rows":[]}}}"#
    private static let userWithoutSemester = #"{"datas":{"userId":"2024210001"}}"#

    // MARK: - 脚本侧 (红: 移植前 JS 仍在 JS 端换算 / payload 无 map / 无 legacy 帧)

    func testMainChannelCarriesSectionMapAndKeepsRawDMLikeAndroid() throws {
        let user = try resource("whut-current-user", ext: "json")
        let pair = try runBoth(jcjcx: try jcjcfFixture(), schedule: try liveFixture(),
                               user: user)
        for capture in [pair.ios, pair.android] {
            XCTAssertEqual(capture.payload["ok"] as? Bool, true)
        }
        // 差分: payload 与请求序列逐字段相等 (锁 raw DM 原样 + map 附带)
        XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                       NSDictionary(dictionary: pair.android.payload))
        XCTAssertEqual(NSArray(array: pair.ios.requests),
                       NSArray(array: pair.android.requests))
        XCTAssertEqual(pair.ios.requests.count, 4)
        let urls = pair.ios.requests.map { $0["url"] as? String ?? "" }
        XCTAssertTrue(urls[0].contains("changeAppRole.do"), urls[0])
        XCTAssertTrue(urls[1].contains("currentUser.do"), urls[1])
        XCTAssertTrue(urls[2].contains("jcjcx.do"), urls[2])
        XCTAssertTrue(urls[3].contains("cxxszhxqkb.do"), urls[3])
        XCTAssertEqual(pair.ios.requests[3]["body"] as? String, "XNXQDM=2026-2027-1")
        // 契约 1: payload 附 sleepyWhutSectionMap (jcjcx 动态映射)
        let data = try XCTUnwrap(pair.ios.dataText)
        let dataJson = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any])
        let map = try XCTUnwrap(dataJson["sleepyWhutSectionMap"] as? [String: Any],
                                "payload 缺 sleepyWhutSectionMap — JS 仍在 JS 端换算或未透传 map")
        XCTAssertEqual(map["14"] as? Int, 11)
        XCTAssertEqual(map["16"] as? Int, 13)
        // 契约 2: rows 保持原始 DM (KSJC=14 不被 JS 改写)
        let rows = try XCTUnwrap((dataJson["datas"] as? [String: Any])?["cxxszhxqkb"] as? [String: Any])
        let rowList = try XCTUnwrap(rows["rows"] as? [[String: Any]])
        let art = try XCTUnwrap(rowList.first { ($0["KCM"] as? String)?.hasPrefix("世界美术欣赏") == true })
        XCTAssertEqual((art["KSJC"] as? NSNumber)?.intValue, 14, "KSJC 必须保留原始 DM 14")
        XCTAssertEqual((art["JSJC"] as? NSNumber)?.intValue, 16, "JSJC 必须保留原始 DM 16")
        // 全链: 脚本输出直接喂 parser → 唯一换算责任在 parser (14→11, 16→13)
        let courses = try JwWhutParser(data).generateCourseList()
        let artCourse = try XCTUnwrap(courses.first { $0.name.hasPrefix("世界美术欣赏") })
        XCTAssertEqual(artCourse.startNode, 11)
        XCTAssertEqual(artCourse.endNode, 13)
    }

    func testFallbackChannelAlsoCarriesSectionMapLikeAndroid() throws {
        let pair = try runBoth(jcjcx: try jcjcfFixture(),
                               schedule: Self.emptyRowsSchedule,
                               fallback: try resource("whut-cxxskcb-fallback", ext: "json"),
                               user: try resource("whut-current-user", ext: "json"))
        XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                       NSDictionary(dictionary: pair.android.payload))
        XCTAssertEqual(NSArray(array: pair.ios.requests),
                       NSArray(array: pair.android.requests))
        let urls = pair.ios.requests.map { $0["url"] as? String ?? "" }
        XCTAssertEqual(urls.count, 5, urls.joined(separator: ","))
        XCTAssertTrue(urls[4].contains("cxxskcb.do"), urls[4])
        XCTAssertEqual(pair.ios.requests[4]["body"] as? String, "XH=2024210001&XNXQDM=2026-2027-1")
        let data = try XCTUnwrap(pair.ios.dataText)
        let dataJson = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any])
        XCTAssertNotNil(dataJson["sleepyWhutSectionMap"], "兜底通道 payload 也必须附 sleepyWhutSectionMap")
        // raw DM 不改写 (KSJC:"14" 字符串形态保持)
        let rows = try XCTUnwrap(((dataJson["datas"] as? [String: Any])?["cxxskcb"] as? [String: Any])?["rows"] as? [[String: Any]])
        XCTAssertEqual(rows[0]["KSJC"] as? String, "14")
        XCTAssertEqual(try JwWhutParser(data).generateCourseList().first?.startNode, 11)
    }

    func testLegacyTableReturnsHtmlBeforeHostnameGuardLikeAndroid() throws {
        let html = try legacyFixture()
        // host 故意取不含 whut.edu.cn 的域: v1.0.68 的 legacyFrame 检查在 hostname
        // 守卫之前 — legacy 表命中时非 whut 域也回 HTML 而不是报"请先登录"
        for host in ["whut.edu.cn", "portal.example.edu"] {
            let pair = try runBoth(host: host, pageHtml: html,
                                   jcjcx: try jcjcfFixture(),
                                   schedule: try liveFixture(),
                                   user: try resource("whut-current-user", ext: "json"))
            XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                           NSDictionary(dictionary: pair.android.payload), "host=\(host)")
            XCTAssertEqual(pair.ios.payload["ok"] as? Bool, true, "host=\(host)")
            let data = try XCTUnwrap(pair.ios.dataText, "host=\(host)")
            XCTAssertTrue(data.contains("xqkb"), "legacy 路径必须回传整页 HTML (host=\(host))")
            XCTAssertTrue(data.contains("table-class-even"))
            XCTAssertEqual((pair.ios.payload["periods"] as? [Any])?.isEmpty, true, "legacy 路径 periods:[]")
            XCTAssertTrue(pair.ios.requests.isEmpty, "legacy 命中即返回, 不发任何 fetch (host=\(host))")
        }
    }

    func testHostnameGuardMessageMatchesAndroid() throws {
        // 旧已满足子行为 (锁回归): 非 whut 域且无 legacy 表 → 安卓同款文案
        let pair = try runBoth(host: "portal.example.edu",
                               jcjcx: try jcjcfFixture(), schedule: try liveFixture(),
                               user: try resource("whut-current-user", ext: "json"))
        XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                       NSDictionary(dictionary: pair.android.payload))
        XCTAssertEqual(pair.ios.payload["ok"] as? Bool, false)
        XCTAssertEqual(pair.ios.payload["err"] as? String, "请先登录并进入武汉理工教务后再点导入")
        XCTAssertTrue(pair.ios.requests.isEmpty)
    }

    func testJcjcxLowCountFallsBackToStaticMapLikeAndroid() throws {
        // jcjcx 只回 2 行带"节" (n=2 < 10) → sectionMap 整表回落 fallbackMap
        let lowJcjcx = #"{"datas":{"jcjcx":{"rows":[{"DM":"1","MC":"第一节"},{"DM":"2","MC":"第二节"}]}}}"#
        let pair = try runBoth(jcjcx: lowJcjcx, schedule: try liveFixture(),
                               user: try resource("whut-current-user", ext: "json"))
        XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                       NSDictionary(dictionary: pair.android.payload))
        let data = try XCTUnwrap(pair.ios.dataText)
        let dataJson = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any])
        let map = try XCTUnwrap(dataJson["sleepyWhutSectionMap"] as? [String: Any])
        // fallback 表全文: 1..5→1..5, 8..12→6..10, 14..16→11..13
        let fallbackTable: [String: Int] = ["1": 1, "2": 2, "3": 3, "4": 4, "5": 5,
                                            "8": 6, "9": 7, "10": 8, "11": 9, "12": 10,
                                            "14": 11, "15": 12, "16": 13]
        XCTAssertEqual(map.count, fallbackTable.count)
        for (key, node) in fallbackTable {
            XCTAssertEqual((map[key] as? NSNumber)?.intValue, node, "map[\(key)]")
        }
    }

    func testEmptyScheduleEverywhereMatchesAndroidError() throws {
        // 旧已满足子行为 (锁回归): 主/兜底通道全空 → 安卓同款报错
        let pair = try runBoth(jcjcx: try jcjcfFixture(),
                               schedule: Self.emptyRowsSchedule,
                               fallback: Self.emptyRowsFallback,
                               user: try resource("whut-current-user", ext: "json"))
        XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                       NSDictionary(dictionary: pair.android.payload))
        XCTAssertEqual(pair.ios.payload["ok"] as? Bool, false)
        XCTAssertTrue(((pair.ios.payload["err"] as? String)?.contains("课表为空")) == true)
    }

    func testMissingSemesterMatchesAndroidError() throws {
        // 旧已满足子行为 (锁回归): currentUser 无 xnxqdm → 安卓同款报错
        let pair = try runBoth(jcjcx: try jcjcfFixture(),
                               schedule: try liveFixture(),
                               user: Self.userWithoutSemester)
        XCTAssertEqual(NSDictionary(dictionary: pair.ios.payload),
                       NSDictionary(dictionary: pair.android.payload))
        XCTAssertEqual(pair.ios.payload["ok"] as? Bool, false)
        XCTAssertTrue(((pair.ios.payload["err"] as? String)?.contains("未取到当前学期")) == true)
    }

    // MARK: - parser 侧 (契约: native 拿 map + 原文, 唯一换算责任)

    private func occurrences(_ rows: [JwCourse]) -> [String] {
        rows.flatMap { r in
            (r.startWeek...r.endWeek).filter { r.type == 0 || $0 % 2 == r.type % 2 }.flatMap { w in
                (r.startNode...r.endNode).map { n in "\(r.name)|\(r.teacher)|\(r.room)|\(r.day)|\(n)|\(w)" }
            }
        }.sorted()
    }

    /// 安卓 JwWhutCollectorIntegrityTest 同款: 静态 DM 表 (shiguang fallback)
    private static let physicalTable: [Int: Int] = [1: 1, 2: 2, 3: 3, 4: 4, 5: 5,
                                                    8: 6, 9: 7, 10: 8, 11: 9, 12: 10,
                                                    14: 11, 15: 12, 16: 13]

    private func expectedOccurrences(fromFixture fixture: String) throws -> [String] {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(fixture.utf8)) as? [String: Any])
        let rows = try XCTUnwrap((((json["datas"] as? [String: Any])?["cxxszhxqkb"] as? [String: Any])?["rows"] as? [[String: Any]]))
        var out: [String] = []
        for r in rows {
            guard let ksjc = jw1064Integer(r["KSJC"]), let jsjc = jw1064Integer(r["JSJC"]),
                  let day = jw1064Integer(r["SKXQ"]), let skzc = r["SKZC"] as? String,
                  let first = Self.physicalTable[ksjc], let last = Self.physicalTable[jsjc] else {
                continue
            }
            let name = (r["KCM"] as? String) ?? ""
            let teacher = (r["SKJS"] as? String) ?? ""
            let room = (r["JASMC"] as? String) ?? ""
            let weeks = skzc.enumerated().compactMap { $0.element == "1" ? $0.offset + 1 : nil }
            var i = 0
            while i < weeks.count {
                var j = i
                while j + 1 < weeks.count, weeks[j + 1] == weeks[j] + 1 { j += 1 }
                for w in weeks[i...j] { for n in first...last { out.append("\(name)|\(teacher)|\(room)|\(day)|\(n)|\(w)") } }
                i = j + 1
            }
        }
        return out.sorted()
    }

    func testCollectorFixturesOccurrenceParityWithAndWithoutDynamicMap() throws {
        // 安卓 JwWhutCollectorIntegrityTest: 动态 map 与静态兜底两条通道的
        // occurrence 集都逐一等于原始响应展开 (27 行 → 31 段)
        let dynamic = try dynamicFixture()
        let live = try liveFixture()
        let expected = try expectedOccurrences(fromFixture: live)
        let dynamicCourses = try JwWhutParser(dynamic).generateCourseList()
        let liveCourses = try JwWhutParser(live).generateCourseList()
        XCTAssertEqual(dynamicCourses.count, 31, "带 map 夹具 27 行应展开 31 段")
        XCTAssertEqual(liveCourses.count, 31, "无 map 夹具 27 行应展开 31 段")
        XCTAssertEqual(occurrences(dynamicCourses), expected)
        XCTAssertEqual(occurrences(liveCourses), expected)
        let art = liveCourses.filter { $0.name.hasPrefix("世界美术欣赏") }
        XCTAssertFalse(art.isEmpty)
        XCTAssertTrue(art.allSatisfy { $0.startNode == 11 && $0.endNode == 13 })
    }

    func testDynamicSectionMapOverridesLegacyStaticTable() throws {
        // 安卓 JwWhutCollectorIntegrityTest `dynamic section mapping is applied once`:
        // map {14:12, 15:13} 与静态表 (14→11,15→12) 不同 → 动态值赢
        let source = #"{"sleepyWhutSectionMap":{"14":12,"15":13},"datas":{"cxxszhxqkb":{"rows":[{"KCM":"晚课","SKJS":"张","JASMC":"A","SKXQ":3,"KSJC":14,"JSJC":15,"SKZC":"101"}]}}}"#
        let rows = try JwWhutParser(source).generateCourseList()
        XCTAssertFalse(rows.isEmpty)
        XCTAssertTrue(rows.allSatisfy { $0.startNode == 12 && $0.endNode == 13 })
        // 非法值 (负数 / 小数) → 该条目剔除, 回落静态表 14→11, 15→12
        let invalid = #"{"sleepyWhutSectionMap":{"14":-1,"15":2.5},"datas":{"cxxszhxqkb":{"rows":[{"KCM":"晚课","SKJS":"张","JASMC":"A","SKXQ":3,"KSJC":14,"JSJC":15,"SKZC":"101"}]}}}"#
        let invalidRows = try JwWhutParser(invalid).generateCourseList()
        XCTAssertTrue(invalidRows.allSatisfy { $0.startNode == 11 && $0.endNode == 12 })
    }

    func testExplicitPeriodBoundariesMatchAndroidContract() throws {
        // 安卓 JwWhutExplicitPeriodTest 全四条
        func parseMap(_ first: String, _ last: String) throws -> [JwCourse] {
            let source = #"{"sleepyWhutSectionMap":{"8":"# + first + #","9":"# + last + #"},"datas":{"cxxszhxqkb":{"rows":[{"KCM":"专题","SKJS":"王","JASMC":"A101","SKXQ":2,"KSJC":8,"JSJC":9,"SKZC":"101"}]}}}"#
            return try JwWhutParser(source).generateCourseList()
        }
        // 动态物理节次 (>30) 覆盖 legacy DM 映射
        XCTAssertEqual(try parseMap("35", "37"),
                       [JwCourse(name: "专题", room: "A101", teacher: "王", day: 2,
                                 startNode: 35, endNode: 37, startWeek: 1, endWeek: 3, type: 1)])
        // 资源上界 366 收
        XCTAssertEqual(try parseMap("366", "366"),
                       [JwCourse(name: "专题", room: "A101", teacher: "王", day: 2,
                                 startNode: 366, endNode: 366, startWeek: 1, endWeek: 3, type: 1)])
        // 非法动态值集合 (0 / -1 / 367 / 2^31 / 非数) → 静态表 8→6, 9→7
        for invalid in ["0", "-1", "367", "2147483648", "\"待定\""] {
            let rows = try parseMap(invalid, invalid)
            XCTAssertEqual(rows, [JwCourse(name: "专题", room: "A101", teacher: "王", day: 2,
                                           startNode: 6, endNode: 7, startWeek: 1, endWeek: 3, type: 1)],
                           "invalid=\(invalid)")
        }
        // legacy HTML 物理节次不得再按 DM 换算 (35-37节 原样)
        let html = "<div id='xqkb'><table class='table-class-even'><tr><td style='x'>" +
            "<a>专题<span>@A101</span><span>1-3单周(35-37节)</span></a></td></tr></table></div>"
        XCTAssertEqual(try JwWhutParser(html).generateCourseList(),
                       [JwCourse(name: "专题", room: "A101", day: 1,
                                 startNode: 35, endNode: 37, startWeek: 1, endWeek: 3, type: 1)])
    }

    func testStaticFallbackTableMorningAfternoonEveningAndHEUCompat() throws {
        // 安卓 JwWhutParserTest 主干: DM 1/2→1/2, 8/9→6/7, 14/15→11/12; 双周 type=2;
        // 多教师斜杠保留; HEU xskcb 路径兼容; 表外 DM 原值直通不丢行
        let whutRows = """
        {"datas": {"cxxskcb": {"rows": [
            {"KCM": "高等数学", "SKJS": "张教授", "JASMC": "南湖教1-101",
             "SKXQ": "1", "KSJC": "1", "JSJC": "2", "SKZC": "1111111111111111"},
            {"KCM": "大学英语", "SKJS": "李老师/王老师", "JASMC": "鉴湖教2-203",
             "SKXQ": "3", "KSJC": "8", "JSJC": "9", "SKZC": "0101010101010101"},
            {"KCM": "数据结构", "SKJS": "赵老师", "JASMC": "马房山教4-302",
             "SKXQ": "5", "KSJC": "14", "JSJC": "15", "SKZC": "0011111111111100"}
        ]}}}
        """
        let courses = try JwWhutParser(whutRows).generateCourseList()
        XCTAssertEqual(courses.count, 3)
        let math = try XCTUnwrap(courses.first { $0.name == "高等数学" })
        XCTAssertEqual(math.startNode, 1)
        XCTAssertEqual(math.endNode, 2)
        let eng = try XCTUnwrap(courses.first { $0.name == "大学英语" })
        XCTAssertEqual(eng.startNode, 6)
        XCTAssertEqual(eng.endNode, 7)
        XCTAssertEqual(eng.type, 2, "bitmap 0101…01 → 双周")
        XCTAssertEqual(eng.startWeek, 2)
        XCTAssertEqual(eng.endWeek, 16)
        XCTAssertEqual(eng.teacher, "李老师/王老师")
        let ds = try XCTUnwrap(courses.first { $0.name == "数据结构" })
        XCTAssertEqual(ds.startNode, 11)
        XCTAssertEqual(ds.endNode, 12)
        // HEU datas.xskcb.rows 兼容回归 (共享内核不受 WHUT 分支影响)
        let heu = #"{"datas": {"xskcb": {"rows": [{"KCM": "体育（二）", "SKJS": "钱教练", "JASMC": "体育馆", "SKXQ": "2", "KSJC": "3", "JSJC": "4", "SKZC": "1010101010101010"}]}}}"#
        let heuCourses = try JwWhutParser(heu).generateCourseList()
        XCTAssertEqual(heuCourses.count, 1)
        XCTAssertEqual(heuCourses[0].startNode, 3)
        // 表外 DM (缺位 6) 原值直通, 禁丢行
        let odd = #"{"datas": {"cxxskcb": {"rows": [{"KCM": "新课", "SKJS": "", "JASMC": "", "SKXQ": "4", "KSJC": "6", "JSJC": "6", "SKZC": "1100000000000000"}]}}}"#
        let oddCourses = try JwWhutParser(odd).generateCourseList()
        XCTAssertEqual(oddCourses.count, 1)
        XCTAssertEqual(oddCourses[0].startNode, 6)
    }

    func testModuleAliasConfidenceAndMatchedFeaturesMatchAndroid() throws {
        // 安卓 JwWhutParser.kt confidence() 阶梯 + matchedFeatures 逐条
        func conf(_ source: String) -> Int { JwWhutParser(source).confidenceValue }
        let withUrl = #"{"trace":"cxxskcb.do","datas":{"cxxskcb":{"rows":[]}}}"#
        XCTAssertGreaterThanOrEqual(conf(withUrl), 80)
        XCTAssertEqual(conf(#"{"datas":{"cxxszhxqkb":{"rows":[]}}}"#), 96)
        XCTAssertEqual(conf(#"{"trace":"cxxskcb.do"}"#), 95)
        XCTAssertEqual(conf(#"{"datas":{"cxxskcb":{"rows":[]}}}"#), 90)
        XCTAssertEqual(conf("xskcb.do"), 90)
        XCTAssertEqual(conf("datas.xskcb"), 80)
        XCTAssertEqual(conf("/jwapp/sys/wdkb/"), 100)
        XCTAssertEqual(conf(#"{"other":1}"#), 0)
        // matchedFeatures 附加项
        let features = JwWhutParser(withUrl).matchedFeatureList
        XCTAssertTrue(features.contains("kcbcxby/cxxskcb.do"))
        XCTAssertTrue(features.contains("datas.cxxskcb.rows"))
        // 双别名同现 → 主通道 cxxszhxqkb 优先 (moduleNames 顺序)
        let both = #"{"datas":{"cxxszhxqkb":{"rows":[{"KCM":"主","SKXQ":1,"KSJC":8,"JSJC":9,"SKZC":"1"}]},"cxxskcb":{"rows":[{"KCM":"次","SKXQ":2,"KSJC":3,"JSJC":4,"SKZC":"1"}]}}}"#
        let rows = try JwWhutParser(both).generateCourseList()
        XCTAssertEqual(rows.map(\.name), ["主"])
    }

    func testSectionMapValueBoundaryRejectsOutOfRangeDynamicNodes() throws {
        // 动态 map 值域 1..366: 366 收, 367 剔除 (整条剔除 → 该 DM 回落静态表)。
        // 断言形态对齐安卓 JwWhutExplicitPeriodTest: map 的 8/9 两键同值, 行 KSJC=8 JSJC=9。
        // 特意不用“8 收 9 剔”混合态: 该混合态映射后 startNode=366 > endNode=7, 安卓基类按
        // endNode !in startNode..366 整行丢弃 (JwWiseduParser.kt 第 69 行 continue), iOS 共享基类
        // 按 max(endNode, startNode) 收敛保留 (JwWiseduParser.swift 第 94 行, 禁改文件, 双端
        // clamp/drop 差异), 单断言无法跨端锁定, 故不构造该混合态。
        let template = #"{"sleepyWhutSectionMap":%MAP%,"datas":{"cxxszhxqkb":{"rows":[{"KCM":"边界","SKJS":"","JASMC":"A","SKXQ":1,"KSJC":8,"JSJC":9,"SKZC":"1"}]}}}"#
        func parseMap(_ map: String) throws -> [JwCourse] {
            try JwWhutParser(template.replacingOccurrences(of: "%MAP%", with: map)).generateCourseList()
        }
        // 366 恰在值域内 → 收 (安卓 dynamic map accepts the resource boundary 同款)
        let inRange = try parseMap(#"{"8":366,"9":366}"#)
        XCTAssertEqual(inRange.first?.startNode, 366, "366 在 1..366 值域内, 动态值收")
        XCTAssertEqual(inRange.first?.endNode, 366, "366 在 1..366 值域内, 动态值收")
        // 367 超界 → 整条剔除 → 双端回落静态表 8→6, 9→7 (若误收, 值会停留在 367)
        let outOfRange = try parseMap(#"{"8":367,"9":367}"#)
        XCTAssertEqual(outOfRange.first?.startNode, 6, "367 超界剔除, DM 8 回落静态表 8→6")
        XCTAssertEqual(outOfRange.first?.endNode, 7, "367 超界剔除, DM 9 回落静态表 9→7")
        // dm<=0 键惰性: 非正 DM 键不参与查表, 合法 DM 的静态回落结果不受影响
        // (严格“整条剔除”证明需查 dm=0/-3 本身, 会撞上上述基类 clamp/drop 分歧, 报告注明)
        let nonPositive = try parseMap(#"{"0":9,"-3":9}"#)
        XCTAssertEqual(nonPositive.first?.startNode, 6, "dm<=0 键不影响静态回落")
        XCTAssertEqual(nonPositive.first?.endNode, 7, "dm<=0 键不影响静态回落")
    }
}
