import JavaScriptCore
import XCTest
import WebKit
@testable import Sleepy

final class JwSeuFetchTests: XCTestCase {
    private struct Capture {
        let payload: [String: Any]
        let requests: [[String: Any]]
    }

    private struct FixtureLoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class Page: NSObject, WKURLSchemeHandler {
        let html: String
        init(_ html: String) { self.html = html }

        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            let bytes = Data("<!doctype html><html><body>\(html)</body></html>".utf8)
            urlSchemeTask.didReceive(URLResponse(url: urlSchemeTask.request.url!,
                                                 mimeType: "text/html",
                                                 expectedContentLength: bytes.count,
                                                 textEncodingName: "utf-8"))
            urlSchemeTask.didReceive(bytes)
            urlSchemeTask.didFinish()
        }

        func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    }

    @MainActor
    private final class Probe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let loaded: XCTestExpectation
        let completed: XCTestExpectation
        var payload: [String: Any]?
        private(set) var loadFailure: String?
        private var loadSettled = false

        init(loaded: XCTestExpectation, completed: XCTestExpectation) {
            self.loaded = loaded
            self.completed = completed
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            settleLoad(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            settleLoad(webView, failure: "didFail: \(error as NSError)")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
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

    private func validScheduleBody() throws -> String {
        let rows = try JSONSerialization.jsonObject(with: Data(resource("seu_courses", ext: "json").utf8))
        let bytes = try JSONSerialization.data(withJSONObject: ["datas": ["xskcb": ["rows": rows]]],
                                               options: [.sortedKeys])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    @MainActor
    private func run(_ script: String, html: String = "", host: String = "ehall.seu.edu.cn",
                     path: String = "/", status: Int = 200, body: String? = nil) throws -> Capture {
        let scheduleBody = try body ?? validScheduleBody()
        let encodedBody = try JSONSerialization.data(withJSONObject: [scheduleBody])
        let bodyLiteral = try XCTUnwrap(String(data: encodedBody, encoding: .utf8))
        let loaded = expectation(description: "Fixture page loaded")
        // Only register the script wait once fixture loading has succeeded.
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(Page(html), forURLScheme: "sleepy-seu")
        config.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            config.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: "sleepy-seu://\(host)\(path)"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture page failed to load: waitResult=\(loadResult), "
                + "requestedURL=\(fixtureURL.absoluteString), currentURL=\(webView.url?.absoluteString ?? "<nil>"), "
                + "reason=\(probe.loadFailure ?? "No terminal navigation callback before the 30-second deadline")")
        }

        let fixture = """
        window.__seuRequests = [];
        window.__sleepyBridge = {onWiseduResult:function(json){
          window.webkit.messageHandlers.__sleepyBridge.postMessage({json:json});
        }};
        window.fetch = function(url, options) {
          options = options || {};
          window.__seuRequests.push({url:String(url), method:options.method || 'GET',
            credentials:options.credentials || '', body:options.body || ''});
          if (String(url).indexOf('/index.do') >= 0) return Promise.resolve({ok:true});
          if (String(url).indexOf('/dqxnxq.do') >= 0) return Promise.resolve({ok:true,json:function(){
            return Promise.resolve({datas:{dqxnxq:{rows:[
              {DM:'2026-2027-1',SFDQ:'1'}, {DM:'2026-2027-2'}
            ]}}});
          }});
          if (String(url).indexOf('/xskcb.do') >= 0) return Promise.resolve({
            ok:\(status >= 200 && status < 300 ? "true" : "false"), status:\(status),
            text:function(){return Promise.resolve(\(bodyLiteral)[0]);}
          });
          return Promise.reject(new Error('Unexpected fixture request: ' + url));
        };
        """
        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + script) { _, error in
            XCTAssertNil(error)
            evaluated.fulfill()
        }
        wait(for: [evaluated, completed], timeout: 10)
        let payload = try XCTUnwrap(probe.payload)
        let readRequests = expectation(description: "Read requests")
        var requests: [[String: Any]]?
        webView.evaluateJavaScript("window.__seuRequests") { result, error in
            XCTAssertNil(error)
            requests = result as? [[String: Any]]
            readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return Capture(payload: payload, requests: try XCTUnwrap(requests))
    }

    @MainActor
    private func compareWithAndroid(_ ios: String, html: String = "", host: String = "ehall.seu.edu.cn",
                                    path: String = "/", status: Int = 200, body: String? = nil) throws -> Capture {
        let android = try resource("seu_gateway_android_v1063", ext: "js")
        let expected = try run(android, html: html, host: host, path: path, status: status, body: body)
        let actual = try run(ios, html: html, host: host, path: path, status: status, body: body)
        XCTAssertEqual(NSDictionary(dictionary: actual.payload), NSDictionary(dictionary: expected.payload))
        // 参考脚本早于节次时间与逐周教师两个附加接口；其余请求的内容和顺序仍须一致。
        let shared = actual.requests.filter { request in
            !["/jshkcb/jc.do", "/getMyTimetables.do"].contains { (request["url"] as? String)?.hasSuffix($0) == true }
        }
        XCTAssertEqual(NSArray(array: shared), NSArray(array: expected.requests))
        return actual
    }

    private func scheduleRequest(_ capture: Capture) -> [String: Any]? {
        capture.requests.first { ($0["url"] as? String)?.hasSuffix("/xskcb.do") == true }
    }

    func testOnlySeuSelectsTheDedicatedGatewayFetch() throws {
        XCTAssertNotNil(JwSeuFetchJs.script(for: JwProtocol.TYPE_SEU))
        XCTAssertNil(JwSeuFetchJs.script(for: JwProtocol.TYPE_WISEDU))
        XCTAssertNil(JwSeuFetchJs.script(for: JwProtocol.TYPE_NEU))
        XCTAssertNil(JwSeuFetchJs.script(for: nil))
    }

    @MainActor
    func testPortalRootPrefersMainSelectedTermOverIframeAndApiCurrentTerm() throws {
        let script = try XCTUnwrap(JwSeuFetchJs.script(for: JwProtocol.TYPE_SEU))
        let capture = try compareWithAndroid(script, html: """
        <input id="dqxnxq2" value="2026-2027-2">
        <iframe srcdoc="<input id='dqxnxq2' value='2026-2027-1'>"></iframe>
        """)
        XCTAssertEqual(capture.payload["ok"] as? Bool, true)
        XCTAssertEqual(capture.payload["xnxq"] as? String, "2026-2027-2")
        XCTAssertEqual(scheduleRequest(capture)?["body"] as? String, "XNXQDM=2026-2027-2")
        let data = try XCTUnwrap(capture.payload["data"] as? String)
        XCTAssertEqual(try JwSeuParser(data).generateCourseList().count, 6)
    }

    @MainActor
    func testPortalRootFindsSelectedTermInsideSameOriginIframe() throws {
        let script = try XCTUnwrap(JwSeuFetchJs.script(for: JwProtocol.TYPE_SEU))
        let capture = try compareWithAndroid(script, html: """
        <iframe srcdoc="<input id='dqxnxq2' value='2026-2027-2'>"></iframe>
        """)
        XCTAssertEqual(capture.payload["ok"] as? Bool, true)
        XCTAssertEqual(scheduleRequest(capture)?["body"] as? String, "XNXQDM=2026-2027-2")
    }

    @MainActor
    func testOtherRootHostsRemainOutsideTheGatewayAllowlist() throws {
        let script = try XCTUnwrap(JwSeuFetchJs.script(for: JwProtocol.TYPE_SEU))
        let capture = try compareWithAndroid(script, host: "example.edu.cn")
        XCTAssertEqual(capture.payload["ok"] as? Bool, false)
        XCTAssertTrue(capture.requests.isEmpty)
    }

    @MainActor
    func testSharedWiseduValidRowsAndApiFailuresMatchAndroid() throws {
        let scenarios: [(Int, String?, String?)] = [
            (200, nil, nil),
            (403, "<html>login</html>", "WISEDU_HTTP_403"),
            (200, "<html>login</html>", "课表接口返回非 JSON"),
            (200, "{\"error\":\"session expired\"}", "课表接口响应缺少 xskcb.rows 数组")
        ]
        for (status, body, error) in scenarios {
            let capture = try compareWithAndroid(WiseduFetchJs.js, path: "/jwapp/",
                                                  status: status, body: body)
            if let error = error {
                XCTAssertEqual(capture.payload["ok"] as? Bool, false)
                XCTAssertTrue((capture.payload["err"] as? String)?.contains(error) == true)
                XCTAssertNil(capture.payload["data"], "An API error must not become an empty schedule")
            } else {
                XCTAssertEqual(capture.payload["ok"] as? Bool, true)
                XCTAssertEqual(capture.payload["xnxq"] as? String, "2026-2027-1")
                let data = try XCTUnwrap(capture.payload["data"] as? String)
                XCTAssertEqual(try JwSeuParser(data).generateCourseList().count, 6)
            }
        }
    }
}

