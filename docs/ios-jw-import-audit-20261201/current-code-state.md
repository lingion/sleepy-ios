# 修复后代码状态 — iOS 教务导入审计 (2026-12-01)

  基于最新远端 origin/master 0b9bc87 (fix(edit) 改组色提交), 分支 fix/ios-jw-import-audit。

## SWJTU / YETHAN — 栟因与修复

### 根因 (实证)

iOS 端 `YethanFetchJs.js` (Sleepy/ui/screen/imports/JwFetchJs.swift) 停留在 9 月
v1.0.60 时期的实现, 与 Android v1.0.67 已经修复的版本存在行为漂移:

1. 只读 localStorage.getItem('ytoken')。逐专平台的 JWT 实际只在 Cookie 里
   (Android 端 2026-10-08 诊断包实锤: storage.json 全空, 同刻平台自身请求带有效 JWT
   却无 JS 干预, 只能是 Cookie 自动携带), localStorage 为空时旧 iOS 脚本直接
   return "未取到登录凭据, 请先登录逐专平台后再点导入"。cookie-only 登录的设备上
   课表请求从未发出。这就是西南交大同学 iOS 导入失败、Android 成功的根因。
2. 无业务码区分 (401/A0230/A0422 与登录页返回 HTML 的 unknown 分支), 失败文案
   一律"未取到登录凭据", 用户无法自救。
3. 无 yethanConfigCode 回传, config 接口业务失败会静默放行, 节次时间静默缺失。
4. 无官方 13 节作息兜底。

### 修复内容

`JwFetchJs.swift` 的 `YethanFetchJs.js` 与 Android v1.0.67 的 YETHAN_FETCH_JS
行为对齐:

1. token 读取顺序改为 cookie 优先, localStorage 兜底; 取不到 token 不再阻断请求,
   照常发请求靠 credentials:'include' 自动携带同源 Cookie, 用接口业务码判定登录态。
2. 业务码区分: 401/A0230/A0422 报"登录态已过期"; 无 code (接口返回登录页 HTML)
   走 loginHint 区分微信扫码页与账号密码页。
3. 回传 yethanConfigCode 供诊断。
4. `JwWebViewLoginScreen.swift` YETHAN 分支: periods 为空时先吃 yethanConfig 的
   termLessonStr (JwYethanPeriods.from(config:)), 再退官方通知的标准 13 节作息
   (JwYethanPeriods.fallback), 并弹"已使用标准作息兜底"提示。原实现只在 data 为
   字典时才消费 config, 否则静默丢弃。

### 测试 (SleepyTests/JwYethanFetchTests.swift, 4 个用例)

WKWebView 集成测试, 用 WKURLSchemeHandler 起本地夹具页, mock fetch, 真跑生产 JS,
与 Android v1.0.67 原文夹具 (SleepyTests/resources/yethan_fetch_android_v1067.js)
做行为等价断言:

1. cookie-only token: iOS 脚本与 Android 夹具的 payload 与请求列表逐项相等,
   发出 2 个请求, ytoken 头携带 cookie 值, 课表解析出 98 门课。
2. 无 token (HttpOnly 情形): 照常发出 2 个请求, 不发 ytoken 头, 与 Android 一致。
3. 失效码 A0230 与登录页 (无 code) 分别报对应诊断文案。
4. config 业务码 00000 回传 yethanConfigCode。

红测阶段: 旧脚本实现下 cookie-only 用例失败 (零请求, 报"未取到登录凭据"),
确认测试锁住根因。修复后 2026-12-01 11:29 重跑聚焦测试:
`JwYethanFetchTests` 4 个用例 0 失败, `** TEST SUCCEEDED **`, exit 0
(日志 /tmp/yethan-green.log, xcresult /tmp/sleepy-ios-yethan-red/Logs/Test/)。

## 其余协议 — 状态

比对已完成两轮: 第一轮对本地旧检出 (后证实为过时 feature 分支 c3942679),
第二轮对线上真基线 v1.0.68 (b0667c896)。终版裁决: 11 个协议一致 (含本次修复的
YETHAN 与逐字符闭环的 EAMS5_AHU), 6 个协议 iOS 落后真基线 (ZF_NEW/CHAOXING/
QZ_APP/BOYA_PP/WHUT/CLASSIC_EAMS), 细节与触发输入见 findings.md 第三节,
逐协议对照见 protocol-matrix.md。1064 族脚本内容与 WHUT/QZ_APP parser 侧
未比对, 如实记入 findings.md 第六节未覆盖范围。
