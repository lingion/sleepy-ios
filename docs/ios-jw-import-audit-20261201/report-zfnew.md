# ZF_NEW(新版正方) iOS 对齐安卓 v1.0.68 — 交付报告

(2026-12-01 对齐批次第 5 组回传, agent 报告原文落盘; 独立复跑验收见集中收口记录)

## 一、移植了什么

`Sleepy/ui/screen/imports/JwZfNewFetchJs.swift` 全量重写为 274 行(40 行对齐说明头注 + 229 行 JS 体)。JS 体从安卓 /tmp/android-v1068-JwZfNewFetchJs.kt 机械移植, roundtrip 验证输出 "ROUNDTRIP-IDENTICAL: port body == Android baseline modulo bridge+escapes", 即除桥拼写 2 行和 6 条正则转义外逐字节一致。

**行为 1, 被动捕获主路径(jwgl.qdc.edu.cn 全量修复)**: 新增 PASSIVE_CAPTURE_HOSTS = ['jwgl.qdc.edu.cn'] 与 isPassiveCaptureHost。命中时脚本直接读 captureRecordedTimetable(null) 后 return: 成功则 ok, 失败则 fail('NOT_ON_TIMETABLE', '请在学生课表页点击查询, 按页面提示完成验证, 等课表显示后再导入')。全程不发任何 fetch。这修掉了 iOS 旧版对 qdc 重发 fetch 必被该校校验机制拒绝、再误报"会话已过期"导致全量不可用的问题。

**行为 2, captureRecordedTimetable 记录复用兜底, 三个消费点**: 主 POST 响应非 JSON 时兜底; kbList 缺失时兜底; kbList 为空数组时直接 ok 且 emptySemester=true(不兜底, 与安卓分支拆分一致)。筛选链完整移植: source=xhr, frame 两层(top 先、frame 后), method=POST, 同 origin 且 pathname 含 /kbcx/xskbcx_cxXsgrkb.html, URLSearchParams(requestBody) 里 kzlx 存在且不为 ck 则跳过, xnm/xqm 精确匹配(targetTerm 优先、DOM #xnm/#xqm 兜底), OPTIONAL_FILTER_FIELDS(xsdm/kclbdm/kclxdm)逐项匹配, 然后从新到旧扫: 第一条参数匹配的记录 status 不为 200 就直接 return null 不翻更旧的记录。findKbList(深度 5 递归)从安卓原样移植。

## 二、故意保留的 iOS 形态(桥接差异, 良性)

唯一差异是桥调用拼写: window.__sleepyBridge.onWiseduResult(JSON.stringify({...})) 改为 window.webkit.messageHandlers.__sleepyBridge.postMessage({json: JSON.stringify({...})}), 括号收尾相应变化, payload 内容字节不变。生产链路 scopeJwFetchScript(JwFetchBudget.swift)会把该调用替换为 __sleepyCaptureBridge(JSON 校验加 captureId 注入)再转发真 handler, 包裹链保持完整。除此之外与安卓无任何差异。

## 三、payload 契约核对

失败 {ok:false, kind, err, format:'zf_new'}, 成功 {ok:true, data, xnm, xqm, emptySemester, format:'zf_new'}, data 为 JSON.stringify({kbList:[...]}) 字符串。键与安卓 v1.0.68 完全一致。消费端只读核对: JwImportViewModel.swift:546 parseZfNewBridgeResult 消费 format=='zf_new' 加 data 非空白; JwWebViewLoginScreen.swift:615 handleWiseduResult 只消费通用键, 与安卓同构, handler 不需要配套改动。JwDiagnosticJs.swift 的记录字段(source/frame/method/url/requestBody/responseBody/status)与安卓诊断脚本同构, 不需要改动, 未改。Jw1064CaptureScripts.swift:1383 shouldUseZfNewFetch 路由已对齐, 未改。6 条正则(http hex、optRe、valueMatch、selected、xnm select、xqm select)Swift 三引号运行时形态与 Kotlin raw string 运行时形态逐字符相等, 由 testRegexLiteralsMatchAndroidRuntimeForms 锁定。

## 四、需主会话处理项

无 handler 或跨文件的精确 diff 需要集中处理。唯一非阻塞建议已由主会话当场复核关闭: iOS 生产链路 JwWebViewLoginScreen.swift 804 行以 atDocumentStart + forMainFrameOnly:false 注入 DiagNetworkInstallJs(早于任何页面脚本), 829/848 行每跳重装, 与安卓 WebViewLoginScreen.kt 1036/1045 语义一致, 被动捕获依赖的记录不会因安装时机缺失。无需代码改动。

## 五、未验证范围

真实 jwgl.qdc.edu.cn 端到端(需真实账号与真实校验机制, 测试以 WKWebView + WKURLSchemeHandler + mock fetch + 安卓基准 JS 的双平台对拍替代); JwNewZfParser 解析层内部逻辑(只核对了 data 契约喂入, 未改); 并行 agent 正在改的 JwWebViewLoginScreen.swift 与 JwFetchJs.swift 的最终合并态(测试在当前树上真实跑过, 合并后由主会话统一重跑)。

## 六、测试证据(全部真实跑)

红场 /tmp/red-run4.log, EXIT=65, Executed 13 tests, 10 failed / 3 passed。10 个失败中 8 个是真实红(qdc 被动捕获仍重发 fetch 1 次应为 0 次、SESSION_EXPIRED 应为 NOT_ON_TIMETABLE、三个兜底消费点全部缺失、wiring 断言缺失), 2 个(testNormalFetchPathUnchanged、testLoginSniffStillFallsFastWithoutFallback)是当时夹具 bug(__postBody JSON 数组未加 [0] 解包, 登录嗅探永远为 false)所致, 修正后这两条对旧代码也应绿, 属"行为不变"类测试。

绿场 /tmp/green-run2.log, EXIT=0, ** TEST SUCCEEDED **, Executed 13 tests, with 0 failures (0 unexpected) in 57.778 seconds。13 用例: qdc 被动捕获复用已验证记录且 0 fetch、无记录时给引导且 0 fetch、学期字段缺失即引导、kzlx 非 ck 记录跳过、最新匹配记录非 200 阻断复用不翻旧、frame 记录下探、解析失败兜底、kbList 缺失兜底、常规路径不变、空课表语义不变、登录嗅探快速失败不受兜底影响、诊断记录消费 wiring、6 正则运行时不变量。双平台 runPair 对拍剔除 captureId 后 NSDictionary 全等, 夹具基准 SleepyTests/resources/zf_new_fetch_android_v1068.js 为安卓运行时形态字节级备份(node --check 通过)。

## 七、改动清单(树上, 全部未 commit)

Sleepy/ui/screen/imports/JwZfNewFetchJs.swift(重写)、SleepyTests/JwZfNewFetchV1068Tests.swift(新增 13 用例)、SleepyTests/resources/zf_new_fetch_android_v1068.js、zf_new_kblist.sample.json、zf_new_reject_html.sample.html(新增)。JwDiagnosticJs.swift 只读核对未改。未 commit、未 push、未 tag, 未动 pbxproj、Localizable.strings、JwWebViewLoginScreen.swift 及任何禁改文件。
