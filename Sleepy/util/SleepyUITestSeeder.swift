// SleepyUITestSeeder.swift — G5+ 全交互面测试的数据种子
// XCUITest 走 UI 无法直接建库;启动参数 -SLEEPY_UI_TEST_SEED 触发:
//   清空两表 → 建"我的课表"(本周一~五, 本周=第1周) + 4 门课 → 默认表。
// 种子数据确定性: 固定 startDate 使 currentWeek==1, 课程全落第 1 周。

import Foundation

#if DEBUG
enum SleepyUITestSeeder {
    static func seed(database: AppDatabase) {
        // 语言复位: 语言切换测试会持久化 KEY_LANG/AppleLanguages, 残留会污染
        // 后续依赖系统语言(launch args -AppleLanguages)的用例 → 每次种子清零。
        // (L10n 现在跟随 AppPrefs 保存值 ← 原 wrapDefault 语义)
        UserDefaults.standard.removeObject(forKey: "language")
        UserDefaults.standard.removeObject(forKey: "AppleLanguages")

        // 偏好复位(串行套件防污染): 设置页测试会真实写库这些偏好, 残留会改变
        // 后续 suite 的启动形态 —— 实证链: MineSettings 把 Mon 关进 visible_days →
        // 后续 ScheduleFlow 种子课"高等数学"(周一)整列消失; 启动视图被改 "full" →
        // grid 用例起步即在 Week 模式。逐 key 复位到出厂默认(= AppPrefs 各 getter
        // 的 ?? 兜底值), 每个带种子用例拿到的都是干净出厂态。
        let d = AppPrefs.shared.sharedBackedStore
        // A seeded scenario starts in Classic unless NSArgumentDomain explicitly
        // requests native glass. Restarts without the seed retain the saved style.
        d.removeObject(forKey: AppPrefs.KEY_UI_STYLE)
        d.removeObject(forKey: AppPrefs.KEY_DOCK_THEME)
        AppPrefs.shared.setUiStyle(AppPrefs.shared.getUiStyle())
        d.removeObject(forKey: AppPrefs.KEY_VISIBLE_DAYS)   // 出厂 1..7 全显
        d.removeObject(forKey: AppPrefs.KEY_SHOW_DATE)      // 出厂 true
        d.removeObject(forKey: AppPrefs.KEY_START_VIEW)     // 出厂 "cards"("cards")
        // Pinch commits persist across app launches; each seeded scenario starts at 52pt rows.
        // A restart without the seed flag still verifies the committed scale unchanged.
        d.removeObject(forKey: AppPrefs.KEY_GRID_ROW_SCALE)  // 出厂 1.0
        d.removeObject(forKey: AppPrefs.KEY_NAV_DOCK)       // 出厂 false(贴底)
        d.removeObject(forKey: AppPrefs.KEY_DISPLAY_MODE)   // 出厂 time(允许 launchArgs 覆盖)
        d.removeObject(forKey: AppPrefs.KEY_WEEK_TWO_COLUMN)
        d.removeObject(forKey: AppPrefs.KEY_WEEK_TWO_COLUMN_MODE)
        d.removeObject(forKey: AppPrefs.KEY_WEEK_HIDE_EMPTY_DAYS)
        d.removeObject(forKey: AppPrefs.KEY_UNDO_DEPTH)
        UndoManager.shared.applyMaxDepth(AppPrefs.DEFAULT_UNDO_DEPTH)
        d.removeObject(forKey: "settings_expanded_sections") // 折叠卡展开集(GeneralSettings 持久化)
        d.removeObject(forKey: "settings_display_expanded_sections") // 课表显示页折叠卡展开集(v1.1.0 独立键, 同样防用例间渗漏)
        // 竖排标点替换开关(方案B): testGeneralToggles 真实点按 → 持久化; UI 测试
        // terminate 不清容器, 残留经 Xcode14 串行的共享 app 容器渗入 SleepyTests
        // (WidgetLogicTests.testTokenizePunctPlanA / VersionAndUpdateTests 断言出厂
        //  false)→ 套件红。复位到出厂 false 断链。
        d.removeObject(forKey: AppPrefs.KEY_VERT_PUNCT_REPLACE)

        do {
            try database.dbQueue.write { db in
                try db.execute(sql: "DELETE FROM courses")
                try db.execute(sql: "DELETE FROM time_tables")
                try? db.execute(sql: "DELETE FROM sqlite_sequence WHERE name IN ('courses', 'time_tables')")
            }
        } catch { return }

        // 学期起点必须锚定 App 民事日时区(Asia/Shanghai): DateUtils.parseDate/
        // currentWeek 都按上海周界换算, 这里若跟设备时区(UTC CI 与 Asia/Shanghai
        // 之间有 >8h 偏移), 种子周一会被算成 App 域的下一周/上一周 → 冷启动不在
        // Week 1, 翻周基准整体错位。
        let todayKey = HolidayTransferOps.dayKey(Date())
        let monday = DateUtils.mondayOf(DateUtils.parseDate(todayKey)!)
        let startDate = DateUtils.fullDate(monday)

        var table = TimeTableEntity(
            name: "我的课表", startDate: startDate, maxWeek: 20,
            nodesPerDay: 12, timeJson: TimeTableUtils.DEFAULT_TIME_JSON,
            color: "#FF6750A4", isDefault: true)
        #if !os(watchOS)
        if ProcessInfo.processInfo.arguments.contains("-SLEEPY_UI_TEST_VERIFIED_JW") {
            let fixture = JwSchoolInfo(sortKey: "", name: "Fixture School",
                url: "http://127.0.0.1:1/", type: "qz")
            table.jwSchoolSourceJson = JwImportDraftCodec.toSchoolSourceJson(fixture)
            table.jwSchoolSourceVerified = true
        }
        #endif
        guard (try? database.timeTableDao.insert(table)).map({ $0 > 0 }) == true else { return }
        table.id = (try? database.timeTableDao.getAll().first?.id) ?? 0
        guard table.id > 0 else { return }

        // Explicit fixture for holiday UI scenarios; never depends on a live holiday feed.
        if ProcessInfo.processInfo.arguments.contains("-SLEEPY_UI_TEST_HOLIDAYS") {
            let year = Calendar.gregorianCST.component(.year, from: Date())
            func date(_ suffix: String) -> Date { DateUtils.parseDate("\(year)-\(suffix)")! }
            HolidayManager.replaceDiskYears([
                year: "[{\"date\":\"\(year)-01-01\",\"name\":\"New Year\",\"type\":\"public_holiday\"},{\"date\":\"\(year)-01-04\",\"name\":\"Make-up\",\"type\":\"transfer_workday\"}]",
                year + 1: "[]"
            ])
            AppPrefs.shared.setHolidayRanges([
                HolidayRange(id: "ui-removed", name: "Removed holiday", startDate: date("02-01"),
                             endDate: date("02-01"), type: HolidayRangeOps.REMOVED, sourceKey: nil)
            ])
            AppPrefs.shared.setHolidayTransfers(table.id, [
                HolidayTransferEntry(sourceDate: date("03-01"), targetDate: date("03-02"), segmentId: "orphan")
            ])
        }

        // 4 门课: 周一1-2 高数 / 周二3-4 英语 / 周三5-6 物理 / 周五1-2 体育
        // ★ 固定 id 1..4: sleepy://course/N 深链测试需确定性定位(自增 id 跨种子漂移)
        // 2026-10-29: 显式非哨兵色 → 走自定义色路径(不经黄金角派生), 截图配色确定且多样
        let courses: [(Int64, Int, Int, Int, String, String, String, String)] = [
            (1, 1, 1, 2, "高等数学", "张老师", "教 1-101", "#FF9FA8DA"),
            (2, 2, 3, 4, "大学英语", "李老师", "外楼 202", "#FFA5D6A7"),
            (3, 3, 5, 6, "大学物理", "王老师", "理楼 305", "#FFFFE082"),
            (4, 5, 1, 2, "体育", "赵老师", "操场", "#FF80CBC4"),
            // 2026-10-29: 周四课 — 让"今日"tab 截图非空态(ASC 商店图); 测试断言已核过无影响
            (5, 4, 3, 4, "数据结构", "刘老师", "理楼 408", "#FFF48FB1"),
        ]
        var seededCourses: [CourseEntity] = courses.map { (id, day, sn, en, name, teacher, room, color) in
            var c = CourseEntity(
                groupId: "seed-group-\(id)", tableId: table.id,
                courseName: name, teacher: teacher, room: room,
                day: day, startNode: sn, step: en - sn + 1,
                startWeek: 1, endWeek: 20, type: 0, color: color)
            c.id = id
            c.note = ""
            return c
        }

        if ProcessInfo.processInfo.arguments.contains("-SLEEPY_UI_TEST_DENSE_WEEK") {
            let conflicting: [(Int64, String, String, String)] = [
                (101, "International Economics and Comparative Public Policy", "08:30", "09:55"),
                (102, "Introduction to Applied Mathematics and Data Modeling", "08:45", "10:20"),
                (103, "Mechanical Engineering Design and Systems Analysis", "08:50", "10:30")
            ]
            for (id, name, start, end) in conflicting {
                var course = CourseEntity(groupId: "dense-week-\(id)", tableId: table.id, courseName: name,
                                          day: 3, startNode: 1, step: 3, startWeek: 1, endWeek: 20, color: "")
                course.id = id
                course.ownTime = true
                course.startTime = start
                course.endTime = end
                seededCourses.append(course)
            }
        }

        try? database.dbQueue.write { db in
            for course in seededCourses {
                try database.courseDao.insertKeepIdInDb(db, course)
            }
        }
    }
}
#endif
