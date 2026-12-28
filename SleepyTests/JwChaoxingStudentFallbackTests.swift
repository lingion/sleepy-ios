// JwChaoxingStudentFallbackTests.swift — 超星学生端导入回退场景锁（安卓 #590 43e56822c）。
//
// 根因：教师端课表接口 queryKbForGrdb 对学生账号回 HTTP 400 "Student Access
// Denied"，旧脚本把这当普通失败直接报错，不会继续尝试带 /xsd 的学生端接口。
// 修复：get() 识别 denied（响应体含 "student access denied" 的 400）、
// firstAvailable() 依次尝试候选根路径、denied 时把学生端根路径
// /xsd/pkgl/xskb 排到候选最前。普通 400（非 denied）仍按错误处理。
//
// 本文件不复用 JwChaoxingFetchV1068Tests 的跨语言(iOS vs 安卓 v1.0.68 夹具)一致性
// 断言机制——那套 harness 的 mock fetch 按接口名路由, 不区分 /pkgl/xskb 与
// /xsd/pkgl/xskb 两个根路径, 测不出本次新增的"拒绝后改走哪个根"行为；这里用一个
// 更简单、按完整路径前缀路由的独立 mock, 直接对本端生产脚本(ChaoxingFetchJs.js)
// 做场景断言。

import XCTest
import WebKit
@testable import Sleepy

final class JwChaoxingStudentFallbackTests: XCTestCase {

