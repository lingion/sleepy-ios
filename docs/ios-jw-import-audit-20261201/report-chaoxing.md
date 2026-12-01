# CHAOXING (超星) iOS 对齐安卓 v1.0.68 — 交付报告

(2026-12-01 对齐批次第 1 组回传, agent 报告原文落盘; 独立复跑验收见集中收口记录)

**改动文件(全部未 commit, HEAD 仍在 0b9bc87)**

- `Sleepy/ui/screen/imports/JwFetchJs.swift` — 仅 ChaoxingFetchJs enum(旧 266-354 行 → 新 261-414 行), 该文件其余 enum 未动
- `SleepyTests/JwChaoxingFetchV1068Tests.swift` — 空骨架 → 390 行 11 项行为回归
- `SleepyTests/resources/` 新增 8 个夹具: `chaoxing_fetch_android_v1068.js`(安卓 oracle, 从 /tmp/android-v1068-JwWebViewLoginScreen.kt 1633-1774 行 sed 直取, 零转写)、`chaoxing-menu.json`、`chaoxing-grdb.json`、`chaoxing-sdpkkb.json`、`chaoxing-clock.json`(行数据取吉林工商学院 jlbtc 采集包形态)、`chaoxing-querykbxsd.html`、`chaoxing-querykbxsd-multi-selected.html`

## 1. 移植了什么(安卓 v1.0.68 全量)

loginHtml/session 守卫(登录页 HTML 密码框/统一身份认证/会话已过期/session timeout); HTTP 401/403 与业务 code 401/403 → 「登录态已失效, 请重新登录后导入」; success===false → 「教务未返回课表数据」; get() 的 new URL 同源闸 + redirect:'error' + finalUrl 登录路径正则 + allowMissing 404 语义; **xhid 正则放宽到 `[A-Za-z0-9_-]{60,}`**(旧 iOS `[A-Z0-9]{60,}` 拒含小写部署, 本批主修项); liveContext 多帧一致性(主文档+同源 iframe 逐帧 #xhid/#xqdm/#xnxq1 + URL searchParams + 主文档 body 正则, 冲突 → 「课表页面的学生、校区或学期信息不一致, 请重新选择后导入」零请求拒绝); 采集结束 sameContext 复查(→「采集期间页面或学期已改变, 请重新导入」); 可选元数据 4s 超时; 旧版入口回退(queryKbForXsd + DOMParser, 多选学期 → 「课表页存在多个已选学期」; sdpkkbList 先 /pkgl/xskb/ 再 /xsd/pkgl/xskb/ 双形态); periods 键名 {node,start,end}。

## 2. 故意保留 iOS 更优行为及理由

无行为分叉。唯一刻意差异是 finish() 一行桥拼写(派单规定的良性差异): `window.__sleepyBridge.onWiseduResult(JSON.stringify(payload))` → `window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify(payload)})`。机械 diff 证明: 142 行中仅此 1 行不同, 其余逐字一致(含运行时正则形态 `\/`、`\b`、`\s` 逐字符相等——跨语言 invariant 满足)。移植是脚本机械生成(反斜杠按 Swift 规则翻倍), 非手抄。scopeJwFetchScript 包裹兼容: 移植件中该桥子串仅出现 1 次(finish 行), 包裹替换语义成立。

## 3. payload 契约核对结论

回传 `{ok, err|data(String), periods}`; data 内层 JSON `{xnxq, dqzc, rows, periods}` 与安卓完全一致。**iOS handler(JwWebViewLoginScreen.swift 631-636)本就读 `p["node"]/p["start"]/p["end"]`, 与移植后 periods 键名直接兼容, 无需改 handler**。附带发现: 旧 iOS JS 发的是 `{node,kssj,jssj}`, handler 读不到 start/end → 作息时间被静默丢成空串, 本次移植顺带修复该隐性 bug。Parser `JwChaoxingParser.swift` 消费 rows 字段(kcmc/xjc/djc/xingqi/rqxl/zcstr/zc/tmc/croommc/xqmc)契约不变, 未改。

## 4. 需主会话集中处理的项

无 handler/parser 配套 diff 需求。仅两条情报: ① 第一次 RED 构建被并行 agent 的 `SleepyTests/JwQzBoyaFetchV1068Tests.swift:402` 编译错误("Argument 'termFile' must precede argument 'host'")打断, 重试时对方已修复, 非本组问题; ② 测试文件是从已验证的 JwYethanFetchTests 头部机械拷贝 + 分块追加构建的(生成大文件时出现三次内容损坏均已当场修复并全文复查), 最终文件已通过完整构建与 11/11 运行验证。

## 5. 未验证范围

真实学校(吉林工商学院)线上登录导入未验(全部为 WKWebView + scheme 夹具 + mock fetch 的行为级验证, 同 JwYethanFetchTests 模式); 真实跨域 iframe、真实重定向、HttpOnly cookie 场景未覆盖; scopeJwFetchScript 生产包裹路径未直接单测(测试按既有模式注入裸脚本)。

## 6. 测试证据(全部真实跑, 模拟器 sleepy-chaoxing, Xcode 14.3.1)

命令: `xcodebuild test -project /Users/lingion_k/sleepy-ios-wt/jw-import-audit/Sleepy.xcodeproj -scheme Sleepy -destination 'platform=iOS Simulator,name=sleepy-chaoxing' -only-testing:SleepyTests/JwChaoxingFetchV1068Tests -derivedDataPath /tmp/dd-chaoxing CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`

- **RED**(旧 iOS 代码, 日志 /tmp/red2-chaoxing.log): `Executed 11 tests, with 39 failures (0 unexpected)`, `exit=65`, 11/11 全红。代表性分叉: 401 场景旧代码报 `Error: 课表为空: 请先在教务里打开"我的课表"页再导入` ≠ 安卓 `登录态已失效, 请重新登录后导入`; 登录页 HTML 场景旧代码误报 `ok:false→true` 成功路径; 空课表文案 `课表为空: ...` ≠ `课表为空或响应格式无效, 请先打开我的课表后导入`; 一致性与复查守卫旧代码完全缺失。
- **GREEN**(移植后, 日志 /tmp/green-chaoxing.log): `Executed 11 tests, with 0 failures (0 unexpected)`, `exit=0`, 11/11 全绿。含 iOS 与安卓 oracle 同 harness 下 payload 与请求序列逐项相等断言(NSDictionary/NSArray 全等)、sdpkkbList 参数逐项校验、JwChaoxingParser 课程数断言。

保真核对: 移植件反斜杠还原后与 `chaoxing_fetch_android_v1068.js` 逐行 diff = 1 行(桥拼写), 行数 142=142。
