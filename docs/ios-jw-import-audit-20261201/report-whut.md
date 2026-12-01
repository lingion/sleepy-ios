# WHUT(武汉理工) iOS 对齐安卓 v1.0.68 — 移植报告

(2026-12-01 对齐批次第 2 组回传, agent 报告原文落盘; 独立复跑验收见集中收口记录)

分支 fix/ios-jw-import-audit, 工作树 /Users/lingion_k/sleepy-ios-wt/jw-import-audit, 本组改动全部保持未 commit(HEAD 仍为 0b9bc87)。

## 1. 移植了什么

只改一个生产文件的一个区域: `Sleepy/ui/screen/imports/JwFetchJs2.swift` 的 `WhutFetchJs` enum(现第 19-122 行)。用 python 从安卓 v1.0.68 线上源(JwWebViewLoginScreen.kt 的 WHUT_FETCH_JS raw string)机械化提取, 机械替换桥拼写后整体替换:

- 删除 JS 端 applyMap 换算(旧 iOS 在 JS 里把 DM 14 改写为 "11", 造成晚课全错位; 新 JS 原样透传原始 DM)。
- payload 增加 `sleepyWhutSectionMap`: `{ok, data:JSON.stringify(k + sleepyWhutSectionMap), periods:[]}`, map 骑在 data 字符串里; 换算唯一责任归 native parser。
- 新增 legacyFrame(depth 小于等于 8)找 `#xqkb .table-class-even` 旧版页面, 检查在 hostname 守卫之前, 命中即回传整页 HTML, 不发 fetch。
- 链路不变: changeAppRole.do(失败吞掉) → currentUser.do → jcjcx.do(MC 含"节"计数, 低于 10 回落 fallbackMap) → cxxszhxqkb.do 主通道(空则 cxxskcb.do 兜底)。
- 保真证明: 拼接后 Swift 多行字面量按缩进剥离加转义还原为运行时文本, 与"安卓原文 + 机械桥拼写替换(onWiseduResult(JSON.stringify( 换 postMessage({json:JSON.stringify(, `}));` 换 `})});`)"逐字节相等(6 个调用点); WHUT 区域之外的文件头尾与移植前快照 /tmp/jwfetchjs2-before.swift 逐字节一致, Eams5FetchJs/Eams5AhuFetchJs/BjtuFetchJs 零改动; 外部引用仅 JwWebViewLoginScreen.swift:536 一处 `WhutFetchJs.js`, 接口未变。

测试侧新增: SleepyTests/JwWhutFetchV1068Tests.swift(13 条用例)与 6 个夹具 SleepyTests/resources/whut-*.json 与 whut-legacy-table.html。

## 2. parser 双向比对结论

**iOS Sleepy/data/jw/JwWhutParser.swift 已完全对齐安卓 v1.0.68 JwWhutParser.kt, parser 侧零改动。** 比对项: dynamicSections 解析 sleepyWhutSectionMap(30-36/79 行)与安卓过滤链(toIntOrNull + 大于 0 + 1..366)一致; SECTION_DM_TO_NODE 静态表(1..5→1..5, 8→6, 9→7, 10→8, 11→9, 12→10, 14→11, 15→12, 16→13, 6/7/13 缺位、表外原值直通)一致; legacy HTML 路径不换算一致; EXPLICIT_SCHEDULE_RESOURCE_BOUND 双端 366 一致; confidence 阶梯 96/95/90/90/80/100/0 一致; matchedFeatures 四条附加一致; 双别名 cxxszhxqkb 优先一致; jw1064Integer 与 Kotlin toIntOrNull 传输语义一致。6 个 parser 测试在移植前就全绿, 审计缺口"WHUT parser 侧未比对"由本轮测试关闭。

## 3. 故意保留 iOS 更优行为及理由

无。所有行为差异都按安卓 v1.0.68 收敛。记录一条双端已知良性差异(共享基类 JwWiseduParser, 禁改文件): 映射后 startNode 大于 endNode 的行, 安卓整行丢弃(JwWiseduParser.kt 第 69 行 continue), iOS 收敛保留(JwWiseduParser.swift 第 94 行 max)。只在对抗性构造下可观察, 真实数据不触发, 留给主会话裁决。

## 4. 需主会话集中处理的项(含精确 diff)

**无。** handleWiseduResult 双端都把 data 字符串不透明传给 parser 注册表, sleepyWhutSectionMap 骑在 data JSON 里, iOS 现行 handler 无需任何配套改动。scopeJwFetchScript 包裹结构未动。需主会话知晓的两条非阻塞项:
1. 上述共享基类 clamp 与 drop 差异, 仅记录。
2. 工作树共享: git status 里 Sleepy.xcodeproj/project.pbxproj、Localizable.strings 五语、JwFetchJs.swift、JwWebViewLoginScreen.swift、JwZfNewFetchJs.swift 的修改是并行组的改动, 不是本组所为; 本组只动了 JwFetchJs2.swift、SleepyTests/JwWhutFetchV1068Tests.swift、SleepyTests/resources/whut-* 六件。

## 5. 未验证范围

- 真实站点人工导入流未跑(任务范围为 xcodebuild 测试自证)。
- dm 小于等于 0 键的"整条剔除"严格证明不可经共享契约观察(观察它必须查 dm=0 本身, 会撞上共享基类 clamp/drop 分歧); 测试锁到惰性层级, 安卓侧同形过滤已源码比对确认。
- 混合态(动态 map 部分键有效部分键超界)不可单断言跨端锁定(双端基类行为相反), 已在测试注释说明。
- 夹具为安卓测试同款构造数据, 非真实账号采集包。

## 6. 测试证据

验证命令(红绿同一): `xcodebuild test -project /Users/lingion_k/sleepy-ios-wt/jw-import-audit/Sleepy.xcodeproj -scheme Sleepy -destination 'platform=iOS Simulator,name=sleepy-whut' -only-testing:SleepyTests/JwWhutFetchV1068Tests -derivedDataPath /tmp/dd-whut CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`

红(/tmp/whut-red4.log, 13 用例 5 红 8 绿): 四个契约红精确归因——主通道 payload 缺 map(304 行); 兜底通道 payload 缺 map(336 行)、raw DM "11"≠"14"(339 行, JS 端换算实证)、parser endNode 9≠11(340 行, 晚课错位实证); legacy 无 HTML 返回且不提前退出(352-359 行); jcjcx 低量路径 payload 缺 map(384 行)。第五个红是测试自身建模错误(混合态断言在双端都不成立), 已修正为安卓 JwWhutExplicitPeriodTest 同款构造, 修正后在移植前 parser 上就该绿。

绿(/tmp/whut-green.log): **Executed 13 tests, with 0 failures (0 unexpected)**, 后台任务退出码 0。四个契约用例全部由红转绿(主通道差分与安卓脚本同跑同夹具 payload 逐字段相等; 兜底通道透传 map 与原始 DM; legacyFrame 守卫前命中回 HTML; jcjcx 低量回落带 map), 其余 9 条(旧已满足 3 条脚本行为 + 6 条 parser 行为)保持绿。

**摘要**: iOS WHUT 脚本侧已从"JS 端换算加 payload 无 map 加无 legacy 通道"整体移植到安卓 v1.0.68 契约(JS 不换算、透传原始 DM 与 sleepyWhutSectionMap、legacyFrame 先于守卫), 拼接逐字节保真; parser 侧比对确认本来就对齐, 零改动, 审计缺口关闭。红绿证明: 4 个契约红精确转绿, 13 条用例全绿。无 handler 配套改动, 无需主会话处理项; 禁改文件全部未动。