/// 金智课表脚本附带请求的节次时间与逐周教师。脚本在 JavaScriptCore 里执行，接口、时钟和页面都是替身，不访问学校网络。
final class JwWiseduExtraFetchTests: XCTestCase {
    private struct Outcome {
        let payload: [String: Any]
        let calls: [[String: String]]
        let delays: [Int]
        var periods: [String] {
            (payload["periods"] as? [[String: Any]] ?? []).map { "\($0["node"] ?? "") \($0["start"] ?? "")-\($0["end"] ?? "")" }
        }
        func body(_ path: String) -> String? { calls.first { $0["url"]?.hasSuffix(path) == true }?["body"] }
    }

    private struct Row {
        let node: String, start: String, end: String
        var json: [String: Any] { ["DM": node, "KSSJ": start, "JSSJ": end] }
    }

    private let schedule = #"{"datas":{"xskcb":{"rows":[{"KCM":"测试课程"}]}}, "code":"0"}"#
    private let bell = ["08:00-08:45", "08:50-09:35", "09:55-10:40", "10:45-11:30", "11:35-12:20",
                        "13:30-14:15", "14:20-15:05", "15:25-16:10", "16:15-17:00", "17:05-17:50"]

    private func rows(_ count: Int) -> [[String: Any]] {
        bell.prefix(count).enumerated().map { index, time in
            let parts = time.components(separatedBy: "-")
            return Row(node: String(index + 1), start: parts[0], end: parts[1]).json
        }
    }

