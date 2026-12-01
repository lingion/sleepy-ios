# 审计结论 — iOS 教务导入全量审计 (2026-12-01)

## 一、触发根因 (已修复, 红转绿闭环)

西南交通大学 (yethan, yhxt.swjtu.edu.cn) iOS 导入失败的根因: iOS 端
`YethanFetchJs.js` 停留在 9 月 v1.0.60 时期实现, 只读 localStorage 的 ytoken,
取不到即报"未取到登录凭据"并 return, 零请求发出。该平台 JWT 实际只在 Cookie
(安卓 2026-10-08 诊断包实锤), cookie-only 登录设备上导入必败, 而安卓 v1.0.67
(2026-10-08) 已修复此问题。用户判断正确: 这不是孤例, 是 iOS 抓取脚本层系统性
落后于安卓的实例之一。

修复: `JwFetchJs.swift` YETHAN 脚本对齐安卓 v1.0.67/v1.0.68 行为 (cookie 优先、
localStorage 兜底、取不到不阻断、credentials:'include'、业务码 401/A0230/A0422
区分、yethanConfigCode 回传); `JwWebViewLoginScreen.swift` 增加诊断日志与官方
13 节标准作息兜底 (JwYethanPeriods)。回归测试 `JwYethanFetchTests` 4 用例,
夹具含安卓 v1.0.67 原文脚本 (tag d0567a260 经线上解引核实)。

验证证据:
- 红测: 旧实现下 cookie-only 用例零请求失败, 锁住根因。
- 绿测: 2026-12-01 11:29 重跑, 4 用例 0 失败, TEST SUCCEEDED, exit 0
  (日志 /tmp/yethan-green.log, xcresult /tmp/sleepy-ios-yethan-red/Logs/Test/)。
- 全量套件 (SleepyTests + SleepyUITests, 2026-12-01 11:30-15:07): 251 用例,
  5 跳过, 3 失败, xcodebuild exit 65 (日志 /tmp/sleepy-full.log)。归因已完成:
  (a) 手动加课粘贴草稿命名用例为 flaky — 带本次改动单独复跑即通过;
  (b) 课程深链与导入深链两条用例在不含本次任何改动的干净基线工作树
  (0b9bc87, 独立构建, 日志 /tmp/baseline-deeplink.log) 上同样稳定失败,
  属 master 既有失败, 非本次改动引入。SleepyTests 目标含本次新增
  JwYethanFetchTests 在内全部通过。深链失败根因未深挖 (超出教务审计边界),
  该类测试对模拟器 lsd 授权与 URL 送达环境敏感 (测试文件头注释有同史记录);
  其中导入深链在 master 上不进配置页值得单独关注, 建议后续独立核查。

已排除的原因: schools.json 目录数据 (iOS 与安卓 v1.0.67 零字段差异)、
JwParserRegistry 注册、captureId 传输闸门。

## 二、基线校正 (审计过程关键发现)

第一轮比对用的本地安卓检出 (/Users/lingion_k/sleepy, HEAD c3942679,
feature/sleepy-v1-export-format 分支) 是过时形态, 本地 refs 无 v1.0.66/67 tag
(远端 fetch refspec 只含 heads, tags 从未拉取)。按 CLAUDE.md 基线唯一真源原则,
改用线上 GitHub Releases 核验: v1.0.67 存在 (tag 解引 = d0567a260, 与测试夹具
出处一致), 最新 v1.0.68 (解引 b0667c896, 2026-11-27 发布)。终版全部裁决以
v1.0.68 线上内容为准, 安卓文件经 gh api 按 ref 拉取, 未触碰本地独占工作区。

第一轮对旧检出的四处分歧在真基线下的走向: YETHAN、WISEDU、EAMS5_AHU、CF_NEW
四处全部作废或反转为一致 (iOS 修复后与真基线同构); 但旧检出与 v1.0.68 之间
安卓又前进了, 暴露出 6 个 iOS 真落后协议 (见下节)。教训: 教务跨端比对必须
先核线上 release tag, 本地检出可以是任何旧形态。

## 三、iOS 落后安卓 v1.0.68 清单 (6 项, 已于 2026-12-01 对齐批次全部修复, 终态见第七节)

