# SWJTU 协议对照矩阵 — 候选仓 vs 双端现行实现 (2026-12-02)

基线: iOS master d3db133 (PR #86 合并态) + Android v1.0.67 oracle 脚本 (tag d0567a260)
候选证据源: 拾光 swjtu_yhxt.js (MIT, sha256 ba2b0afa) · Sonnety14/qqbot-plugin-courses parser.py (MIT) ·
Sonnety14/qqbot-plugin-chato course-capture.js/swjtu-bridge.user.js (Apache-2.0) ·
IMSX3D/Classy + chapwpzip/EasyKeBiao SwjtuPeriodFallback.kt (GPL-3.0) ·
官方公告 news.swjtu.edu.cn/info/1020/80965.htm · swjtuhub/swjtu-wiki (MIT, 门户命名佐证)

## 零分歧印证点 (候选 vs iOS vs Android oracle)

| 维度 | 拾光 | Sonnety14 courses | Sonnety14 chato | Classy/EasyKeBiao | 官方公告 | iOS d3db133 | Android oracle |
|---|---|---|---|---|---|---|---|
| 端点 GET student-course-schedule | 有 | 有 | 有 | (继承) | - | 有 | 有 |
| ytoken cookie-first | 有 | 有 | 有 | - | - | 有 | 有 |
| ytoken storage 兜底链 | ytoken/YToken/token/TOKEN | ytoken/YToken/token | ytoken/YToken/token | - | - | 双端仅 localStorage.ytoken | 仅 localStorage.ytoken |
| 成功业务码 | 00000 白名单 | 00000/0/200 白名单 | 00000/0/200 白名单 | - | - | 00000 或 0 | 00000 or 0 |
| classTimeN 上界 | 40 | 40 | 40 | - | - | 40 | 40 |
| 13 节作息表 | 同表 | 同表 | - | 同表+引官方公告 | 同表(原文) | 同表(兜底) | (JS 无兜底) |
| 登录页诊断哲学 | - | - | 401/403→login | - | - | 微信/密码页文案 | 同 iOS |

## 候选揭示、双端共同未支持形态清单 (非 iOS 回归; 宽化归安卓侧批次)

| 形态 | 证据源 | 双端现行行为 |
|---|---|---|
| data.list / 裸数组 / courses 包裹 | 拾光+chato 防御处理, Sonnety14 全支持 | JS 原样 透传 → parser 只认 data 数组 → 静默 0 课 |
| 课名 courseName\|\|name\|\|kcmc 三级回退 | 拾光+Sonnety14 | 只读 courseName |
| staffNameOther 第二教师字段 + 分隔符拆分 | 拾光 | 只读 staffName 整名 |
| campusName 地点回退 | 拾光+Sonnety14 | 无 |
| 周次: 逗号/分号分隔、波浪线/—/–/至区间、单双周(含括号) | 拾光+Sonnety14 | 只顿号 + '-' 区间, 无奇偶过滤, 1..30 |
| classTime 文法: 可选"第"、finditer 多段、仅周次形态("1-17周" 无星期节次) | Sonnety14 | 锚定 ^...$ 单段文法, 不匹配即丢槽 |
| borrow* 二进制位图周课表 | Sonnety14 (注明对照真实数据核验) | 完全忽略 |
| form → courseConfig.semesterStartDate / 裸 semesterStartDate | Sonnety14 | 只读 common-config data.termStartDate |

## 行为差异哲学注记 (非缺陷)

- 拾光把 13 节表当权威 preset 恒定保存; 双端 config 优先 + 失败兜底 — 双端策略更优
- Sonnety14 解析器由社区提交维护: 坏输入报错拒绝; 双端是活体抓取: 静默丢槽导入其余 — 场景不同哲学不同
- storage 兜底链长度差 (双端仅 localStorage.ytoken vs 第三方 YToken/token/TOKEN) — 双端靠
  credentials:'include' Cookie 兜底, 功能等价, 无需扩链

## 结论

1. 活体协议核心契约多源零分歧; 现行双端实现与 2026-10 活体旁证完全一致
2. 宽文法清单 = 安卓侧协议扩展批次的输入清单 (iOS 随后 parity 对齐)
3. data.list 在活体上的真实出现频率未知(候选仓为防御性编码), 真机冒烟时留意
