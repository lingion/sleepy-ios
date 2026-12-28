# Sleepy iOS v1.1.3

Direct school-system import adds two more systems, the weekly grid gets adjustable text settings, and opening a shared timetable file now asks whether to start a new timetable or add to an existing one. Calendar import and export now match class times correctly and include full event details, restoring a backup can replace your whole timetable in one undoable step, and VoiceOver reads full course details on the weekly grid and Today cards.

## What's New

### Two more direct school-import systems

Ellucian Banner (used by many universities in the United States and Canada) and Stud.IP (used by many German-speaking universities) are now supported for direct school-system import, alongside the existing systems. The school catalog, now 2,894 schools, includes new candidate schools using these two systems.

### Adjustable grid text and period headers

A new settings section lets you adjust the font size, number of text rows, vertical position and column width of the weekly-grid course cards, and the font size and width of the period headers on the left. Settings apply to the weekly grid, conflict cards, and the course-editor preview, in both the Classic and Liquid Glass themes, light and dark; the preview samples the real grid layout as you adjust it. Opening a course for editing now scrolls straight to and expands its own time slot.

### Choose new timetable or add when opening a shared file

Opening a timetable file from Files, Mail, or another app now asks whether to start a new timetable or add the courses to your current one, instead of always creating a new timetable. The Add Timetable and Add Course pages also gain a drafts entry: pick up or delete a saved import draft, listed by when it was saved.

## Improvements and Fixes

### Calendar import and export

- **Calendar fields are clearer and more complete.** Exported `.ics` files now include the term start date, declared total weeks, teacher and notes on every event, and mark events that use a fallback or no-time placeholder; specific-week courses export as one event per selected week with a matching marker so they round-trip as a single course.
- **Class times are looked up by period number, not list position**, so importing or exporting against a daily schedule with gaps, or one that includes a period numbered 0, no longer picks up the wrong period's time.
- If either the start or end of a class period can't be found, both the start and end fall back together to 08:00–09:00, instead of mixing a real time with a fallback and producing an event that ends before it starts.
- Long course names and notes are folded to calendar-file line-length conventions with the correct line endings, so very long text, including emoji, survives a round trip unchanged.
- Two specific-week courses with the same name, time and weeks but different rooms now stay as two separate courses after a round trip instead of merging into one.
- A calendar built from a timetable with date-specific bell schedules, when there is no holiday swap involved, keeps a specific-week course's identity instead of turning it into a different course type.
- Restoring a backup or migration package keeps fixed-date and specific-week courses intact; importing a calendar keeps single- and double-week courses and aligns term week numbers to the declared start date; specific-week courses export only on their selected weeks.
- Calendar import tells room and teacher text apart by what each line actually contains rather than its position, so an empty room no longer gets mistaken for the teacher; times written in UTC or with a time zone convert correctly; the imported calendar's name and each course's notes are kept.
- Table, spreadsheet and plain-text import recognize more ways of writing a weekday and report any row they had to skip; tab-separated plain text keeps empty columns instead of shifting the remaining fields over.
- Class periods outside the usual day (the rows before the first period or after the last) now round-trip through Sleepy's own share text and file format without being dropped.
- Importing a calendar explains why it failed and keeps the courses already written, instead of leaving you guessing.
- Sharing a timetable's web link, plain text, JSON or native file, and exporting a native file from the Export page, all now use today's effective schedule, including any date-specific bell-schedule changes, instead of sometimes falling back to the timetable's own stale schedule; an oversized web link now explains that the link is too long instead of a generic export-failed message.

### School (direct) import

- Hohai University's timetable parser and login-session detection are corrected; Ningbo City College of Vocational Technology's school portal now identifies itself as a desktop browser; several schools get a default class schedule when the source doesn't declare one.
- Nanning Normal University's login now goes through its unified single sign-on page.
- Schools on the Jinzhi system: a week-by-week substitute teacher and the real class-period clock times are fetched alongside the timetable, and the confirm page can export a troubleshooting package.
- The AI-recognition prompt now covers PDF, HTML, Excel, CSV and ICS files, not just screenshots, and the entry point no longer implies screenshots only; it also accepts Traditional Chinese week markers and an en dash in period ranges, and keeps a single-date course's exact date instead of snapping it to Monday; code-fence lines in an AI reply are ignored instead of being reported as unrecognized rows.
- The school list gains a troubleshooting-only entry that fetches and parses once to show you the result, without writing a draft or starting an import.
- The import confirm page now flags a course whose class period has no time in the schedule before you confirm, instead of failing afterward with a generic parse error.
- Schools whose Chaoxing system rejects a student login on the teacher-facing address now fall back automatically to the student address.
- The import confirmation dialog now caps its warnings list at four items (with a count of how many more), and shows how many additional rows were dropped beyond the first three, instead of an unmarked cut or an unbounded list.

