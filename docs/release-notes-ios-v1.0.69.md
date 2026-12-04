# Sleepy iOS v1.0.69

## Release Highlights

- **Educational Affairs & School Catalog Sync**: Synced `schools.json` and `school_cities.json` with Android `main` (2,890 school entries including Tongji University Graduate and Qingdao City University), updated ECUPL script mask/source handling, undergrad HTML candidate extraction, and Kingo `#kbDiv` parsing.
- **Import Diagnostics & Redaction**: Added structured `JwDiagnosticSnapshot` export on import success with automatic redaction for cookies, tokens, URLs, and embedded secrets, plus Liquid Glass floating toolbar controls in the WebView importer.
- **Course Editor & Non-Contiguous Weeks (`selectedWeeks`)**: Added database schema v19 (`selectedWeeks`), native/share format compatibility, `MultiWeekPicker` for non-contiguous week selection, same-name course detection prompt, and `EditTableScreen` focus trigger.
- **Today, Nearest Busy Day & Widgets**: Added `NearestBusyDayTrigger` and 6 scope toggles (Schedule, Today, and 4 widget families) with `回到今天` / `最近有课的一天` quick navigation, `CourseListScreen` grouping by shared teacher/room, `WidgetGalleryScreen` cooldown opacity polish, and Liquid Glass `SettingsTopBar` on `AllTablesScreen`.

---

# Sleepy iOS v1.0.69

## 本次更新

- **教务与学校目录同步**：同步 Android `main` 最新 `schools.json` 与 `school_cities.json`（含 2,890 条学校条目，补充同济大学研究生、青岛城市学院等），对齐 ECUPL 脚本遮罩与源码处理、本科通用 HTML 候选提取及金智/青果 `#kbDiv` 解析。
- **导入诊断与脱敏**：新增导入成功后的结构化 `JwDiagnosticSnapshot` 诊断快照导出，自动脱敏 Cookie、Token、URL 及内嵌敏感信息，并更新 WebView 导入页 Liquid Glass 悬浮顶栏与采集按钮。
- **课程编辑与非连续周次（`selectedWeeks`）**：新增数据库 v19 `selectedWeeks` 字段及原生/分享格式编解码，支持多选非连续周次（`MultiWeekPicker`）、同名课程提示合并，以及课表编辑页自动聚焦触发。
- **今日视图、最近有课日与小组件**：新增最近有课日触发模式（`NearestBusyDayTrigger`）及 6 项适用范围开关（课表、今日视图与 4 种小组件），支持「回到今天 / 最近有课的一天」快捷切换；优化课程列表同教师同教室合并、小组件预览冷却期透明度及多课表页 Liquid Glass 顶栏。
