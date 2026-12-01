# QZ_APP + BOYA_PP 移植报告 (iOS -> Android v1.0.68 对齐)

工作树: /Users/lingion_k/sleepy-ios-wt/jw-import-audit
涉及文件(全部未 commit):
- Sleepy/ui/screen/imports/JwWebViewLoginScreen.swift (仅 QzAppFetchJs / BoyaPpFetchJs 两个 enum 体)
- SleepyTests/JwQzBoyaFetchV1068Tests.swift (新建测试, pbxproj 注册由主会话预先完成)
- SleepyTests/resources/qzboya-* (新建 fixtures + Android oracle JS 共 28 个, folder reference 不需注册)

## 一、移植了什么

把 Android v1.0.68 的 QZ_APP_FETCH_JS / BOYA_PP_FETCH_JS 运行时文本逐字搬进 iOS 两个 enum,
只做三类机械变换(均为派单文档化的良性差异):
1. 桥接拼写: window.__sleepyBridge.onWiseduResult(JSON.stringify(X)); ->
   window.webkit.messageHandlers.__sleepyBridge.postMessage({json:JSON.stringify(X)});
2. 尾部随之闭合: )); -> )}); (postMessage 对象闭合)
3. Swift 多行字符串转义: 运行时 \s 在源码写 \\s, 共 4 处
   (QZ ApiUrl 尾斜杠正则 \/ 、QZ 周 ^\d+$ 、BOYA cookie \s* 、BOYA weekEnd ^\d+$)

### QZ_APP(强智)行为变化
- 删除 weekNums=[1] 伪造: 教学周列表为空时旧代码只导第 1 周, 新代码按 Android 报
  「未取得完整教学周列表,请进入本学期课表后重试」且 0 次课表请求
- teachingWeek 列表项校验: trim 后须 ^\d+$ 且 1..30, 否则「教学周列表格式异常」
- 周去重: indexOf 去重(fixture 用 16/"16" 混类型重复锁死)
- 逐周结构校验: grid.courses 须为数组, 否则「第 w 周课表结构异常」; 旧 .catch(()=>null) 吞错删除, 任一周失败 fatal
- 业务码收紧: HTTP 401 -> 登录已过期; !ok -> 课表接口 HTTP n; code '401' -> 登录已过期;
  code 非 '1'/'200' -> 课表接口返回异常; 旧代码宽松 == 且无业务码分支
- 成功 payload 不变: {ok:true, data:JSON.stringify({weeks:[完整响应对象]})}

### BOYA_PP(博雅)行为变化
- 新增域名闸: host 须 yjsxt.ysu.edu.cn 或 pathname 以 /pp/ 开头, 否则 0 请求直接报错
- get() 业务码 401: String(j.code)==='401' -> 「登录态已失效,请重新登录研究生平台后再点导入」
- 学期列表须 Array -> 「学期列表结构异常」; 按 currentTerm==='是' 或 termName 匹配;
  多个匹配 -> 「学期选择存在冲突,请重新进入本学期课表」
- maxWeek 严格化: weekEnd trim 后须 ^\d+$ 且 1..30 -> 「学期周数格式异常」, 删除 maxWeek=30 兜底;
  weekEnd 缺失时用起止日期计算, Math.ceil(非含端点) 改 floor+1(含端点), 统一 UTC(T00:00:00Z)
- 逐周 byStudent rows 须 Array -> 「逐周课表结构异常」; 任一周失败 fatal, 旧代码吞错假成功
- 空课表 -> 「课表为空」
- 成功 payload 新键: {ok:true, data:{term,rows}, periods, startDate}
- 新文案全部 JS 内硬编码中文, 未动 Localizable.strings

## 二、parser 契约核对结论

对照 Android v1.0.68 真源(/tmp/android-v1068-JwQzAppParser.kt / JwBoyaPpParser.kt)与 iOS 侧
Sleepy/data/jw/JwQzAppParser.swift / JwBoyaPpParser.swift:
- 契约一致, 两个 parser 均无需改动
- 逐项核对过的点: extractGrids 按 weeks/data 展平、parseClassTime 5 位数字(星期+起始节+结束节)、
  parseWeekSpec 1..30 锚定、weekRuns 连续周合并、extractRows 三种形态兼容、停课/删除课过滤、教师拼接
- 新 fetch payload 的键(ok/data/periods/startDate)与现有 iOS handler
  (handleWiseduResult 消费 ok/data/periods/startDate)完全兼容, handler 无需改动
- JwImportFlow.parseAndAdvance 对 startDate 的消费方式不受影响