    private struct FixtureLoadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class Page: NSObject, WKURLSchemeHandler {
        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            let bytes = Data("<!doctype html><html><body></body></html>".utf8)
            urlSchemeTask.didReceive(URLResponse(url: urlSchemeTask.request.url!, mimeType: "text/html",
                expectedContentLength: bytes.count, textEncodingName: "utf-8"))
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
        init(loaded: XCTestExpectation, completed: XCTestExpectation) { self.loaded = loaded; self.completed = completed }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { settleLoad() }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            settleLoad(failure: "didFail: \(error as NSError)")
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            settleLoad(failure: "didFailProvisionalNavigation: \(error as NSError)")
        }
        private func settleLoad(failure: String? = nil) {
            if let failure, loadFailure == nil { loadFailure = failure }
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

    private func jsStringLiteral(_ value: String) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: [value])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8)).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    /// routes: 路径子串 → (text, status)，按数组顺序匹配第一个子串命中的路由；
    /// 未命中一律 reject（脚本会按"教务请求失败"处理，便于发现 mock 没覆盖到的请求）。
    private func run(bodyHtml: String, routes: [(substring: String, text: String, status: Int)]) throws -> ([String: Any], [String]) {
        let loaded = expectation(description: "Fixture page loaded")
        let completed = XCTestExpectation(description: "Production script returned its bridge result")
        let probe = Probe(loaded: loaded, completed: completed)
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(Page(), forURLScheme: "sleepy-chaoxing-fb")
        configuration.userContentController.add(probe, name: "__sleepyBridge")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = probe
        defer {
            webView.stopLoading()
            configuration.userContentController.removeScriptMessageHandler(forName: "__sleepyBridge")
        }
        let fixtureURL = try XCTUnwrap(URL(string: "sleepy-chaoxing-fb://jwxt.example.edu/portal/home"))
        webView.load(URLRequest(url: fixtureURL))
        let loadResult = XCTWaiter.wait(for: [loaded], timeout: 30)
        guard loadResult == .completed, probe.loadFailure == nil else {
            throw FixtureLoadError(message: "Fixture load failed: \(loadResult) \(probe.loadFailure ?? "")")
        }

        var routesJS = "["
        routesJS += try routes.map { route in
            "{sub:\(try jsStringLiteral(route.substring)),text:\(try jsStringLiteral(route.text)),status:\(route.status)}"
        }.joined(separator: ",")
        routesJS += "]"

        var fixture = "document.body.innerHTML = \(try jsStringLiteral(bodyHtml));\n"
        fixture += "window.__fbRequests = [];\n"
        fixture += "window.__fbRoutes = \(routesJS);\n"
        fixture += "window.fetch = function(url, options) {\n"
        fixture += "  var u = String(url);\n"
        fixture += "  window.__fbRequests.push(u);\n"
        fixture += "  for (var i = 0; i < window.__fbRoutes.length; i++) {\n"
        fixture += "    var r = window.__fbRoutes[i];\n"
        fixture += "    if (u.indexOf(r.sub) >= 0) {\n"
        fixture += "      return Promise.resolve({ok:r.status>=200&&r.status<300, status:r.status, url:u,\n"
        fixture += "        text:function(){return Promise.resolve(r.text);}});\n"
        fixture += "    }\n"
        fixture += "  }\n"
        fixture += "  return Promise.reject(new Error('Unmocked request: ' + u));\n"
        fixture += "};\n"

        let evaluated = expectation(description: "Script evaluated")
        webView.evaluateJavaScript(fixture + "\n" + ChaoxingFetchJs.js) { _, error in
            XCTAssertNil(error, "注入生产脚本失败: \(String(describing: error))")
            evaluated.fulfill()
        }
        wait(for: [evaluated, completed], timeout: 10)
        let payload = try XCTUnwrap(probe.payload)
        let readRequests = expectation(description: "Read requests")
        var requests: [String]?
        webView.evaluateJavaScript("window.__fbRequests") { result, error in
            XCTAssertNil(error); requests = result as? [String]; readRequests.fulfill()
        }
        wait(for: [readRequests], timeout: 10)
        return (payload, try XCTUnwrap(requests))
    }

    /// 主文档已带学期下拉（#xnxq1）与合法 xhid，liveContext 直接可用，不需要再抓旧版课表页。
    private let xhid = String(repeating: "a1B2", count: 16)   // 64 位, 满足 {60,} 正则
    private var mainDocWithContext: String {
        """
        <input type="hidden" id="xhid" value="\(xhid)" />
        <input type="hidden" id="xqdm" value="01" />
        <select id="xnxq1"><option value="2026-2027-1" selected="selected">2026-2027-1</option></select>
        """
    }

    private let menuRoute = (substring: "/api/getMenuList", text: #"{"jsxq":{}}"#, status: 200)
    private let clockRoute = (substring: "/api/getZclistByXnxq", text: #"{"data":{}}"#, status: 200)
    private let successRows = #"[{"id":1}]"#

    func testStudentDeniedByStaffEndpointFallsBackToStudentRootFirstAndSucceeds() throws {
        let (payload, requests) = try run(bodyHtml: mainDocWithContext, routes: [
            menuRoute, clockRoute,
            (substring: "/pkgl/xskb/queryKbForGrdb", text: "Student Access Denied", status: 400),
            (substring: "/xsd/pkgl/xskb/sdpkkbList", text: successRows, status: 200),
            // 若脚本仍先试教师端学生名单接口(未按 denied 调整候选顺序), 这里会命中并在断言里暴露。
            (substring: "/pkgl/xskb/sdpkkbList", text: #"{"code":403}"#, status: 403),
        ])
        XCTAssertEqual(payload["ok"] as? Bool, true, "被教师端拒绝后应能回退到学生端接口成功导入")
        let sdpRequests = requests.filter { $0.contains("sdpkkbList") }
        XCTAssertEqual(sdpRequests.count, 1, "命中学生端接口后不应再尝试教师端路径")
        XCTAssertTrue(try XCTUnwrap(sdpRequests.first).contains("/xsd/pkgl/xskb/sdpkkbList"),
            "教师端拒绝(denied)时应把学生端根路径排到候选最前")
    }

    func testOrdinaryBadRequestOnStaffEndpointStillSurfacesAsError() throws {
        let (payload, _) = try run(bodyHtml: mainDocWithContext, routes: [
            menuRoute, clockRoute,
            // 普通 400（响应体不含 "Student Access Denied"）不应被当成"该走学生端"的信号。
            (substring: "/pkgl/xskb/queryKbForGrdb", text: "Bad Request", status: 400),
        ])
        XCTAssertEqual(payload["ok"] as? Bool, false, "普通 400 仍应按错误处理，不应静默回退成功")
    }

    func testSessionExpiredLoginPageStillPromptsReLogin() throws {
        let (payload, _) = try run(bodyHtml: mainDocWithContext, routes: [
            menuRoute, clockRoute,
            (substring: "/pkgl/xskb/queryKbForGrdb", text: """
                <html><head><title>统一身份认证</title></head><body>
                <form><input type="password" name="pw"/></form><p>会话已过期, 请重新登录</p></body></html>
                """, status: 200),
        ])
        XCTAssertEqual(payload["ok"] as? Bool, false)
        let message = try XCTUnwrap(payload["err"] as? String)
        XCTAssertTrue(message.contains("登录态已失效"), "登录过期仍应提示重新登录，而不是被当成教师端拒绝回退: \(message)")
    }
}