1. **ZF_NEW (新版正方)** — iOS JwZfNewFetchJs.swift 27-163 为 v1.0.60 时代
   153 行版; 安卓 v1.0.68 扩到 247 行。缺两件:
   - 被动捕获主路径: jwgl.qdc.edu.cn (青岛城市学院) 校验机制拒绝重放请求,
     iOS 重发 fetch 必被拒, 报误导性"会话已过期", 导入必败。影响: 该校 iOS
     用户全量不可用。
   - captureRecordedTimetable 记录复用兜底: 安卓在三个消费点从
     window.__sleepyDiagNetworkRecords 抢救页面已验证的课表响应; iOS 诊断
     接线存在但脚本从不读记录。影响: 全部新版正方部署校及 WebVPN 正方用户
     在响应非 JSON 或被网关改写时的成功率。
2. **CHAOXING (超星)** — 安卓 v1.0.68 完全重写 (1632-1775): loginHtml/session
   守卫、401/403 校验、liveContext 多帧一致性复查、xhid 正则放宽到
   [A-Za-z0-9_-]{60,}。iOS 旧版: xhid 含小写字母的部署校直接失败, 会话过期
   无专属识别。影响: 吉林工商学院等超星部署校。
3. **QZ_APP (强智移动)** — 安卓 v1.0.68 加严 (严格业务码、teachingWeek 1..30
   无兜底、curriculum 结构校验); iOS 宽松版在页面元数据拿不到周次时用 [1]
   伪造第一周导入, 属伪数据风险。影响: 河北资源环境职院等强智移动校。
4. **BOYA_PP (博雅)** — 安卓加严 (业务 401 检查、学期列表校验、maxWeek
   1..30、逐周全失败语义); iOS 在逐周响应异常时仍可能报成功。影响:
   燕山大学研究生院等博雅校。