    /// periodRows、cells 为 nil 表示接口拒绝访问；hangs 列出一直没有响应的接口；slowMs 是课表接口耗时。
    private func execute(_ script: String = WiseduFetchJs.js, periodRows: Any? = nil, cells: Any? = nil,
                         hangs: [String] = [], pageText: String = "", slowMs: Int = 0,
                         path: String = "/jwapp/sys/wdkb/*default/index.do", host: String = "example.edu.cn",
                         selected: String? = nil) throws -> Outcome {
        let options: [String: Any] = [
            "schedule": schedule, "periodRows": periodRows ?? NSNull(), "cells": cells ?? NSNull(), "hangs": hangs,
            "pageText": pageText, "slowMs": slowMs, "path": path, "host": host, "selected": selected ?? NSNull()
        ]
        let json = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: options), encoding: .utf8))
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var options = \(json), calls = [], delays = [], timers = [], result = null, now = 0;
        Date.now = function(){ return now; };
        var setTimeout = function(callback, delay){ delays.push(delay); timers.push(callback); };
        var location = {pathname:options.path, hostname:options.host};
        var document = {
          querySelector:function(key){ return key === '#dqxnxq2' && options.selected ? {value:options.selected} : null; },
          querySelectorAll:function(){ return []; },
          body:{innerText:options.pageText}
        };
        var window = {webkit:{messageHandlers:{__sleepyBridge:{postMessage:function(message){ result = message.json; }}}}};
        function answer(url, value, wrap) {
          if (options.hangs.some(function(name){ return url.indexOf(name) >= 0; })) return new Promise(function(){});
          if (value === null) return Promise.resolve({ok:false, status:403, json:function(){ return Promise.reject(new Error('not json')); }});
          return Promise.resolve({ok:true, status:200, json:function(){ return Promise.resolve(wrap(value)); }});
        }
        var fetch = function(url, request) {
          calls.push({url:url, body:String((request || {}).body || '')});
          if (url.indexOf('xskcb/xskcb.do') >= 0) {
            now += options.slowMs;
            return Promise.resolve({ok:true, status:200, text:function(){ return Promise.resolve(options.schedule); }});
          }
          if (url.indexOf('jshkcb/jc.do') >= 0) return answer(url, options.periodRows, function(rows){ return {datas:{jc:{rows:rows}}}; });
          if (url.indexOf('getMyTimetables.do') >= 0) return answer(url, options.cells, function(cells){ return {code:'0', datas:{timetables:cells}}; });
          if (url.indexOf('dqxnxq.do') >= 0) return answer(url, [{DM:'2026-2027-1'}], function(rows){ return {datas:{dqxnxq:{rows:rows}}}; });
          return Promise.resolve({ok:true, status:200});
        };
        """)
        context.evaluateScript(script)
        // 正常响应在上一次求值结束时已全部处理；仍没有结果时才让计时到期。
        if context.evaluateScript("result === null")?.toBool() == true {
            context.evaluateScript("timers.splice(0).forEach(function(callback){ callback(); });")
        }
        XCTAssertNil(context.exception?.toString())
        let text = try XCTUnwrap(context.evaluateScript("result")?.toString())
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        return Outcome(payload: payload,
                       calls: context.evaluateScript("calls")?.toArray() as? [[String: String]] ?? [],
                       delays: (context.evaluateScript("delays")?.toArray() as? [NSNumber] ?? []).map(\.intValue))
    }

    func testPeriodsComeFromTheSchoolInOrderWhenThePageShowsFewer() throws {
        let expected = bell.enumerated().map { "\($0 + 1) \($1)" }
        XCTAssertEqual(try execute(periodRows: Array(rows(10).reversed())).periods, expected)
        XCTAssertEqual(try execute(periodRows: rows(10), pageText: "1 08:00~08:45").periods, expected,
                       "网页只显示一部分节次时不能遮住其余节次")
    }

    func testPeriodsShownOnThePageWinWhenEquallyComplete() throws {
        let outcome = try execute(periodRows: rows(2), pageText: "1 08:10~08:55\n2 09:00~09:45")
        XCTAssertEqual(outcome.periods, ["1 08:10-08:55", "2 09:00-09:45"])
    }

    func testPeriodTimesAreNormalizedAndUnusableRowsDropped() throws {
        let outcome = try execute(periodRows: [
            Row(node: "1", start: "8:00:00", end: "8:45:00").json,
            ["DM": "2", "KSSJ": "", "JSSJ": NSNull()] as [String: Any],
            Row(node: "x", start: "09:00", end: "09:45").json,
            Row(node: "100", start: "09:00", end: "09:45").json,
            Row(node: "3", start: "10:45", end: "10:00").json,
            Row(node: "4", start: "10:00", end: "10:00").json,
            NSNull()
        ] as [Any])
        XCTAssertEqual(outcome.periods, ["1 08:00-08:45"])
    }

    func testConflictingBellSchedulesAreDiscardedEntirely() throws {
        let conflicting = rows(10) + [Row(node: "1", start: "08:30", end: "09:15").json]
        XCTAssertEqual(try execute(periodRows: conflicting).periods, [])
    }

    func testRefusedOrHangingPeriodRequestDoesNotFailTheTimetable() throws {
        let refused = try execute(pageText: "1 08:00~08:45")
        XCTAssertEqual(refused.payload["ok"] as? Bool, true)
        XCTAssertEqual(refused.periods, ["1 08:00-08:45"])
        let hanging = try execute(hangs: ["jshkcb/jc.do"])
        XCTAssertEqual(hanging.payload["ok"] as? Bool, true)
        XCTAssertEqual(hanging.payload["data"] as? String, schedule)
        XCTAssertEqual(hanging.delays.sorted(), [4000, 8000])
    }

    /// 桥回调总时限是 20 秒。附加请求必须在脚本开始后 17 秒内结束，余下时间留给读取网页和回传。
    func testSlowPortalLeavesExtraRequestsOnlyTheRemainingTime() throws {
        let slow = try execute(hangs: ["jshkcb/jc.do", "getMyTimetables.do"], slowMs: 16500)
        XCTAssertEqual(slow.payload["ok"] as? Bool, true)
        XCTAssertEqual(slow.delays, [500, 500])
        XCTAssertEqual(try execute(hangs: ["jshkcb/jc.do", "getMyTimetables.do"], slowMs: 18000).delays, [0, 0])
    }

    func testWeeklyTeachersOfTheSameTermAreMergedWithOnlyTheNeededFields() throws {
        let cell: [String: Any] = ["JXBID": "A1", "ZC": 12, "XQ": 2, "JC": 3, "JSM": "教师乙"]
        var full = cell
        full["BJMC"] = "不需要的班级"
        let outcome = try execute(cells: [full])
        XCTAssertEqual(outcome.body("/getMyTimetables.do"), "XNXQDM=2026-2027-1")
        let text = try XCTUnwrap(outcome.payload["data"] as? String)
        let datas = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["datas"] as? [String: Any])
        XCTAssertEqual(datas["timetables"] as? NSArray, [cell] as NSArray)
        XCTAssertEqual((datas["xskcb"] as? [String: Any])?["rows"] as? NSArray, [["KCM": "测试课程"]] as NSArray)
    }

    func testTimetableResponseIsUnchangedWithoutWeeklyTeachers() throws {
        let outcomes = [try execute(), try execute(hangs: ["getMyTimetables.do"]),
                        try execute(cells: [String: Any]()), try execute(cells: [Any]())]
        for outcome in outcomes {
            XCTAssertEqual(outcome.payload["ok"] as? Bool, true)
            XCTAssertEqual(outcome.payload["data"] as? String, schedule)
        }
    }

    func testSeuVariantUsesTheSelectedTermForWeeklyTeachers() throws {
        let outcome = try execute(JwSeuFetchJs.js, periodRows: rows(2), path: "/", host: "ehall.seu.edu.cn",
                                  selected: "2026-2027-2")
        XCTAssertEqual(outcome.payload["ok"] as? Bool, true)
        XCTAssertEqual(outcome.body("/xskcb.do"), "XNXQDM=2026-2027-2")
        XCTAssertEqual(outcome.body("/getMyTimetables.do"), "XNXQDM=2026-2027-2")
        XCTAssertEqual(outcome.periods, ["1 08:00-08:45", "2 08:50-09:35"])
    }
}

final class JwWebViewFetchDeliveryTests: XCTestCase {
    private final class BridgeProbe: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let loaded: XCTestExpectation
        let onMessage: (WKUserContentController, WKScriptMessage) -> Void

        init(loaded: XCTestExpectation,
             onMessage: @escaping (WKUserContentController, WKScriptMessage) -> Void) {
            self.loaded = loaded
            self.onMessage = onMessage
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded.fulfill()
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            onMessage(userContentController, message)
        }
    }

    @MainActor
    private func bridgeResults(cancelAfterAcceptance: Bool) throws -> [String] {
        let loaded = expectation(description: "Local capture page loaded")
        let drained = expectation(description: "Accepted bridge delivery queue drained")
        var results: [String] = []
        let coordinator = WebViewCoordinator(
            school: JwSchoolInfo(sortKey: "T", name: "测试"), desktopUa: false,
            onProgressChange: { _ in }, onUrlChanged: { _ in },
            onHtmlCaptured: { _ in XCTFail("Bridge capture must use its result callback") },
            onCaptureError: { _, hint in XCTFail(hint) },
            onWiseduResult: { results.append($0) })
        let probe = BridgeProbe(loaded: loaded) { controller, message in
            coordinator.userContentController(controller, didReceive: message)
            if cancelAfterAcceptance { coordinator.cancelFetch() }
            DispatchQueue.main.async { drained.fulfill() }
        }
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = probe
        coordinator.webView = webView
        defer {
            coordinator.cancelFetch()
            coordinator.webView = nil
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        webView.loadHTMLString("<!doctype html><html><body>Capture fixture</body></html>", baseURL: nil)
        // 线上机器偶发停顿时, 网页进程启动可能超过 10 秒; 本文件其他页面加载等待
        // (如第 117 行)用的都是 30 秒, 这里改成一致, 避免假失败。
        wait(for: [loaded], timeout: 30)
        coordinator.evaluateFetchWithTimeout("""
        window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify({ok:true,data:'[]'})});
        """, captureId: "adapter-a")
        wait(for: [drained], timeout: 30)
        return results
    }

    @MainActor
    func testAcceptedBridgeResultIsDeliveredWhileCaptureRemainsCurrent() throws {
        let results = try bridgeResults(cancelAfterAcceptance: false)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first.flatMap(JwSgSourceMetadata.object)?["captureId"] as? String, "adapter-a")
    }

    @MainActor
    func testCancellingFetchDropsAnAlreadyAcceptedQueuedBridgeResult() throws {
        XCTAssertTrue(try bridgeResults(cancelAfterAcceptance: true).isEmpty)
    }
}
