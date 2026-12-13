# Sleepy iOS v1.1.0

Widgets get per-widget appearance controls, timetables can be shared as encrypted web-preview links, and week navigation, course menus, and settings layout all get an overhaul. Existing data and widget bindings carry over unchanged.

## What's New

### Per-widget appearance controls

Each of the 7 registered widget kinds can now have its own background opacity and background color. Widgets follow the app theme by default; you can also pick a preset or custom color and preview it live while editing, with the preview pinned above the editing controls. Today and Two-Day widgets add a course color-marker style and a toggle for the remaining-course capsule. Appearance settings are included in backup export and import. The per-instance opacity control originated in contributor @PE884818's Today-widget implementation on Android (PR #505, carried forward via #510); this release brings the full appearance controls to iOS.

### Encrypted timetable web previews

Create a web-preview link from the schedule share sheet or the export page. The timetable is compressed and encrypted with AES-128-GCM before it goes into the link, so the URL carries an encoded token instead of readable timetable text. Links interoperate with Android and the web preview: a link made on any platform opens on the others, and iOS encoding matches the web reference token byte for byte.

### Restore automatic group colors

If you assigned a custom group color to a course, the course editor now has a "restore default" action that returns it to the automatic color. The change applies when you save; leaving without saving discards the draft. Available in all five app languages.

## Improvements and Fixes

- **Liquid Glass importing no longer stalls.** Switching period tables on the import confirm page under the Liquid Glass theme no longer freezes or swallows taps, and import preview dialogs render more smoothly.
- **Smoother week navigation.** Gesture-based week changes sync the selected week after the page transition settles, and the edge stretch is gone. A cancelled edge page-turn returns a dragged course card to its original position so you can keep dragging across weeks.
- **Course menus no longer get clipped.** In the rightmost visible course column, long-press menu actions stack vertically so they no longer run off the screen edge. Taps on the empty gaps between stacked actions pass through the menu and dismiss it.
- **Week paging no longer misfires course popups.** Paging and scrolling the week view no longer accidentally opens course details.
- **Settings are easier to scan.** The Mine page groups entries into four sections with status summaries and direct stat shortcuts. The 29 Schedule Display controls now live in collapsible sections (collapsed by default), and subpages share consistent top-bar scrolling.
- **Undo-history depth accepts digits only.** Letters and symbols no longer linger in the field when you type them; the count is capped at 6 digits.
- Period-table editing shows distinct titles for creating vs. editing; the About page no longer repeats its version heading; the widget editor's preview section title is localized in all five languages.
- **Upgrade safety.** The database migration chain and widget binding storage are untouched this release; regression tests seed a v1.0.69-shaped database and verify every field survives the update, and widgets without appearance records render exactly as before.

## Known Limitations

- Widget appearance rendering has not been verified across a physical-device matrix of wallpapers, iOS versions, and screen sizes; actual rendering can vary.
- Opening a web-preview link requires a browser and an internet connection.
- iOS 26-specific behaviors and the watch app have not been verified on physical devices this release.

## Alignment Status