5. **WHUT (武汉理工)** — 安卓 v1.0.68 把节次换算责任从 JS 移交 Kotlin
   (payload 带 sleepyWhutSectionMap, "Kotlin owns the only DM-to-period
   conversion"); iOS 仍在 JS 端换算。若 iOS parser 未同步, 节次结果与安卓
   漂移。parser 侧 (JwWhutParser 双端) 本轮未比对, 影响程度以此为限。
6. **CLASSIC_EAMS (经典正方)** — 双向分歧, 无单一领先方。iOS 赢: iframe
   选帧深度 8 (安卓一层)、登录指纹更宽 (/authserver/、/cas/login)、
   response.ok 检查、密码框检测、已含课表免冗余 POST。安卓 v1.0.68 赢:
   南开 host 子串匹配兼容 WebVPN 改写域名 (iOS 严格相等, 南开学生经 WebVPN
   导入必败)、候选 POST 失败不短路续试次候选 (iOS 首候选 404/500 即整体
   失败)。另: 安卓 dispatch 794 要求 school.enableFetch 闸门, iOS 499-500
   无条件派发。影响: 南开大学、宁波城市职院等经典 EAMS 校。

## 四、残留低影响差异 (不建议 iOS 侧改动)

- WISEDU periods 首条正则: 安卓 v1.0.68 主文件 1234 行在 Kotlin raw string
  写 `[:\\s]+`, raw string 不求值反斜杠, 运行时字符类实义 {冒号、反斜杠、
  字母 s}, 不含空白; iOS 同位置运行时为 {冒号、空白} (语义正确)。安卓自身
  889 行兜底正则用单反斜杠 (运行时空白类) 可补位, 常规页面双端最终 periods
  一致。归属安卓侧历史笔误, 修它属于安卓仓改动, 超出本工作树边界。
- iOS JwWebViewLoginScreen.swift 521 行 YETHAN 分发注释陈旧 (仍写 localStorage
  取 token), 本次已随修复改正。

## 五、SOP 清单适用性说明

本任务是存量协议跨端一致性审计, 非新学校适配, SOP 十项自检中:
- 候选检索矩阵 / candidates.json / 致谢清单: 不适用 (未触达任何新仓库,
  既有致谢保持原样)。
- 协议 matrix: 本目录 protocol-matrix.md。
- fixture N form x N 反例: YETHAN 已覆盖 (cookie-only / 无 token / 失效码 /
  登录页 / config 业务码五形态); 其余协议沿用既有 JwSeuFetchTests 等。
- lint / commit 邮箱: 待 commit 阶段执行 (用户批准后)。

## 六、未覆盖范围 (如实记录)

- 1064 族九个捕获脚本 (buaa/ustc/fdu/sues/treewise/paged/json/school_api/
  chaoxing_share) 的内容未逐字比对, 双端 dispatch 名单已核对同构。
- WHUT、QZ_APP 的 parser 侧 (JwWhutParser、JwQzAppParser) 未比对。
- 真机真账号导入冒烟未做 (本环境无连接设备), 全部验证为静态比对 +
  WKWebView 集成测试; 上线前建议至少真机冒烟西南交大一校。

## 七、6 协议对齐批次终态 (2026-12-01, 用户令"继续对齐 6 协议")

六协议全部对齐安卓线上 v1.0.68, 红绿闭环, 各组报告落盘本目录
(report-{chaoxing,whut,qzboya,zfnew,classic}.md):

- **ZF_NEW**: JwZfNewFetchJs.swift 重写 274 行 (jwgl.qdc.edu.cn 被动捕获主路径 +
  captureRecordedTimetable 三消费点记录复用兜底), roundtrip 除桥拼写逐字节一致;
  红场 8 个真实红精确转绿, 13 用例绿。
- **CHAOXING**: ChaoxingFetchJs 全量移植 (loginHtml/session 守卫、401/403、
  liveContext 多帧一致性、xhid 放宽 [A-Za-z0-9_-]{60,}), 142 行中仅桥拼写 1 行不同;
  红场 11/11 转绿; 顺带修复旧版 JS 作息键名 {node,kssj,jssj} 与 handler 读
  {node,start,end} 不匹配、作息被静默丢弃的隐性 bug。
- **QZ_APP+BOYA_PP**: 两 enum 体从安卓 oracle 机械变换生成, 静态等价检查逐字节相等;
  QZ 删 [1] 伪数据兜底加严周次校验, BOYA 逐周失败即整体中止; 红场 13 失败转绿 17/17。
- **WHUT**: 脚本删 JS 端换算 (旧版把 DM 14 错写 11 晚课全错位), payload 带
  sleepyWhutSectionMap 责任归 parser, 新增 legacy 通道, 拼接逐字节保真; parser
  侧双向比对确认本来就对齐, 审计缺口"WHUT parser 未比对"关闭; 4 契约红转绿 13/13。
- **CLASSIC_EAMS**: 合并式对齐 (南开 WebVPN 子串匹配 + 候选 POST fail-continue
  移植安卓; 深度 8 选帧/宽登录指纹/response.ok/密码框检测/免冗余 POST/超时取消
  六项 iOS 优势保留锁绿; enableFetch 分发闸对齐, 62 校仅南开与宁波城市职院
  enableFetch=true, 其余 60 校闸后落帧捕获且通路走查可达); 新套件 13/13 绿 +
  既有回归锁 5/5 绿。

联合终验: 2026-12-01 23:26 七类 76 用例单构建联合复跑全绿 (TEST SUCCEEDED,
exit 0, 日志 /tmp/consolidated-full.log, 派生数据 /tmp/dd-consolidated),
含 SWJTU 修复与全部六协议改动的合并态。

备案残留 (不阻塞, 待裁决或后续批次):
- 共享基类 JwWiseduParser 对 startNode 大于 endNode 的行安卓整行丢弃
  (JwWiseduParser.kt 69) / iOS 收敛保留 (JwWiseduParser.swift 94 max),
  仅对抗性构造可观察, 双端本批均未动。
- JwClassicEamsParser 仍为 v1.0.64 双胞胎形态, 本批核对无需改动。
- 60 校 classic_eams enableFetch=false 落帧捕获为通路走查确认, 未逐校实测。
- 真机真账号导入冒烟未做, 建议上线前至少真机冒烟西南交大一校。
- SOP 复用纪律版本递增: jw-cross-verify-sop 源文件在安卓仓独占区 (会话 0c4628b7),
  本会话不可写, 待用户裁决。
