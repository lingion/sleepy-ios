# Sleepy iOS v1.0.67

## What's New

- Timetable, reminders, widgets, and the watch app now match Android v1.0.67 behaviour: zero-week recovery checks, import gap inference, WakeUP share metadata, combined bell schedules, archive codecs for timetable and enrolment sources, and manual WebDAV backup.
- QDU combined bell schedule scripts, ChengFang postgraduate parsing, and portable enrolment source updates.
- Calendar export writes to the system calendar. Class hours can mute notifications on a schedule.
- Timetable gestures and concurrent-column layout, theme and WebDAV settings screens, and an iOS 15 fix for the blank strip that appeared above the grid while swiping between weeks.
- Options the device cannot use are hidden. On iOS versions below 26 the Liquid Glass interface style and its group heading are not shown.
- Widgets support tapping to change day or pick a timetable, a Lock Screen course widget, and an Apple Watch companion. Widget entities use stable string IDs that are mapped back to database IDs when loading.
- Configuration, date, and rendering hot paths are cached. The Today and Week tabs stay resident. Widgets and the watch use a lightweight SQLite channel.
- Today can be the default start page and root home tab.

## Fixes

- Opening a shared timetable from a widget no longer crashes at launch. WAL mode is set outside the write transaction.
- Release builds no longer pass the custom Swift flags that caused repeated `EnvironmentObject` crashes at launch.
- The JW login screen body is split into sub-views so it type-checks on Swift 6.

## Known Limitations

- End-to-end UI flow is about 1.6 to 1.8 times faster than the previous release in measured reruns, short of the 3 times target. Hot-path benchmarks improved more (about 110 times for preference and date lookups, about 9 times for the grid pipeline), but these do not equal perceived smoothness. Frame rate on a physical device has not been measured.
- Built and verified with Xcode 14.3 on the iOS 16.4 simulator and installed on an iPhone 6s Plus (iOS 15.8.8). The iOS 17 interactive widgets and the iOS 26 glass appearance compile under version guards and pass CI on Xcode 26.3, but have not been run on an iOS 17+ or iOS 26 device.
- The watch app and complications pass the watchOS build and core algorithm tests but have not been run on a paired physical watch.
- Online login to a university portal, read-write against a real WebDAV server, and adding multiple widget instances from the Home Screen have not been verified end to end.
- The IPA is unsigned. Install through AltStore or re-sign it yourself. City boundaries are lossless.
- University import availability depends on each university's portal. A directory entry does not guarantee a successful import.

## Alignment Status

- Aligned to Android v1.0.67: data validation, migration codecs, WebDAV backup, enrolment parsing, reminders and class mute, timetable UI, theme settings, widgets, watch app, capability gating, performance.
- Not yet aligned: none known. Items above that are code-complete but not verified online are listed under Known Limitations.

## Verification

- Full unit run on Xcode 26.3 CI: 2,766 tests, 12 skipped, 0 failures.
- Build and tests passed in CI on the merge commit; the Release archive was built from the same master commit.
- Release archive: unsigned IPA, 8,904,554 bytes (8.49 MiB), below the 10 MiB limit.
- City boundary asset: 434,796 bytes, lossless.

## Build

- IPA SHA-256: `484ac86e1bd677b7922ca707aa31a5e4010999ea68030c9e228296d0aa3e3331`.
- Source: `lingion/sleepy-ios` default branch `master`, commit `0f2c8e401cee6803d80231636172eb2ac8ecc02f`.
- Version: `1.0.67`; build: `67`.

---

# Sleepy iOS v1.0.67

## 新增功能

- 课表、提醒、小组件与手表应用对齐 Android v1.0.67：零周数恢复校检、导入间隙推算、WakeUP 分享元数据、组合作息、课表与教务来源归档编解码、WebDAV 手动备份。
- 新增 QDU 组合作息脚本、成方研究生解析与便携来源更新。
- 日历导出写入系统日历；上课时段可按计划静音通知。
- 课表手势与并发列布局、主题与 WebDAV 设置界面；修复 iOS 15 左右翻周时网格顶部出现空白的问题。
- 设备不支持的选项不再显示：iOS 26 以下不呈现液态玻璃界面风格及其分组标题。
- 小组件支持点击切日与选表，新增锁屏课程小组件与 Apple Watch 伴侣应用；小组件实体使用稳定字符串 ID，加载时映射回数据库 ID。
- 缓存配置、日期与渲染热路径；首页与周页签常驻复用；小组件与手表改用轻量 SQLite 数据通道。
- 可将今日页设为默认启动页与根主页。

## 修复

- 从小组件打开共享课表时不再在启动阶段崩溃；WAL 模式改在写事务外设置。
- Release 构建不再传入导致启动时反复因 `EnvironmentObject` 注入失败而闪退的自定义 Swift 标志。
- 教务登录页拆分为子视图，可在 Swift 6 下完成类型检查。

## 已知限制

- 端到端界面流程在复跑中比上一版快约 1.6 至 1.8 倍，未达到快 3 倍的目标。热路径基准提升更大（配置与日期查询约 110 倍，网格管线约 9 倍），但这不等于实际流畅度。真机帧率尚未测量。
- 使用 Xcode 14.3 在 iOS 16.4 模拟器构建验证，并安装到 iPhone 6s Plus（iOS 15.8.8）。iOS 17 交互式小组件与 iOS 26 玻璃外观已在条件编译下通过 Xcode 26.3 的 CI，但未在 iOS 17+ 或 iOS 26 设备上实际运行。
- 手表应用与表盘小组件通过 watchOS 构建与核心算法测试，未在真实配对手表上运行。
- 真实学校教务在线登录、真实 WebDAV 服务器读写、在桌面长按添加多个小组件实例，尚未端到端验证。
- IPA 未签名，请通过 AltStore 安装或自行重签。城市边界为无损数据。
- 教务导入可用性取决于各校服务；目录条目不保证导入成功。

## 对齐状态

- 已对齐 Android v1.0.67：数据校检、迁移编解码、WebDAV 备份、教务解析、提醒与上课静音、课表界面、主题设置、小组件、手表、能力门控、性能。
- 尚未对齐：暂无已知项。已写代码但未在线验证的内容见上方已知限制。

## 验证

- Xcode 26.3 CI 全量单元测试：2,766 项，跳过 12 项，失败 0 项。
- 合并提交在 CI 上构建与测试通过；Release 归档由同一 master 提交构建。
- Release 归档：未签名 IPA，8,904,554 字节（8.49 MiB），低于 10 MiB 上限。
- 城市边界资源：434,796 字节，无损。

## 构建

- IPA SHA-256：`484ac86e1bd677b7922ca707aa31a5e4010999ea68030c9e228296d0aa3e3331`。
- 来源：`lingion/sleepy-ios` 默认分支 `master`，提交 `0f2c8e401cee6803d80231636172eb2ac8ecc02f`。
- 版本：`1.0.67`；构建号：`67`。
