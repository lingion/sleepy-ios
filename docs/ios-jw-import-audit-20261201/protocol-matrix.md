# 协议对照矩阵 — iOS vs Android 线上真基线 v1.0.68 (2026-12-01)

基线: Android = GitHub 线上 Release v1.0.68 (annotated tag 解引 commit b0667c896)。
本地 /Users/lingion_k/sleepy 检出为过时 feature 分支 c3942679, 不作为基线。
良性归一 (不计分歧): 桥回调形态 (安卓 onWiseduResult / iOS postMessage)、
字符串转义求值规则、iOS scopeJwFetchScript captureId 包装。

| 协议 | 裁决 | 安卓 v1.0.68 位置 | iOS 位置 | 备注 |
|---|---|---|---|---|
| NUIT | 一致 | 主文件 1279-1292 | JwFetchJs.swift 11-26 | 逐字符平移自首轮核验 |
| KUST | 一致 | 主文件 1294-1307 | JwFetchJs.swift 31-46 | 平移 |
| NEU | 一致 | 主文件 1321-1412 | JwFetchJs.swift 59-152 | 平移 |
| WISEDU | 一致 | 主文件 1210-1222 | JwWebViewLoginScreen.swift 1337-1348 | xskcb 三重校验逐字同; 残留安卓 1234 行 periods 正则笔误, 见 findings 残留节 |
| YETHAN | 一致 | 主文件 1458-1542 | JwFetchJs.swift 159-230 | 本次审计修复项; cookie-first + yethanConfigCode + 13 节兜底双端同构 |
| CQU | 一致 | 主文件 1547-1614 | CquFetchJs 1402-1470 | 平移 |
| EAMS5 | 一致 | 主文件 2112-2297 | Eams5FetchJs (JwFetchJs2.swift 109-296) | 平移 |
| EAMS5_AHU | 一致 (逐字符) | JwAhuCapture.kt (主文件 806-813 dispatch) | Jw1064CaptureScripts.swift 5-224 | 线上 v1.0.64 与 v1.0.68 的 JwAhuCapture.kt diff 为空; iOS 副本与线上版逐字符一致, 文件头 "exact v1.0.64 source" 经实物核对为真 |
| BJTU | 一致 | 主文件 2455 起 | BjtuFetchJs (JwFetchJs2.swift 441-518) | 平移 |
| CF_NEW | 一致 | JwCfNewFetchJs.kt (237 行) | JwCfNewFetchJs.swift (210 行) | 旧检出的 zc 空串单请求全量形态在真基线零命中, 已从线上移除; iOS 与真基线同构 |
| ZF_NEW | 已对齐 (2026-12-01) | JwZfNewFetchJs.kt (247 行) | JwZfNewFetchJs.swift (274 行重写) | 被动捕获 + 记录复用兜底全量移植, roundtrip 除桥拼写逐字节一致; 见 findings 第七节 |
| CHAOXING | 已对齐 (2026-12-01) | 主文件 1632-1775 (重写) | ChaoxingFetchJs (JwFetchJs.swift 261-414) | 全量移植, 142 行中仅桥拼写 1 行不同; 见 findings 第七节 |
| QZ_APP | 已对齐 (2026-12-01) | 主文件 1787-1866 (重写加严) | QzAppFetchJs 1611-1693 | 加严移植 (删 [1] 伪数据兜底), 静态等价检查逐字节相等; 见 findings 第七节 |
| BOYA_PP | 已对齐 (2026-12-01) | 主文件 1868-1980 (加严) | BoyaPpFetchJs 1483-1597 | 加严移植 (逐周失败即中止), 静态等价检查逐字节相等; 见 findings 第七节 |
| WHUT | 已对齐 (2026-12-01) | 主文件 1982-2075 | WhutFetchJs (JwFetchJs2.swift 19-122) | JS 端换算已删, payload 带 sleepyWhutSectionMap, parser 比对确认本来就对齐 (审计缺口关闭); 见 findings 第七节 |
| CLASSIC_EAMS | 已对齐-合并式 (2026-12-01) | 主文件 2318-2429 + dispatch 794 | JwClassicEamsFetch.swift | 安卓两处领先行为移植 (南开 WebVPN 子串匹配 / 候选 POST fail-continue), iOS 六项优势保留锁绿, enableFetch 分发闸对齐; 见 findings 第七节 |
| SEU | 一致 | 主文件 708 分支 | JwSeuFetchJs.swift | 同款两处 replace |
| 1064 族 (buaa/ustc/fdu/sues/treewise/paged/json/school_api/chaoxing_share) | 内容未比对 | dispatch 621-660 已接 | selection() 覆盖同名单 (Jw1064CaptureScripts.swift 1368-1382) | 双端 dispatch 名单同构; 各族脚本内容未逐字比, 不在本轮断言内 |

分发覆盖结论: 安卓 dispatch 覆盖的每个协议 iOS 均有对应路由, 无单端缺失、无错配;
iOS 为超集 (额外 SEU / SG_ASSET / CLASSIC_EAMS / THU 双采集 / 1064 族)。
ZF_NEW 超时闸: 双端一致 (上轮发现的安卓无超时缺口在 v1.0.68 已关闭)。
shouldUseZfNewFetch 判据双端逐字符同构 (iOS 1383-1388 与安卓 JwFetchRouting.kt 8-15)。
静默失败检查: iOS 全部 fetch 脚本错误分支均有桥回调, 无静默失败路径。
CLASSIC_EAMS dispatch 闸门差异: 已于 2026-12-01 对齐 (iOS 499-504 加 enableFetch 条件;
62 校中仅南开与宁波城市职院 enableFetch=true, 其余 60 校闸后落帧捕获, 通路走查可达)。
