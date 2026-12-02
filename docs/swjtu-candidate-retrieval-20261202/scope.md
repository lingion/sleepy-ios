# 西南交通大学候选仓检索实测 — scope

日期: 2026-12-02 · 任务: 在 GitHub 检索西南交通大学此前可能有学生提交的教务适配仓库, 拉取并实测

## 范围

- 学校: 西南交通大学 SWJTU, 逐专/扬华学堂平台 yhxt.swjtu.edu.cn, 协议 TYPE_YETHAN
- 类型: 既有适配的候选仓检索实测 (非修 bug, 非初次适配)
- 涉及现行 parser: 是 — iOS JwYethanParser.swift + YethanFetchJs (master d3db133, PR #86 已合并)
- 检索矩阵: SOP v1.27 Step 2 必跑 A-D + 常备源 E 全跑 (A1-A4/B1-B2/C1-C4/D1-D4/E1-E2 共 15 查询,
  raw JSON 全存 /tmp/swjtu-retrieval/), 61 候选全量纳入 candidates.json, 不手削
- 触达(深读): 9 个仓库/来源 — 拾光 SWJTU 适配(swjtu_yhxt.js + adapters.yaml), Sonnety14 两仓,
  Classy/EasyKeBiao(SwjtuPeriodFallback.kt), swjtu-wiki 文档, SleepIn preset, class-schedule,
  bitter-melon, 官方公告 news.swjtu.edu.cn/info/1020/80965.htm (web2text 全文)
- vendored 拾光副本三处(SleepDown/classtable/KAgenda)hash 复核: 与源 E 逐字节一致

## 任务与实现行为对照

- 任务: 在 GitHub 检索西南交通大学学生维护的教务适配包, 拉取并自行测试既有适配的协议正确性
- 实现行为: 检索矩阵 15 查询 → 61 候选全量入档; 拉取 7 仓浅克隆 + 6 单文件 API 拉取;
  协议对照 7 维度; 官方作息公告逐分钟核验; 候选知识转 iOS 夹具 3 件 + 测试 4 条,
  在 WKWebView 真实现(双端 oracle 对照)上运行, 结果见本目录与 JwYethanFetchTests.swift
- 未做(备案, 非本批): 双端共同未支持宽文法的宽化(归安卓侧批次), 真机真账号冒烟

## 结论速览

1. 四方零分歧印证现行双端实现: 端点/cookie-first ytoken/00000 业务码/classTime1..40 上界/
   13 节官方兜底作息(与官方公告逐分钟一致, 三方独立实现同表)
2. 候选仓揭示宽文法形态清单(见 protocol-matrix.md), 双端共同未支持 — 非 iOS 回归;
   宽化属安卓侧协议扩展批次, iOS 随后对齐
3. 候选知识已转 4 条 iOS 回归锁(classTime40 上界端到端/四源作息表/config termLessonStr/
   data.list 抓取层 parity), 全绿证据见 commit verify 行