## 三、需主会话集中处理的项

1. enum 体之外的陈旧注释与移植后行为矛盾(按范围规则我没动它们):
   - BoyaPpFetchJs 注释块约 1474-1481 行: 仍写「单周偶发失败静默跳过」,
     与新行为(任一周失败整体 fatal)矛盾
   - QzAppFetchJs 前的注释块约 1600-1609 行: 仍写「单周失败静默跳过」, 同样矛盾
   建议改法(两处同型): 把「失败静默跳过」类表述改为「任一周失败则整体中止(与 Android v1.0.68 一致)」,
   并补充教学周列表/学期列表校验与业务码收紧的说明
2. diff 里 -520 / -648 两处 hunk 是主会话此前 YETHAN 审计工作(我开工前就已存在的未提交改动), 不是我改的
3. 测试文件与 fixtures 依赖主会话已完成 pbxproj 注册, 我未触碰 pbxproj

## 四、未验证范围

- 只运行了 JwQzBoyaFetchV1068Tests 这 17 个用例, 全量 SleepyTests 未跑
- 真机/真实学校(燕山大学研究生平台 yjsxt.ysu.edu.cn、强智站点)联调未做,
  网络层真实 Cookie/Token 形态、服务器真实响应字段大小写等未在真实环境核验
- WKWebView 真实登录流程(登录页 DOM)未覆盖, 测试聚焦 fetch JS 本身
- iOS UI 层文案呈现未验证(错误文案经 handler 透传, 呈现逻辑未动)

## 五、测试证据

- RED 基线(/tmp/qzboya-red3.log): Executed 17 tests, with 39 failures — 13 失败 / 4 通过。
  失败项即 Android 收紧行为锁: QZ 去重/非法周项/空列表[1]伪造/结构异常/code500 + BOYA 冲突/非数组/
  非数字周数/越界周数/逐周500/逐周结构/业务401; 旧代码天然通过的 4 项: QZ http401、QZ 缺 token、
  BOYA weekEnd 计数路径、BOYA 域名闸(旧代码本就有)
- GREEN 第一轮(/tmp/qzboya-green.log): 17 用例 1 失败 — 失败的是 testBoyaPpOutOfRangeWeekEndFailsLikeAndroid,
  根因是 fixture qzboya-boya-term-list-bad-weekend-range.json 被早前长输出乱码污染
  (termName 写成了 /scrap 且缺 currentTerm, 学期匹配失败, 报「未找到当前学期」),
  port 后代码与 Android oracle 行为一致(等价断言 assertMatchesAndroid 该轮已通过), 属 fixture 缺陷非移植缺陷
- fixture 修正为 termName 2026-2027-1 / currentTerm 是 / weekEnd 31 后
  GREEN 最终轮(/tmp/qzboya-green2.log): Executed 17 tests, with 0 failures (0 unexpected) in 149.5s,
  GREEN_EXIT=0, 17 条 Test Case passed / 0 条 failed, 全部 17/17 转绿
- 覆盖清单: QZ 7 项(去重+逐周拉取与 Android 逐字节等价含 token 头 qz-jwt 与 5 请求序列、
  非法周项、空列表拒绝伪造第1周、坏结构、业务500、HTTP401、缺令牌 0 请求) +
  BOYA 10 项(weekEnd 计数成功路径含 periods 排序锁与 startDate 2026-09-07、
  含端点日期边界 floor+1=2 周、非数字周数、越界周数31、逐周HTTP500中止、逐周结构异常中止、
  业务401登录态失效、学期列表非数组、双当前学期冲突、平台外域名 0 请求)
- 静态运行时等价检查(/tmp/qzboya-equiv): 两个 enum 单独 swiftc 编译, 运行时文本在
  桥接前后缀归一化后与 Android oracle JS 逐字节相等(QZ equal: true, BOYA equal: true)
- 局部 jsc 复核(/tmp/boya-debug-run*.js, /tmp/qz-debug-run.js): oracle JS 在 JavaScriptCore
  里配微任务泵跑通成功路径, 证实差分测试 harness 本身可靠
- 测试写法: WKWebView + WKURLSchemeHandler fixture 页 + mock fetch(路由数组按序子串匹配,
  请求记录到 window.__sleepyRequests) + 真实生产 JS 注入 + 桥模拟, 参照 JwYethanFetchTests 模式;
  每个用例同时跑生产 enum 与 Android oracle 并做 NSDictionary/NSArray 深等价断言(payload + 请求序列双重等价)
