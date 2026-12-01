# iOS 教务导入全量审计 — 范围书 (2026-12-01)

## 触发与目标

用户报告: 西南交通大学 (协议 yethan, 主机 yhxt.swjtu.edu.cn) 同学在 Android 端导入成功,
iOS 端死活导入不了。用户判断这不是孤例: 连这种早就支持的学校都失败, 说明 iOS 端
"看起来能导入"的其他学校同样可疑。任务: 全量审计 iOS 教务导入链, 找根因, 修复,
并用新证据验证, 不做口头保证。

## 基线

- iOS: 工作树 /Users/lingion_k/sleepy-ios-wt/jw-import-audit, 分支 fix/ios-jw-import-audit,
  基于最新远端 origin/master 0b9bc87 (fix(edit) 改组色提交)。
- Android: 主仓 /Users/lingion_k/sleepy, 基线 tag v1.0.67 (d0567a260)。
  YETHAN 的 cookie 修复在 Android v1.0.67 落地, 以该版为对齐基准。

## 审计链路

schools.json 目录项 → JwSchoolInfo.canImport 闸 → JwProtocol 类型路由 →
JwWebViewLoginScreen WebView 登录 → capture() 分发对应 fetch 脚本 enum →
JS 在教务页内抓取数据 → __sleepyBridge 回传 → JwParserRegistry 解析 →
草稿 → 预览确认 → 落库。

比对方法: 与 Android 同名 *_FETCH_JS 常量逐段行为比对。桥回调形态差异
(Android onWiseduResult / iOS postMessage) 与 Swift 字符串转义差异为已知良性差异,
归一后比对。

## 产物索引

- findings.md — 逐协议结论与 SWJTU 根因 (验证完成后填写终稿)
- protocol-matrix.md — 协议对照矩阵 (验证完成后填写终稿)
- current-code-state.md — 修复后代码状态
- 测试: SleepyTests/JwYethanFetchTests.swift, 夹具 SleepyTests/resources/yethan-*.json
  与 yethan_fetch_android_v1067.js (Android v1.0.67 逐字节夹具)

## 边界

- 本任务是存量协议的跨端一致性审计, 不是新学校适配: 未触达新仓库, 不新增致谢,
  既有致谢注释保持原样。
- Swift 文件注册进 Sleepy.xcodeproj/project.pbxproj 的改动为手工最小改动。
- commit / push / tag / release 一律等待用户批准后才执行。
