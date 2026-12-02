# SWJTU 现状代码阅读 — iOS master d3db133 (2026-12-02)

基线: iOS master d3db133 (PR #86 合并态) + Android v1.0.67 oracle 脚本 (tag d0567a260)

## Parser (Sleepy/data/jw/JwYethanParser.swift, 201 行)

- classTimeRegex 锚定单段文法 `^([0-9、\-]+)周\s*星期(.)\s*([0-9\-]+)节$`, 不匹配即丢槽
- classTimeN/classPlaceN 循环 1...40, 与四源共识上界一致
- 周次: 顿号分隔 + '-' 区间, 无奇偶(单双周)过滤, 周次 1..30 边界
- 课名只读 courseName, 教师只读 staffName, 无别名链/第二教师字段
- roomOf 括号逻辑: 双括号剥教师, Online 保留, 单括号 CJK 保留

## Fetch 层 (Sleepy/ui/screen/imports/JwFetchJs.swift YethanFetchJs.js)

- 端点 GET /yethan/common/course-schedule/student-course-schedule
- cookie-first ytoken: document.cookie 正则命中即用, localStorage.ytoken 兜底
- Promise.all 课表 + common-config 双请求
- 成功业务码: 00000 或 0
- config: data.termLessonStr (逗号分隔 13 时段) + data.termStartDate
- 401/A0230/A0422 过期判定 + 微信/密码页 loginHint 诊断文案

## 作息 (JwYethanPeriods)

- fallback 13 节表 08:00-21:55 (与官方公告 news.swjtu.edu.cn/info/1020/80965.htm 逐分钟一致)
- from(config:) 解析 termLessonStr + termStartDate

## 消费链

JwWebViewLoginScreen TYPE_YETHAN dispatch → handleWiseduResult 消费 periods (configCode/cfgKind 日志 + fallback 提示条)

## 本批对照结论

- 四源(拾光/Sonnety14 courses/chato/Classy/EasyKeBiao)+官方公告对上述全部契约点零分歧
- 候选揭示宽文法形态(data.list 包裹/课名三级回退/staffNameOther/周次宽文法/classTime 多段文法/仅周次形态/borrow* 位图/裸 semesterStartDate)双端共同未支持 — 见 protocol-matrix.md, 宽化归安卓侧批次