### Timetables, drafts, undo and backup

- Restoring a backup can replace your current timetable entirely, name, start date, schedule and courses included, in one transaction you can undo.
- An import draft keeps courses whose class-period times were only partly filled in, and remembers which timetable it was headed for, restoring to the matching confirm or preview page.
- Deleting the current timetable, when it isn't the default one, switches back to the existing default instead of leaving the selection pointing at a deleted timetable; undoing or redoing a timetable deletion also restores its holiday-adjustment mapping.
- Turning a timetable's reminders on or off no longer uses up an undo step.
- The timetable you have selected is remembered across restarts and shared consistently by widgets, reminders and the watch app.
- A backup file that stores the Today widget's per-widget appearance settings under their original file name now imports correctly instead of losing that data.
- A holiday-calendar fetch that fails waits five minutes before retrying automatically; the manual refresh button in settings is unaffected.
- Overlap detection used when importing now matches what the conflict banner shows elsewhere, and a course is no longer silently dropped from an import just because it would add a third overlapping layer.
- Course counts shown when deleting a timetable, on the export page, and in import dialogs now all count the same way, matching the schedule and Mine pages.
- Deleting the last course in a timetable no longer hides the top bar's undo, redo, switch-table, add-course and share controls along with it — only the course area switches to an empty state.
- Deleting a timetable now also cancels the pre-class reminder banners already showing for its courses, instead of leaving them on screen.

### Widgets, Live Activity and Watch

- In the Liquid Glass theme, widget course color markers are distinguishable again instead of all collapsing to one flat tint, across the Today, Two-Day and week-grid widgets.
- The lock-screen widget now pages independently of the home-screen Today widget and always shows the date it's actually displaying; its circular style shows the real number of remaining courses instead of capping at three.
- Returning to "today" in the Today widget stays on today; week-list and week-view widgets' weekday labels follow the app's language, and week view supports the holiday strikethrough style; empty or out-of-term weeks show an explanation instead of a blank grid.
- A Live Activity shows the time remaining until class starts and counts down, instead of only switching once class has begun.
- The widget-appearance editor previews at the widget's real on-screen size instead of a squeezed or clipped layout.
- The watch app's week view and complications use the same day handling as the rest of Sleepy, so results no longer shift by a day in time zones west of China.

### Interface consistency and accessibility

- Text size, weight and color for each kind of heading, label and caption now match across pages, and between the Classic and Liquid Glass themes, light and dark.
- Spacing and minimum touch-target sizes were corrected on the schedule header, settings pages, the period-table editor, course-detail sheet, reminder and holiday settings, and the import and add-course pages.
- Dialogs, buttons, dividers, and loading and empty states across the app now share the same components and respond to Reduce Motion; on the export page, the share and calendar-import group dividers now show only in the Liquid Glass theme, matching how dividers are drawn elsewhere.
- VoiceOver now reads the weekday, period and time, and room on weekly-grid course cards, and on Today course cards it reads the period, time and room too, instead of only the course name.
- The slider used for opacity and similar settings gives a small tap of feedback as you drag past each step.

### Localization

- English, Japanese, Spanish and Traditional Chinese translations were filled in for location prompts, import diagnostics, conflict and course-count messages, and reminder and holiday text that had been left in Chinese.

## Known Limitations

- Ellucian Banner and Stud.IP import have been tested against sample responses only; importing with a real account at a Banner or Stud.IP school has not yet been confirmed.
- The Chaoxing student-endpoint fallback has been tested against sample responses only; importing with a real student account has not yet been confirmed.

## Verification

- Tests: 3343 unit cases, 12 skipped, 0 failures (Xcode 26.3, iOS Simulator, online CI).
- IPA: unsigned Release build `Sleepy-1.1.3-72.ipa`; SHA-256 `09d61852ff5de43b15ef7cbb96033c808b95e3d7459404a83046b10436867cb7`. The App Store / TestFlight build is signed and uploaded separately from the same code state.
- Build: version 1.1.3, build 72.

---

# Sleepy iOS v1.1.3

