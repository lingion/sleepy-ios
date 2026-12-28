# Android v1.1.0 → v1.1.3 对 iOS 的用户可感知改动对齐表

范围: `v1.1.0..v1.1.3`(安卓真源标签 `v1.1.3` / `6def7b58d`)全部提交, 按
`git log --reverse` 顺序逐条核对。核对方式: 读安卓 diff → 在 iOS 现有代码里
找对应实现 → 比较行为/数值/文案 → 缺失或不一致的直接实现并配契约测试。

状态取值: 已一致 / 已补齐 / 平台差异 / 未做(注明原因)。

| # | 安卓提交 | 标题 | iOS 位置 | 状态 | 说明 |
|---|---------|------|----------|------|------|
| 1 | `d9386b204` | fix(about): 补全 PDSU 批次十仓致谢与三位贡献者 (#537) | 无(仅改 `ACKNOWLEDGEMENTS.md`/`legacy-credits.json`/`generate_attributions.py`/发布说明) | 跳过 | 只影响仓库文档与官网 licenses 页, 未改 Android 应用任何源码或资源(diff --stat 无 app/ 改动), 不是应用内可感知行为, iOS 无对应动作。 |
| 2 | `a6f39071d` | fix(about): 补 OkHttp/Okio、Yngu196/Schedule 致谢并充实 Glasmio 用法声明 (#538) | 无(改 `app/src/main/assets/ATTRIBUTIONS.json` 等审计资产) | 跳过 | `ATTRIBUTIONS.json` 虽随 APK 打包进 assets, 但 `grep -rl ATTRIBUTIONS.json app/src/main/java` 零命中 — 应用代码从未在运行时读取/展示它, 纯审计存证, 用户不可见; OkHttp/Okio/Glasmio 均是 Android 专属依赖, iOS 无对应物。 |
| 3 | `bbe1725b6` | fix(about): 液态玻璃来源声明改写为三链现行事实 (#539) | 同上 | 跳过 | 同上, 且改写内容(kyant-backdrop/FLClash/Glasmio 三条来源链的法务措辞)属 Android 专属依赖链, 用户不可见, 不涉及 iOS。 |
| 4 | `fe93a0060` | fix(ui): 加厚悬浮导航并统一设置页细节 (#536) | `Sleepy/ui/component/PillNavigationBar.swift`、`Sleepy/ui/screen/mine/WidgetSettingsScreen.swift` | 已补齐 | 胶囊 64→70pt(thumb 52→56pt, y 6→7pt); 去掉小组件外观卡多余分隔线; WebDav 弹窗圆角项为平台差异(iOS 走原生 sheet, 已贴合风格)。测试: `AlignmentV113NavDockTests`。 |
| 5 | `2821323d2` | fix(glass): 开关纵向滑动让位页面滚动 (#535) | `Sleepy/ui/component/SleepyControls.swift` | 已一致 | 液态玻璃开关直接用系统 `Toggle(.switch)`, 经典开关是纯点按 Button, 均不存在安卓修复前那种"自定义手势独占"问题, 无需改动。测试: `AlignmentV113NavDockTests`。 |
| 6 | `d57756f60`/`8782342bc` | docs: llms.txt/FAQ 更新、JDK 版本更正 (#540/#541) | — | 跳过 | 纯文档。 |
| 7 | `ebe4d182e`/`ef62ebb3c`/`82d0a3723` | test: Robolectric/测试套件整理/测试样本脱敏 (#545/#547/#549) | — | 跳过 | 纯测试整理, 无行为改动。 |
| 8 | `d5fe9514d`/`8d1c8f271` | build(deps): Kotlin/KSP/AndroidX/JSON 升级 (#543/#546) | — | 跳过 | 纯依赖升级, 无用户可感知行为变化。 |
| 9 | `caa768b3a` | fix(nav): 补齐底栏按住动效并让课表格子逐行缩放 (#544) | `Sleepy/ui/component/AnimatedNavigationIcon.swift` | 已补齐 | 见上方提交 `913a3a2`。玻璃底栏"透镜位置→手指所在格"一项判定已一致(iOS 按钮级独立手势等价于手指所在格)。 |
| 10 | `ec96dcf5a` | fix(jw): 适配河海大学本科理论课表 (#542) | `Sleepy/data/jw/JwHhuTimetableParser.swift`、`JwParserRegistry.swift` | 已一致 | 随 iOS `3535136`(#102)一并移植, 逐行核对与安卓最终版(含跨节次行课程修正)一致, 本轮补契约测试。 |
| 11 | `ef62ebb3c` | test: 精简测试套件 (#547) | — | 跳过 | 同第 7 行。 |
| 12 | `b8a8f4c52` | fix(imports): 补齐未知空课表诊断文案特征参数并去重 (#548) | `Sleepy/ui/screen/imports/JwImportFlow.swift` | 已一致 | iOS 早在 v1.0.61(F080)对齐时已正确传参且不重复追加, 从未有此缺陷。 |
| 13 | `173727e0b` | fix(imports): 教务诊断的校园网/强智提示跟随语言并补齐繁体 (#550) | 同上 + 5 语言 `Localizable.strings` | 已一致 | 两条提示已通过 `L10n.format` 读取, 5 种语言的 key 均已存在, 未复现安卓的硬编码缺陷。 |
| 14 | `82d0a3723`/`b37b48b90` | test/脱敏: 教务样本与目录证据脱敏 (#549/#551) | — | 跳过 | 纯脚本/测试数据, 无应用行为。 |
| 15 | `ec8751697`/`d3578b757`/`e132feeb4` | fix(ci)/ci(release): CI 签名校验、手动构建 workflow (#554/#556) | — | 跳过 | 纯 CI。 |
| 16 | `d10c34795` | refactor(imports): 按阶段拆分教务导入界面 (#555) | — | 跳过 | 安卓侧确认为纯文件拆分重构, 无行为改动; iOS 已自行按 `JwImportFlow`/`JwImportDiagnosticsFlow` 等文件组织, 无需跟随安卓内部文件边界。 |
| 17 | `48c4ac039` | fix(schedule): 课表页头部间距改按可见边缘计算并统一两种界面风格 (#557) | `Sleepy/ui/component/ScheduleHeaderSpacing.swift` 等 | 已补齐 | 已在本次审计的提交 `96d485c` 落地(状态栏→顶栏/顶栏/切换栏/课表内容按可见边缘计算, 两种界面风格统一), 本表之前未同步更新状态, 现更正。 |
| 18 | `9fb3023a7` | fix(widget): Week 系小组件编辑预览补示例课表兜底 (#560) | `Sleepy/ui/screen/widget/WidgetEditScreen.swift:701` `loadWeek` | 已一致 | 逐行核对: 真实数据只要任意一天有课就保留原样, 整周都没课时把双语示例课程注入"今天"这一天, `days` 为空时先按当前周一到周日补出占位行再注入, 与安卓 `WeekData.withSampleFallback` 的策略、兜底条件逐条一致。 |
| 19 | `6e7b7f41c` | ci(nightly): 每晚执行完整构建和全量单测 (#561) | — | 跳过 | 纯 CI。 |
| 20 | `56fc1a243` | fix(imports): 重写 AI 识别提示词并补全 sleepy-v1 规范与导入提醒 (#562) | `Sleepy/data/parser/SleepyNativeParser.swift`、`Sleepy/resources/*.lproj/Localizable.strings` | 已一致 | 逐项核对该提交合并的 7 个子修复: 忽略代码围栏行(`CODE_FENCE_RE`)、缺星期/节次提醒文案(`没有写星期和节次`等, 字字一致)、周次后缀已接受繁体單/雙(`parseWeekSpan` 正则)、节次区间已接受短横线 U+2013(`NODE_SPAN_RE`, 随本轮 #566 节次往返修复一并覆盖)、单次日期无效已上报(`markClamped`)均已具备; `ai_prompt_text` 与安卓定稿逐字比对一致(含 12 条读取规则、ICS 推算、示例), 入口说明已不限定截图("图片、PDF、HTML、CSV、ICS 等都可以")。`ai_prompt_hint`/`ai_prompt_title` 措辞与安卓不完全相同但语义一致, 不是行为缺口。纯文档的 `docs/sleepy-v1.md` 规范文件跳过。 |
| 21 | `51bbe4f7b`/`02519867a` | fix(about)/docs(release): v1.1.1 贡献者署名与发布说明 (#563/#564) | — | 跳过 | 纯仓库文档(2 行改动, 未触达应用资源)。 |
| 22 | `41bfc66dd` | fix(migration): 恢复备份时按键名还原整型偏好宽度 (#565) | — | 不适用 | 根因是安卓读取 iOS 导出/历史备份时的类型误判(`getInt` 对 `putLong` 崩溃), 纯 Android 端防御性修复; iOS 自身的备份读写路径未复现该问题, 无对应动作。 |
| 23 | `71df01a7b` | fix(app): 修复数据撤回、节次往返与界面统一性问题 (#566) | `ScheduleRepository.swift`、`ImportSheet.swift`、`SleepyNativeFormat.swift`、`ScheduleViewModel.swift` 等 | 已补齐 | 该提交合并的子修复已在本轮逐项落地并各自提交: 课程门数统一走 `groupCoursesForList`(`a4e0e9c`)、导出回车归一化避免裸回车截断字段(`8855278`)、撤回与重做删除课表时一并恢复当前课表且继任默认表改按最新创建(`ebf9e09`)、课前时段节次与课程在格式往返中不再丢失(`5ad9ca7`)、导入预览可追加门数改按整行内容判冲突(`da687b3`)、删除当前但非默认课表时当前课表指针同步到现有默认表且去掉 `ScheduleViewModel.deleteTable` 里两处互相覆盖的多余 `selectTable` 调用(`ddfd448`)。"恢复备份整型宽度"子项结论同 #565(不适用)。 |
| 24 | `2052ed5ad`/`a1b6296c3` | fix(console): 调试控制台开关/状态复位、时钟接口修正 (#567/#577) | — | 平台差异 | iOS 全仓检索 `DebugConsole`/`ConsoleRestart`/`LocalConsoleUnlock` 等关键词零命中, 没有对应的隐藏调试控制台功能, 按任务要求"若 iOS 没有对应功能，写明即可", 不需要迁移。 |
| 25 | `615b948b3` | fix(imports): 恢复教务导入草稿的继续入口与恢复链路 (#568) | `JwImportDraft.swift`、`JwImportFlow.swift` | 已补齐(部分) | 逐项核对该提交合并的 6 个子修复: ①作息行半填/颠倒导致整份草稿读不出来, 本轮放宽校验修复(`8378aef`); ②草稿记住原目标课表, 本轮补 `targetTableId` 字段+捕获/恢复读写, 继续时目标课表已删除则改按新建(`8378aef`); ③课程写入后立即删草稿、④抓到课程后退出可保留草稿, 经核对 iOS `JwImportFlow.swift` 的 `completeImport`/`ExitDraftState` 已是该行为, 本就一致; ⑤回归测试随 `8378aef` 补上; ⑥"课表管理页草稿入口"后来被安卓自己的 #575 取代为"添加课表页右上角图标+底部列表", iOS 已有 `ImportDraftSheet.swift`/`ExitDraftState.swift` 等支持结构, 但未追踪到具体渲染该入口的视图代码, 没有把握确认已对齐, 列入下一轮核对。安卓"合并恢复备份时按新旧课表编号对照改写草稿"(`remapTargetTable`)在 iOS 暂无对应的课表合并路径, 未实现。 |
| 26 | `2cb54eb33` | refactor(ui): 统一字号、主次层级与切换栏排布 (#569) | — | 已一致 | 与 iOS 分支当前 HEAD 提交 `37f3064`(#113)标题完全一致, 已随该提交整体移植。 |
| 27 | `a7fd95ffa` | fix(widget): 今日小组件课名字号改回 11sp (#572) | `Sleepy/widget/WidgetCourseCard.swift` | 已一致 | `WidgetCourseRowView.fontSizeSp` 默认即为 11, 全仓未发现任何处改写为 13, 从未复现安卓那次密度调整遗留的字号/行高不匹配问题。 |
| 28 | `f07d8df16`/`271a0bcfd` | docs(readme)/ci(screenshots): README 重写、截图 workflow (#570/#573) | — | 跳过 | 纯文档与 CI。 |
| 29 | `a182051a6` | fix(imports): 恢复覆盖课表、外部文件追加与重叠日期提示 (#571) | `ScheduleRepository.swift:replaceTableWithImport` | 已补齐(仓库层); UI 未做 | 用户本轮明确要求优先做"覆盖当前课表(同一事务、备份、撤回)"一项: 已新增 `replaceTableWithImport`, 名称/开学日期/作息/课程整体替换, id/颜色/提醒保留, 共享作息表只重新绑定不就地改写, 同名课程按名字认亲保留颜色, 全程 `writeWithUndo` 同一事务并可先备份, 配 16 条契约测试(`d33bea7`)。安卓这次提交另外两类行为 ——「加课预览覆盖开关 UI」与「外部文件分享/打开时询问新建或追加到当前课表」与「重叠日期提示(`ConflictLayoutEngine.kt` 新增约 460 行)」—— 需要新的界面状态、6 语言文案和更深的 `ImportSheet.swift` 改动, 本轮判断范围过大未实现, 遗留给下一轮。2026-12-28 再核对一轮: 补上了安卓「先备份原课表」实为可选开关(默认开, `ImportSheet.kt:1386/1667/2311`)这一细节 —— `applyImportPreview` 新增 `backupOriginal` 参数并在确认框露出开关(复用既有`import_backup_original` 文案, 无需新译), 关闭时 `backupName` 传 `nil`; 同时补上确认框打开期间目标课表被删除时拒绝写入并提示`edit_table_not_found`(原先会吐一句本地化不到的系统错误)。但「加课预览覆盖开关 UI」(从加课页直接触发覆盖, 而非仅在导入确认框)、「外部文件分享/打开时询问新建或追加」与「重叠日期提示」三项仍判断范围过大未做:后两项需要新建 iOS 没有的子系统(文件打开入口的目标选择对话框; 把 `ConflictLayoutEngine` 的分层结果从"事后提示"挪到"确认前列出日期"且 追加 场景只统计因本次导入新超层的日期,这会改变 `appendNonConflict`/`appendAsNew` 现有的"剔除新超层候选"行为, 需要先逐行核对安卓`ConflictLayoutEngine.kt` 新增的约 460 行再决定哪些既有断言要跟着改), 继续遗留给下一轮。 |
| 30 | `4531a0199`/`c4fb6cdc3` | fix(imports)/fix(ui): 草稿入口位置、提醒页间距清理 (#575/#574) | — | 待核实 | #575(草稿入口从课表管理页卡片迁回添加课表页右上角图标+底部列表): 见第 25 行说明, 找到支撑结构(`ImportDraftSheet.swift`/`ExitDraftState.swift`)但未追踪到渲染该入口的具体视图代码, 没有把握确认, 仍列为待核实。#574(提醒页与多处页面间距/空行清理, 81 个文件): 本轮未重新核对, 沿用本文档此前的判定(该次审计的其余间距类条目均已确认, 但 #574 本身未被专项核对过), 列入下一轮。 |
| 31 | `932c0c43c` | feat(grid): 网格卡片文字与节次栏可调 (#576) | — | 按要求跳过 | 用户已明确排除。 |
| 32 | `0204dc6a3`/`002f9f2e5`/`b6a81a806`/`8d1c8f271`/`2d4251193`/`77cab7bb4`/`46c0b33d7`/`fb2948995`/`e0953451a`/`47e30c94a` | docs/build/ci/chore: 发版说明修正、版本号取较大值、截图流水线、依赖升级、仓库清理、使用说明同步 (#582-589 等) | — | 跳过 | 均为文档/CI/构建脚本/仓库清理(`e0953451a` 85 个文件 -7682 行删的是过期测试夹具/截图/vendor 文档, 未触达任何应用源码), 无应用行为改动。 |
| 33 | `503b7379b`/`928444397`/`be71f0305`/`43e56822c` | docs(catalog)/feat(jw): 港澳台名录、Ellucian Banner、Stud.IP 适配器、超星/状态栏遮挡修复 (#578/#579/#580/#590) | — | 按要求跳过 | 用户已明确排除(另有线程负责)。 |
| 34 | `6def7b58d` | docs(release): 撰写 v1.1.3 双语发布说明 (#591) | — | 跳过 | 纯文档。 |
| 35 | 课程组颜色草稿、改组色与同名课程模式 | (跨多个提交的主题, 非单一 PR 号) | `Sleepy/ui/screen/edit/AddCourseScreen.swift`、`Sleepy/util/CourseColorUtil.swift`、`Sleepy/util/ImportRoster.swift` | 已核实, 本区间无新增改动 | `git log --reverse v1.1.0..v1.1.3` 按提交说明与改动文件两种方式排查(含按路径 `*color*`/`*Color*` 的历史), 本区间内没有任何提交涉及改组色或同名课程模式, 相关改动全部归在已逐项核对的 #566 里(课程门数计数、认亲名册等)。iOS 现有组色草稿管线(`AlignmentV110SmallTests` 锁定的 #521/#523/#525 行为)与本轮新用到的同名课程认亲(`ImportRoster.knownNameToGroupId`, 本轮 `replaceTableWithImport` 复用)均已验证存在, 无缺口。 |
