# CLASSIC_EAMS(经典正方) iOS 与安卓 v1.0.68 合并式对齐 — 交付报告

(2026-12-01 对齐批次第 6 组回传, agent 报告原文落盘; 独立复跑验收见集中收口记录)

工作树 /Users/lingion_k/sleepy-ios-wt/jw-import-audit (分支 fix/ios-jw-import-audit), 全部改动保持未 commit。最终测试: 新套件 13/13 绿, 既有回归锁 5/5 绿。

## 1. 合并了什么

1. **南开 host 子串匹配**: 旧 iOS 严格相等 (`hostname !== 'eamis.nankai.edu.cn'`), WebVPN 改写域名 (eamis.nankai.edu.cn.webvpn.nankai.edu.cn) 必败 (停在门户提示、零请求); 新代码 `hostname.indexOf('eamis.nankai.edu.cn') < 0` 与安卓 `location.hostname.match(/eamis\.nankai\.edu\.cn/)` 同判。红: 旧代码报「请先在门户进入教务管理→我的课表页面后再点导入」零请求; 绿: 与安卓同夹具 payload 与请求序列逐项相等。
2. **候选 POST fail-continue**: 旧 read() 对首候选 !response.ok 抛错致整体失败; 新 probe() 模式逐项判定 (登录指纹命中止; !ok 跳次候选; 密码框止; 有课表立即成功; 其余跳次候选), 全部耗尽才报「教务页未返回课表数据」。红: 旧代码 "Error: 教务服务器返回 HTTP 404"; 绿: 404 跳次候选成功, 与安卓 parity 全等。
3. **enableFetch 分发闸**: JwWebViewLoginScreen.swift 499-504 加 `&& school.enableFetch` (与安卓 kt 794 同闸), 关闭时落帧捕获。
4. **两处过时注释修正**: BoyaPp (1479-1480) 与 QZ (1608) 的「单周失败静默跳过」改「任一周失败即整体中止 (Promise.all 短路)」, 与移植体实际行为及安卓 v1.0.68 (QZ_APP 1787-1866, BOYA_PP ~1953-1961) 一致。

## 2. 保留的 iOS 优势 (全部锁绿)

深度 8 选帧 (安卓一层)、宽登录指纹 (`/authserver/`、`/cas/login` 两个中止测试)、response.ok 检查、密码框检测、已含课表免冗余 POST、20 秒超时与取消令牌。

## 3. enableFetch 闸调查结论

schools.json (4140 校) 中 classic_eams 共 62 校; enableFetch=true 仅 2 校 (南开大学 eamis.nankai.edu.cn, 宁波城市职业技术学院 webvpn.nbcc.edu.cn/login); 其余 60 校闸后落帧捕获。通路走查可达: selection() 对 classic_eams 返回 nil → 12 个协议分支逐个 fall-through → shouldUseZfNewFetch hex 检查 (与安卓同序, 抽样马鞍山师范 WebVPN 尾径非纯 hex 不会被截走) → captureWithRetry → onHtmlCaptured → JwClassicEamsParser (registry 254 行)。结论: 闸改无回退风险。

## 4. payload 契约核对

成功 `{ok:true, data:<html>, periods:[]}` / 失败 `{ok:false, err:<msg>}`; 桥接拼写 `window.webkit.messageHandlers.__sleepyBridge` 出现且仅一次 (契约测试锁定); handleWiseduResult → onHtmlCaptured → parser 零改动, 无配套 diff 需要。

## 5. 需主会话集中处理的项

无。改动清单: JwClassicEamsFetch.swift (头注释、probe()/sessionExpired()、候选链逐项判定、entry 链同 probe()、host 闸子串化、passwordRe 顶层化; 接口签名与常量未动); JwWebViewLoginScreen.swift 仅三处授权点位; 新增测试文件 (13 测试) 与 3 个夹具资产 (安卓 v1.0.68 运行时脚本逐字 sed 落盘 2319-2428 行、nankai-entry-page.html、nankai-course-table-action.html)。备案观察: JwClassicEamsParser 仍是 v1.0.64 双胞胎形态, 本组范围内无需改动。

## 6. 未验证范围

View 层闸的运行时行为 (UI 层单测不可达, 一行布尔短路走查确认); 真实南开 WebVPN 端到端 (夹具仿真覆盖协议层); 60 校逐校帧捕获回归 (走查确认可达, 未逐校实测); 本树其他组未提交文件归其他组验证 (联合编译通过)。

## 7. 测试证据

命令 (逐字): `xcodebuild test -project /Users/lingion_k/sleepy-ios-wt/jw-import-audit/Sleepy.xcodeproj -scheme Sleepy -destination 'platform=iOS Simulator,name=sleepy-qzboya' -only-testing:SleepyTests/JwClassicEamsFetchV1068Tests -derivedDataPath /tmp/dd-classic CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`。关键输出: `Executed 13 tests, with 0 failures (0 unexpected) in 63.986 seconds`、`** TEST SUCCEEDED **`。13 测试含 4 个 iOS 与安卓双脚本 parity (payload 加请求字典全等): WebVPN host 自动进入、直连 host 自动进入、首候选 404 跳次候选、首候选即成功跳冗余 POST; 另有耗尽语义、零 POST 短路、二层嵌套帧深度 8、authserver/cas/密码框/入口重定向四个中止闸、桥接契约。回归锁: 同命令换 `-only-testing:SleepyTests/JwClassicEamsRegressionTests` → `Executed 5 tests, with 0 failures`、`** TEST SUCCEEDED **`。

## 8. 附注: 红绿过程 harness 事故 (已修复, 与生产代码无关)

夹具 jsonLiteralString 原样内插 JSONSerialization 数组包装 `["x"]`, entry spec 字段变成 truthy 数组, mock 的 `entry.url || u` 永远取中数组, `new URL(array)` 强转空串抛 TypeError, entry 动线在夹具内全灭; 已剥壳修复。这解释了红相阶段「安卓同夹具成功而 iOS 抛 TypeError」的表观矛盾 (安卓脚本用 location.origin 拼接 endpoint, 不消费 response.url), 不构成生产行为差异。嵌套帧测试改用真实同源 URL 帧树加就绪轮询 (about:blank/srcdoc 的 origin 是 "null" 必被同源闸拒)。三个临时诊断探针测试已删除。