教务直连新增两个协议，周视图网格新增文字设置，打开分享来的课表文件会先问新建还是追加。日历导入导出修正了课节时间匹配与导出信息缺失等问题，恢复备份现在可以在一个可撤销的操作里替换整张课表，读屏也能在周视图网格和今日卡片上朗读完整的课程信息。

## 新增功能

### 教务直连新增两个协议

教务直连新增支持 Ellucian Banner（美国和加拿大多所高校使用）与 Stud.IP（德语区多所高校使用）两个协议，与现有协议并存。学校目录现有 2894 所学校，其中包含这两个新协议的新增候选学校。

### 网格文字与节次表头可调

新设置分区可以调整周视图网格课程卡片的字号、文字行数、垂直位置和列宽，以及左侧节次表头的字号和宽度。设置对周视图网格、冲突卡片和课程编辑页预览同时生效，经典与液态玻璃两种主题、浅色深色都适用；预览按真实网格布局取样。进入课程编辑页会自动展开并滚动到该课程所在的时段。

### 打开分享的课表文件时可选新建或追加

从「文件」、邮件或其他应用打开课表文件，现在会先问是新建一张课表还是把课程追加到当前课表，不再一律新建。添加课表页和添加课程页也新增草稿入口：可以按保存时间查看、恢复或删除已保存的导入草稿。

## 改进与修复

### 日历导入导出

- **日历字段更清楚完整。** 导出的 `.ics` 文件现在每个事件都带开学日期、声明的总周数、教师和备注，用到兜底时间或没有真实作息时会标出来；指定周次的课按选中的每一周各导出一个事件并带对应标记，保证回导后仍是同一门课。
- **按节次号查课节时间，不按列表位置查**，作息表有缺号或含第 0 节时，导入导出不会再取错节次的时间。
- 一节课的起止时间只要有一端在作息表里查不到，开始和结束会一起退回 08:00-09:00 的兜底时间，不再把真实时间和兜底时间混在一起、导致结束早于开始。
- 超长课程名和备注按日历文件的行长度规则折行并使用正确的行尾，超长文字（含 emoji）往返后保持不变。
- 两门课名、时间、周次都相同只是教室不同的指定周次课，往返后仍是两门课，不会被合并成一门。
- 由按日期切换作息（没有调休）的课表导出的日历，指定周次的课仍保留自己的课程类型，不会在回导后变成别的类型。
- 恢复备份或迁移包会保留固定日期课和指定周次课；导入日历会保留单双周课程并把学期周数对齐到声明的开学日期；指定周次的课只在选中的周次导出。
- 导入日历按每行实际内容识别教室和教师文字，不再按位置识别，教室为空时不会再被误认成教师；用 UTC 或带时区写的时间会正确换算；导入后保留原日历的课表名和每门课的备注。
- 表格、电子表格和纯文本导入能识别更多种星期写法，并上报被跳过的行；制表符分隔的纯文本保留空列，不会把后面的字段挤位。
- 正课时段之外的课节（第一节课之前、最后一节课之后那几行）现在能在 Sleepy 自己的分享文本和文件格式里往返，不会再丢失。
- 导入日历失败时会说明原因，并保留已经写入的课程，不用自己猜发生了什么。
- 分享课表的网页链接、纯文本、JSON 或原生文件，以及在导出页导出原生文件，现在都按当天生效的作息（含按日期切换的作息）解析，不再偶尔使用课表自己存的旧作息；网页链接过长时会说明链接太长，不再提示笼统的导出失败。

### 教务直连

- 修正河海大学的课表解析与登录状态判断；宁波城市职业技术学院的教务网页改为以桌面浏览器身份访问；多所学校在源数据没有声明作息时补上默认作息表。
- 南宁师范大学的登录改为走统一身份认证单点登录页面。
- 金智系统的学校：抓取课表的同时会一并取回按周换人的教师和真实的课节时间，确认页可以导出排查包。
- AI 识别提示词现在覆盖 PDF、HTML、Excel、CSV 和 ICS 文件，不再只提截图，入口说明也不再只提截图；还支持繁体的周次标记和节次区间里的短横线，单次课保留原日期而不会被归到周一；AI 回复里的代码围栏行会被忽略，不再当成无法识别的行上报。
- 学校列表新增「排错测试」入口：只抓取和解析一次并展示结果，不写草稿也不进入导入。
- 导入确认页现在会在确认前就提示课程缺少对应的作息时间，不用等到写入失败才看到笼统的解析错误。
- 超星系统在教师端地址拒绝学生登录的学校，现在会自动改用学生端地址。
- 导入确认弹窗现在把提示信息限制在最多 4 条（并显示还有多少条），丢弃的行超过前 3 条时也会显示还有多少条，不再是不加提示的截断或不加节制的罗列。