- Aligned to Android v1.1.0 (Android tag v1.1.0; alignment milestone recorded in this repo as tag a.v.1.1.0): per-widget appearance (#510/#533), encrypted share links (#520), group-color restore and draft semantics (#521), week navigation and cross-week drag (#529/#530/#533), settings regroup (#519/#524/#531), editor titles and About cleanup (#523/#525).
- Not applicable to iOS: Android-only engineering changes (#518/#522/#526/#527/#528).

## Verification

- Tests: [UNIT_TOTAL] unit cases, 0 failures, 0 errors (Xcode 26.3, iOS Simulator, CI on the release commit).
- UI tests: all UI classes touched since v1.0.69 re-run per class on master, all green.
- IPA: unsigned Release build `Sleepy-1.1.0-[BUILD].ipa`; SHA-256 in the attached `SHA256SUMS.txt`. The App Store / TestFlight build is signed and uploaded separately from the same commit.
- Build: version 1.1.0, build [BUILD].
- Upstream contributors: @PE884818 (Today-widget opacity, Android PR #505 carried via #510) and @jim139129 (Android PRs #523/#524/#525/#529/#530/#531 whose behaviors this release ports).

---

# Sleepy iOS v1.1.0

小组件新增逐个外观配置，课表可生成加密网页预览链接分享，翻周、课程菜单与设置布局同步改版。现有数据与小组件绑定在更新后原样保留。

## 新增功能

### 小组件支持逐个外观配置

7 种已注册小组件现在都可以分别设置背景不透明度与底色。默认跟随应用主题，也可以选预设色或自定义颜色，编辑时实时预览，预览固定在编辑控件上方。今日与双日小组件新增课程颜色标记样式，并可开关剩余课程胶囊。外观设置随备份一起导出与导入。按实例调节不透明度的能力源自贡献者 @PE884818 在安卓端的今日小组件实现（PR #505，经 #510 保留延续）；本版本把完整外观配置带到 iOS。

### 加密课表网页预览

从课表分享弹窗或导出页生成网页预览链接。课表内容先压缩、再用 AES-128-GCM 加密后编码进链接，URL 中是编码令牌而非可读课表文本。链接与安卓端和网页预览互通：任一平台生成的链接都能在其他端打开，iOS 编码与网页参考令牌逐字节一致。

### 恢复课程组色的默认自动配色

曾为课程设过自定义组色的话，课程编辑页新增「恢复默认」操作，一键回到自动配色。保存课程时生效；不保存直接离开则丢弃草稿。五套应用语言全部可用。

## 改进与修复

- **液态玻璃主题下导入不再卡死。** 导入确认页切换作息表不再卡顿或吞点击，导入预览弹窗渲染更流畅。
- **翻周更顺畅。** 手势翻周等页面切换稳定后再同步选中周，取消边界拉伸。边缘翻页被取消时，拖动中的课程卡回到原位，可以继续跨周拖动。
- **课程菜单不再被裁切。** 最右侧可见课程列的长按菜单改为竖排，不再伸出屏幕边缘；竖排动作之间的空档点击穿透菜单容器，照常收起浮层。
- **翻周不再误触课程弹窗。** 周视图翻页与滚动不会再误开课程详情。
- **设置页更容易查找。** 「我的」页按四组整理入口，带状态摘要与统计直达；「课表显示」29 项设置改为折叠分组（默认收起）；各级子页统一顶栏滚动行为。
- **撤销历史数量只接受数字。** 输入的字母与符号不再滞留在输入框里，数量上限 6 位。
- 作息表编辑页区分新建与编辑标题；关于页去掉重复的版本标题；小组件编辑页预览分区标题补齐五语。
- **升级安全。** 本版本数据库迁移链与小组件绑定存储零改动；回归测试以 v1.0.69 形态种子库逐字段验证更新后数据保留，无外观记录的存量小组件渲染与从前完全一致。

## 已知限制

- 小组件外观尚未完成覆盖不同壁纸、iOS 版本与屏幕尺寸的真机矩阵验收，实际显示效果可能有差异。
- 打开网页预览链接需要浏览器和网络连接。
- iOS 26 专属行为与手表端本版本未做真机验证。

## 对齐状态

- 已对齐安卓 v1.1.0（安卓 tag v1.1.0；本仓对齐里程碑 tag 为 a.v.1.1.0）：小组件外观（#510/#533）、加密分享链接（#520）、组色恢复与草稿语义（#521）、翻周与跨周拖课（#529/#530/#533）、设置重组（#519/#524/#531）、编辑页标题与关于页整理（#523/#525）。
- 不适用于 iOS：安卓纯工程变更（#518/#522/#526/#527/#528）。

## 验证

- 测试：[UNIT_TOTAL] 项单元用例，0 失败 0 错误（Xcode 26.3，iOS 模拟器，发布 commit 上的 CI）。
- UI 测试：v1.0.69 以来触改的全部 UI 类在 master 按类实跑，全绿。
- IPA：无签名 Release 构建 `Sleepy-1.1.0-[BUILD].ipa`，SHA-256 见随附 `SHA256SUMS.txt`。App Store / TestFlight 构建为同一 commit 的签名包，另行上传。
- 构建：版本 1.1.0，构建号 [BUILD]。
- 上游贡献者：@PE884818（今日小组件不透明度，安卓 PR #505 经 #510 延续）与 @jim139129（本版本移植其安卓 PR #523/#524/#525/#529/#530/#531 的行为）。