### 课表、草稿、撤销与备份

- 恢复备份时可以把当前课表整个替换掉，名称、开学日期、作息和课程都会换成备份内容，整个过程在同一个可撤销的操作里完成。
- 导入草稿会保留作息只填了一半的课程，并记住原本要导入到哪张课表，恢复时会回到对应的确认页或预览页。
- 删除当前课表时，如果它不是默认课表，会自动切回现有的默认课表，不会让选中记录继续指向一张已删除的课表；撤销或重做删除课表时也会一并恢复它的调休映射。
- 开关课表的提醒不再占用一步撤销记录。
- 选中的课表在重启后仍记得，并且小组件、提醒和手表端共用同一个选中结果。
- 存着今日小组件逐个外观设置、按原始文件名保存的备份文件现在能正确导入，不会再丢失或读错这部分数据。
- 节假日信息拉取失败后五分钟内不会自动重试；设置页里手动点的刷新按钮不受这个限制。
- 导入时使用的课程重叠判定现在和别处显示的冲突提示一致，不会再因为会形成第三层重叠就把某门课悄悄从导入结果里去掉。
- 删除课表确认、导出页和导入弹窗里显示的课程数量现在统一口径，和课表页、我的页一致。
- 删除当前课表的最后一门课时，不会连带隐藏顶栏的撤销、重做、切换课表、添加课程和分享入口——只有课程区会换成空状态。
- 删除课表时，会一并撤掉它的课程已经显示在通知里的课前提醒，不会再留下过期的提醒横幅。

### 小组件、实况活动与手表

- 液态玻璃主题下，今日、两日与周网格小组件的课程颜色标记恢复可辨识度，不再整体变成同一种色调。
- 锁屏小组件现在有自己独立的翻页记录，不再跟桌面今日小组件联动，标题始终显示它实际展示的日期；圆形样式显示真实的剩余课程数，不再固定封顶在 3。
- 今日小组件回到「今天」后会留在今天；本周列表与本周课表小组件的星期标题会跟随应用语言；本周课表小组件支持节假日删除线样式；一周都没课或学期之外时显示说明文字，不再是空白网格。
- 实况活动会显示距离上课还有多久并倒计时，不再要等上课后才切换显示。
- 小组件外观编辑页的预览改按小组件的真实尺寸渲染，不再被压扁或裁切。
- 手表端的本周视图和表盘复杂功能使用和应用其余部分一致的日期换算方式，在比北京时间靠西的时区不会再整体错位一天。

### 界面一致性与无障碍

- 各类标题、标签和说明文字的字号、字重和颜色在不同页面之间统一，经典与液态玻璃两种主题、浅色深色都一致。
- 课表页头部、设置页、作息表编辑页、课程详情弹层、提醒与节假日设置、导入与添加课程页的间距和最小触控尺寸已修正。
- 全应用的弹窗、按钮、分隔线以及加载态、空状态统一为共享组件，并响应减弱动态效果设置；导出页里分享与日历分组的分隔线现在只在液态玻璃主题下显示，和其他地方的分隔线表现一致。
- 周视图网格课程卡片的读屏内容现在会朗读星期、节次、时间和教室；今日页课程卡片的读屏不再只朗读课程名，也会朗读节次、时间和教室。
- 不透明度等设置项的滑杆拖动经过每一档都会有一次轻触反馈。

### 多语言

- 补齐了此前遗留为中文的英语、日语、西班牙语和繁体中文译文，涉及定位提示、导入排查提示、冲突与课程数量提示，以及提醒和节假日相关文案。

## 已知限制

- Ellucian Banner 与 Stud.IP 的导入目前只用样例响应测试过，真实账号在这两个协议的学校上的导入效果尚待确认。
- 超星学生端备用接口的回退逻辑目前只用样例响应测试过，真实学生账号的导入效果尚待确认。

## 验证

- 测试：3343 项单元用例，跳过 12 项，0 失败（Xcode 26.3，iOS 模拟器，线上 CI）。
- IPA：无签名 Release 构建 `Sleepy-1.1.3-72.ipa`，SHA-256 为 `09d61852ff5de43b15ef7cbb96033c808b95e3d7459404a83046b10436867cb7`。App Store / TestFlight 构建为同一代码状态的签名包，另行上传。
- 构建：版本 1.1.3，构建号 72。
