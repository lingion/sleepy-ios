// UpgradeSafetyRegressionTests.swift — 升级安全回归 (Task 7 A 线)
// 历史事故线「用户升级后数据丢失」的回归防线, 四组锁:
//   A1 旧形态库喂真实 migrator = 数据零丢失。两个口径:
//      a) v1 形态库 (只有 v1 两张基础表) 走全迁移链 v4..v19, 旧行逐字段保留
//         + 默认回填 + issue#40 节次表回填;
//      b) v1.0.69 = v19 终态库 (DDL + grdb_migrations 全标识, 与真实用户库同形)
//         同版本重开, 全行逐字段相等; 未来迁移追加 (v20 探针) 旧列零变化。
//   A2 迁移失败保原库 = throws 响亮失败 (真触发) + 生产入口 fatalError 结构锁
//      (禁止临时空库顶替, AppDatabase.swift convenience init 的 catch 分支)。
//   A3 同库二次打开幂等 = 全表逐行不变。
//   A4 grdb_migrations 标识集合与注册清单一致 (17 条覆盖 v1..v19,
//      v2/v3 无独立迁移 — 防改标识导致老库重跑建表迁移)。
// 手法沿用 MigrationV7toV10Tests: 手工 DDL 种子库 + AppDatabase 真实 migrator。
// GRDB Migration.run 不容忍 SQL 错误 (无 duplicate-column 忽略), 因此终态种子
// 必须带 grdb_migrations 标识 — 真实 v1.0.69 用户库正是这个形态。

import XCTest
import GRDB
@testable import Sleepy

final class UpgradeSafetyRegressionTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("upgrade-safety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
        try super.tearDownWithError()
    }

    private func dbURL(_ name: String = "sleepy.db") -> URL {
        tempDir.appendingPathComponent(name)
    }

    /// 注册标识唯一真源锁定: v1..v19 中实际存在的 17 条 (v2/v3 无独立迁移,
    /// v1.createTimeTables/v1.createCourses 两条同属 v1)。任何人改标识/删迁移
    /// → 全新库/全链库集合对不上 → 本测试先红; 改标识还会让终态老库重跑
    /// 建表迁移 (db.create 无 ifNotExists, 表已存在即抛) → A1b 同时红。
    private static let expectedIdentifiers: Set<String> = [
        "v1.createTimeTables", "v1.createCourses",
        "v4.addColorMode", "v5.addIrregular", "v6.addAlias",
        "v7.createImportDrafts", "v8.createPeriodTables", "v9.addPreBindSnapshot",
        "v10.createCalendarImportRecords", "v11.addReminderEnabled",
        "v12.createCourseColors", "v13.addFixedDate", "v14.addReminderOverride",
        "v15.addImportSource", "v16.addPeriodTableCombination", "v17.addJwSchoolSource",
        "v18.addLocalJwSchoolAuthorization", "v19.addSelectedWeeks"
    ]

    /// 注册序 (grdb_migrations 按插入序存, completedMigrations 依赖前缀序)。
    private static let orderedIdentifiers: [String] = [
        "v1.createTimeTables", "v1.createCourses",
        "v4.addColorMode", "v5.addIrregular", "v6.addAlias",
        "v7.createImportDrafts", "v8.createPeriodTables", "v9.addPreBindSnapshot",
        "v10.createCalendarImportRecords", "v11.addReminderEnabled",
        "v12.createCourseColors", "v13.addFixedDate", "v14.addReminderOverride",
        "v15.addImportSource", "v16.addPeriodTableCombination", "v17.addJwSchoolSource",
        "v18.addLocalJwSchoolAuthorization", "v19.addSelectedWeeks"
    ]

    // MARK: - 种子库

    /// v1 形态库: 先用只含 v1 两条迁移的部分 migrator 建表 (DDL 逐列对照
    /// AppDatabase.migrator, grdb_migrations 记下 v1 两条标识), 再插旧形态数据。
    /// 之后完整 migrator 打开 = v1 已应用、续跑 v4..v19 — 与真实老用户
    /// 逐级升级路径一致 (db.create 无 ifNotExists, 不能拿无标识的终态表
    /// 直接喂全链, 那会因表已存在抛错而非升级)。
    private func makeV1ShapeDatabaseWithRows(at url: URL) throws {
        let queue = try DatabaseQueue(path: url.path)
        // GRDB 不暴露枚举 API → v1 两条迁移体引用副本 (标识与列形逐字对照
        // AppDatabase.migrator; 单一事实来源仍是 AppDatabase, 手法同
        // MigrationV7toV10Tests.makePartMigrator)。
        var partial = DatabaseMigrator()
        partial.registerMigration("v1.createTimeTables") { db in
            try db.create(table: "time_tables") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("startDate", .text).notNull()
                t.column("maxWeek", .integer).notNull()
                t.column("nodesPerDay", .integer).notNull()
                t.column("timeJson", .text).notNull()
                t.column("color", .text).notNull()
                t.column("isDefault", .boolean).notNull()
                t.column("smartConfigJson", .text).notNull()
                t.column("createdAt", .integer).notNull()
            }
        }
        partial.registerMigration("v1.createCourses") { db in
            try db.create(table: "courses") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("groupId", .text).notNull()
                t.column("tableId", .integer).notNull()
                    .references("time_tables", onDelete: .cascade)
                t.column("courseName", .text).notNull()
                t.column("teacher", .text).notNull()
                t.column("room", .text).notNull()
                t.column("note", .text).notNull()
                t.column("day", .integer).notNull()
                t.column("startNode", .integer).notNull()
                t.column("step", .integer).notNull()
                t.column("startWeek", .integer).notNull()
                t.column("endWeek", .integer).notNull()
                t.column("type", .integer).notNull()
                t.column("color", .text).notNull()
                t.column("ownTime", .boolean).notNull()
                t.column("startTime", .text).notNull()
                t.column("endTime", .text).notNull()
                t.column("credit", .double).notNull()
                t.column("level", .integer).notNull()
            }
            try db.create(indexOn: "courses", columns: ["tableId"])
            try db.create(indexOn: "courses", columns: ["day"])
            try db.create(indexOn: "courses", columns: ["startWeek", "endWeek"])
        }
        try partial.migrate(queue)
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO time_tables (id, name, startDate, maxWeek, nodesPerDay, timeJson, color,
                    isDefault, smartConfigJson, createdAt)
                VALUES
                (1, '2026春季课表', '2026-02-23', 18, 12, '[{"node":1,"start":"08:00","end":"08:45"}]',
                 '#FF6750A4', 1, '{"smart":true}', 1000),
                (2, '辅修课表', '2026-03-02', 16, 10, '[]', '#FF00897B', 0, '', 2000)
                """)
            // GROUP 组两节次共享组色 + ownTime=1 旧自定义时间行 (锁 v5 语义并入)
            try db.execute(sql: """
                INSERT INTO courses (id, groupId, tableId, courseName, teacher, room, note, day,
                    startNode, step, startWeek, endWeek, type, color, ownTime, startTime, endTime, credit, level)
                VALUES
                (1, 'g-math', 1, '高等数学', '张教授', '主楼201', '重点', 1, 1, 2,
                 1, 16, 0, '#FF6750A4', 0, '', '', 5.0, 0),
                (2, 'g-math', 1, '高等数学', '张教授', '主楼201', '', 3, 3, 2,
                 1, 16, 0, '#FF6750A4', 0, '', '', 5.0, 0),
                (3, 'g-night', 1, '晚间选修', '李老师', '实验楼B305', '', 5, 9, 2,
                 2, 14, 2, '#FF00897B', 1, '19:00', '20:40', 2.0, 0),
                (4, 'g-minor', 2, '辅修英语', '王教授', '外语楼305', '', 2, 5, 2,
                 1, 16, 0, '#FF1976D2', 0, '', '', 1.0, 0)
                """)
        }
        try queue.close()
    }

    /// v19 终态 (= v1.0.69 用户库形态) 手工 DDL — 逐列对照 AppDatabase.migrator
    /// 的建表 + ALTER 链, 并带 grdb_migrations 全标识 (真实用户库由同一 migrator
    /// 产生, 必有此表)。同版本重开 = 无未应用迁移, 只走 maxWeek 修复。
    private func seedV19Database(at url: URL) throws {
        let seed = try DatabaseQueue(path: url.path)
        try seed.write { db in
            try db.execute(sql: """
                CREATE TABLE time_tables (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL, startDate TEXT NOT NULL,
                    maxWeek INTEGER NOT NULL, nodesPerDay INTEGER NOT NULL,
                    timeJson TEXT NOT NULL, color TEXT NOT NULL,
                    isDefault BOOLEAN NOT NULL, smartConfigJson TEXT NOT NULL,
                    createdAt INTEGER NOT NULL,
                    periodTableId INTEGER,
                    preBindSnapshotJson TEXT NOT NULL DEFAULT '',
                    reminderEnabled INTEGER NOT NULL DEFAULT 1,
                    reminderOverride INTEGER DEFAULT NULL,
                    importSourceJson TEXT NOT NULL DEFAULT '',
                    jwSchoolSourceJson TEXT NOT NULL DEFAULT '',
                    jwSchoolSourceVerified INTEGER NOT NULL DEFAULT 0
                )
                """)
            try db.execute(sql: """
                CREATE TABLE courses (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    groupId TEXT NOT NULL,
                    tableId INTEGER NOT NULL REFERENCES time_tables(id) ON DELETE CASCADE,
                    courseName TEXT NOT NULL, teacher TEXT NOT NULL, room TEXT NOT NULL,
                    note TEXT NOT NULL, day INTEGER NOT NULL, startNode INTEGER NOT NULL,
                    step INTEGER NOT NULL, startWeek INTEGER NOT NULL, endWeek INTEGER NOT NULL,
                    type INTEGER NOT NULL, color TEXT NOT NULL, ownTime BOOLEAN NOT NULL,
                    startTime TEXT NOT NULL, endTime TEXT NOT NULL,
                    credit DOUBLE NOT NULL, level INTEGER NOT NULL,
                    colorMode INTEGER NOT NULL DEFAULT 0,
                    isIrregularNode INTEGER NOT NULL DEFAULT 0,
                    isIrregularTime INTEGER NOT NULL DEFAULT 0,
                    alias TEXT NOT NULL DEFAULT '',
                    fixedDate TEXT DEFAULT NULL,
                    selectedWeeks TEXT NOT NULL DEFAULT ''
                )
                """)
            try db.execute(sql: "CREATE INDEX index_courses_on_tableId ON courses(tableId)")
            try db.execute(sql: "CREATE INDEX index_courses_on_day ON courses(day)")
            try db.execute(sql: "CREATE INDEX index_courses_on_startWeek_endWeek ON courses(startWeek, endWeek)")
            try db.execute(sql: """
                CREATE TABLE import_drafts (
                    id TEXT NOT NULL PRIMARY KEY,
                    sourceType TEXT NOT NULL DEFAULT '', sourceUrl TEXT NOT NULL DEFAULT '',
                    payloadJson TEXT NOT NULL, createdAt INTEGER NOT NULL, updatedAt INTEGER NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE TABLE period_tables (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL, nodesPerDay INTEGER NOT NULL,
                    timeJson TEXT NOT NULL, smartConfigJson TEXT NOT NULL,
                    createdAt INTEGER NOT NULL, updatedAt INTEGER NOT NULL,
                    comboScheduleJson TEXT NOT NULL DEFAULT ''
                )
                """)
            try db.execute(sql: "CREATE INDEX index_period_tables_on_createdAt ON period_tables(createdAt)")
            try db.execute(sql: """
                CREATE TABLE calendar_import_records (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    tableId INTEGER NOT NULL, courseId INTEGER NOT NULL,
                    eventDate TEXT NOT NULL, calendarId TEXT NOT NULL, eventId TEXT NOT NULL,
                    batchId TEXT NOT NULL, fingerprint TEXT NOT NULL,
                    alarmRequested BOOLEAN NOT NULL, createdAt INTEGER NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE UNIQUE INDEX index_calendar_import_records_on_tableId_courseId_eventDate_calendarId
                ON calendar_import_records(tableId, courseId, eventDate, calendarId)
                """)
            try db.execute(sql: "CREATE INDEX index_calendar_import_records_on_tableId ON calendar_import_records(tableId)")
            try db.execute(sql: "CREATE INDEX index_calendar_import_records_on_batchId ON calendar_import_records(batchId)")
            try db.execute(sql: """
                CREATE TABLE course_colors (
                    tableKey TEXT NOT NULL, groupId TEXT NOT NULL, hue DOUBLE NOT NULL,
                    PRIMARY KEY (tableKey, groupId)
                )
                """)
            try db.execute(sql: "CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY)")
            for identifier in Self.orderedIdentifiers {
                try db.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES (?)",
                               arguments: [identifier])
            }
        }
        try seed.close()
    }

    /// 真实形态数据: 两张课表 + 节次表 + GROUP 多节次课程(共享组色) +
    /// CUSTOM 单课 + 单周实验课(selectedWeeks) + 固定日课 + 颜色表 + 草稿 + 日历记录。
    private func insertSeedRows(at url: URL) throws {
        let seed = try DatabaseQueue(path: url.path)
        try seed.write { db in
            try db.execute(sql: """
                INSERT INTO period_tables (id, name, nodesPerDay, timeJson, smartConfigJson, createdAt, updatedAt, comboScheduleJson)
                VALUES (1, '春季作息', 12, '[{"node":1,"start":"08:00","end":"08:45"}]', '{"a":1}', 1000, 1500, '{"combo":[]}')
                """)
            try db.execute(sql: """
                INSERT INTO time_tables (id, name, startDate, maxWeek, nodesPerDay, timeJson, color, isDefault,
                    smartConfigJson, createdAt, periodTableId, preBindSnapshotJson, reminderEnabled,
                    reminderOverride, importSourceJson, jwSchoolSourceJson, jwSchoolSourceVerified)
                VALUES
                (1, '2026春季课表', '2026-02-23', 18, 12, '[{"node":1,"start":"08:00","end":"08:45"}]',
                 '#FF6750A4', 1, '{"smart":true}', 1000, 1, '{"t":"[]","n":12,"s":""}', 1,
                 NULL, '{"src":"excel"}', '{"school":"HRBEU"}', 1),
                (2, '辅修课表', '2026-03-02', 16, 10, '[]',
                 '#FF00897B', 0, '', 2000, NULL, '', 0,
                 1, '', '', 0)
                """)
            try db.execute(sql: """
                INSERT INTO courses (id, groupId, tableId, courseName, teacher, room, note, day, startNode, step,
                    startWeek, endWeek, type, color, ownTime, startTime, endTime, credit, level,
                    colorMode, isIrregularNode, isIrregularTime, alias, fixedDate, selectedWeeks)
                VALUES
                (1, 'g-math', 1, '高等数学', '张教授', '主楼201', '重点', 1, 1, 2,
                 1, 16, 0, '#FF6750A4', 0, '', '', 5.0, 0, 0, 0, 0, '高数', NULL, ''),
                (2, 'g-math', 1, '高等数学', '张教授', '主楼201', '', 3, 3, 2,
                 1, 16, 0, '#FF6750A4', 0, '', '', 5.0, 0, 0, 0, 0, '高数', NULL, ''),
                (3, 'g-net', 1, '计算机网络', '李老师', '实验楼B305', '', 3, 3, 2,
                 1, 16, 2, '#FF00897B', 0, '', '', 3.0, 0, 2, 0, 0, '', NULL, ''),
                (4, 'g-lab', 1, '单次实验', '', '实验楼C101', '', 5, 7, 2,
                 6, 6, 3, '#FFEF6C00', 1, '19:00', '20:40', 0.5, 0, 0, 0, 1, '', NULL, '6'),
                (5, 'g-fixed', 2, '固定日讲座', '王教授', '报告厅', '', 2, 5, 2,
                 1, 16, 0, '#FF1976D2', 0, '', '', 1.0, 0, 0, 0, 0, '', '2026-04-01', '')
                """)
            try db.execute(sql: """
                INSERT INTO course_colors (tableKey, groupId, hue) VALUES ('1', 'g-math', 262.5), ('1', 'g-net', 174.0)
                """)
            try db.execute(sql: """
                INSERT INTO import_drafts (id, sourceType, sourceUrl, payloadJson, createdAt, updatedAt)
                VALUES ('d1', 'html', 'https://jw.example.edu.cn/xk', '{"courses":[]}', 3000, 3500)
                """)
            try db.execute(sql: """
                INSERT INTO calendar_import_records (id, tableId, courseId, eventDate, calendarId, eventId,
                    batchId, fingerprint, alarmRequested, createdAt)
                VALUES (1, 1, 1, '2026-03-02', 'CAL-1', 'EV-1', 'B1', 'fp-1', 1, 4000)
                """)
        }
        try seed.close()
    }

    /// 全表逐行快照 (含列名与值) — 逐字段对比的最小口径。
    private static let allTables = ["time_tables", "courses", "period_tables", "course_colors",
                                    "import_drafts", "calendar_import_records"]

    private func snapshot(_ url: URL) throws -> [String: [Row]] {
        let queue = try DatabaseQueue(path: url.path)
        defer { try? queue.close() }
        return try queue.read { db in
            var out: [String: [Row]] = [:]
            for table in Self.allTables where try db.tableExists(table) {
                out[table] = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
            }
            return out
        }
    }

    // MARK: - A1a: v1 形态库走全迁移链, 旧数据零丢失

    func testV1ShapeSeedRunsFullMigratorChainWithZeroDataLoss() throws {
        let url = dbURL()
        try makeV1ShapeDatabaseWithRows(at: url)
        let before = try snapshot(url)

        let app = try AppDatabase(persistentURL: url)

        try app.dbQueue.read { db in
            // 旧行逐字段保留 (v1 已有列), 新列全默认回填
            let oldCourses = before["courses"] ?? []
            let newCourses = try Row.fetchAll(db, sql: "SELECT * FROM courses ORDER BY id")
            XCTAssertEqual(oldCourses.count, newCourses.count)
            for (old, new) in zip(oldCourses, newCourses) {
                for column in old.columnNames {
                    // DatabaseValue 锚定泛型下标 (Row 下标双候选, 裸 == 会歧义)
                    XCTAssertTrue((old[column] as DatabaseValue) == (new[column] as DatabaseValue),
                                  "courses.\(column) 升级后不得变")
                }
            }
            let oldTables = before["time_tables"] ?? []
            let newTables = try Row.fetchAll(db, sql: "SELECT * FROM time_tables ORDER BY id")
            XCTAssertEqual(oldTables.count, newTables.count)
            for (old, new) in zip(oldTables, newTables) {
                for column in old.columnNames {
                    XCTAssertTrue((old[column] as DatabaseValue) == (new[column] as DatabaseValue),
                                  "time_tables.\(column) 升级后不得变")
                }
            }
            // v4/v6/v13/v19 默认回填
            let defaults = try Row.fetchOne(db, sql: "SELECT colorMode, alias, fixedDate, selectedWeeks FROM courses WHERE id = 1")
            XCTAssertEqual(defaults?["colorMode"], 0)
            XCTAssertEqual(defaults?["alias"], "")
            XCTAssertNil(defaults?["fixedDate"] as String?)
            XCTAssertEqual(defaults?["selectedWeeks"], "")
            // v5: ownTime=1 旧行 isIrregularTime=1
            let irregular = try Int.fetchOne(db, sql: "SELECT isIrregularTime FROM courses WHERE id = 3")
            XCTAssertEqual(irregular, 1, "v5 旧自定义时间语义并入 isIrregularTime")
            // v8: 每张旧课表各得一张同 id 节次表, periodTableId 指过去 (issue#40)
            let backfill = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM time_tables WHERE periodTableId = id")
            XCTAssertEqual(backfill, 2)
            let inherited = try Row.fetchOne(db, sql: "SELECT name, nodesPerDay, timeJson FROM period_tables WHERE id = 1")
            XCTAssertEqual(inherited?["name"], "2026春季课表")
            XCTAssertEqual(inherited?["nodesPerDay"], 12)
            XCTAssertEqual(inherited?["timeJson"], "[{\"node\":1,\"start\":\"08:00\",\"end\":\"08:45\"}]")
            // A4 同源: 全链跑完的标识集合 = 注册清单
            let applied = try Set(String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"))
            XCTAssertEqual(applied, Self.expectedIdentifiers)
        }
        try app.dbQueue.close()
    }

    // MARK: - A1b: v19 终态库同版本重开, 数据零丢失

    func testV19TerminalSeedReopenKeepsEveryFieldIntact() throws {
        let url = dbURL()
        try seedV19Database(at: url)
        try insertSeedRows(at: url)
        let before = try snapshot(url)

        // 真实生产打开路径 (persistentURL → migrator → maxWeek 修复)
        let app = try AppDatabase(persistentURL: url)

        let after = try snapshot(url)
        for table in Self.allTables {
            XCTAssertEqual(before[table]?.count, after[table]?.count, "\(table) 行数不得变")
            for (old, new) in zip(before[table] ?? [], after[table] ?? []) {
                XCTAssertEqual(old, new, "\(table) 逐字段保留: \(old)")
            }
        }
        // 点名核心字段 (防 snapshot 口径漏列)
        try app.dbQueue.read { db in
            let math = try Row.fetchOne(db, sql: "SELECT * FROM courses WHERE id = 1")
            XCTAssertEqual(math?["courseName"], "高等数学")
            XCTAssertEqual(math?["room"], "主楼201")
            XCTAssertEqual(math?["color"], "#FF6750A4")
            XCTAssertEqual(math?["alias"], "高数")
            let lab = try Row.fetchOne(db, sql: "SELECT * FROM courses WHERE id = 4")
            XCTAssertEqual(lab?["selectedWeeks"], "6")
            XCTAssertEqual(lab?["isIrregularTime"], true)
            XCTAssertEqual(lab?["startTime"], "19:00")
            let fixed = try Row.fetchOne(db, sql: "SELECT * FROM courses WHERE id = 5")
            XCTAssertEqual(fixed?["fixedDate"], "2026-04-01")
            let main = try Row.fetchOne(db, sql: "SELECT * FROM time_tables WHERE id = 1")
            XCTAssertEqual(main?["periodTableId"], 1, "绑定 periodTableId 不得断")
            XCTAssertEqual(main?["maxWeek"], 18)
            XCTAssertEqual(main?["jwSchoolSourceVerified"], true)
            let combo = try String.fetchOne(db, sql: "SELECT comboScheduleJson FROM period_tables WHERE id = 1")
            XCTAssertEqual(combo, "{\"combo\":[]}")
            let hue = try Double.fetchOne(db, sql: "SELECT hue FROM course_colors WHERE tableKey = '1' AND groupId = 'g-math'")
            XCTAssertEqual(hue, 262.5)
        }
        try app.dbQueue.close()
    }

    func testFutureMigrationAppendedKeepsAllOldRows() throws {
        let url = dbURL()
        try seedV19Database(at: url)
        try insertSeedRows(at: url)
        let app = try AppDatabase(persistentURL: url)
        let before = try app.dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM courses ORDER BY id")
        }
        // 模拟「未来版本追加迁移」: 真 migrator 全链 + 一条 v20 纯加列。
        var future = app.migrator
        future.registerMigration("v20.futureProbeColumn") { db in
            try db.execute(sql: "ALTER TABLE courses ADD COLUMN futureProbe TEXT NOT NULL DEFAULT ''")
        }
        try future.migrate(app.dbQueue)
        let after = try app.dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM courses ORDER BY id")
        }
        XCTAssertEqual(before.count, after.count)
        for (old, new) in zip(before, after) {
            for column in old.columnNames {
                XCTAssertTrue((old[column] as DatabaseValue) == (new[column] as DatabaseValue),
                              "旧列 \(column) 在未来迁移后不得变")
            }
        }
        try app.dbQueue.close()
    }

    // MARK: - A2: 迁移失败保原库 (throws 真触发 + fatalError 结构锁)

    func testMigrationFailureThrowsAndOriginalDataIsPreserved() throws {
        // 手工造「会失败的形态」: courses 表已存在但只有 v1 之前的残缺列。
        // 真实 migrator 的 v1.createCourses 无 ifNotExists → 表已存在即抛;
        // GRDB Migration.run 在事务里跑, 失败回滚 — 原库原行必须原样保留。
        let url = dbURL("broken.db")
        let seed = try DatabaseQueue(path: url.path)
        try seed.write { db in
            try db.execute(sql: """
                CREATE TABLE courses (id INTEGER PRIMARY KEY AUTOINCREMENT, groupId TEXT NOT NULL)
                """)
            try db.execute(sql: "INSERT INTO courses (id, groupId) VALUES (1, 'keep-me')")
        }
        try seed.close()

        XCTAssertThrowsError(try AppDatabase(persistentURL: url), "迁移失败必须响亮抛出, 不得静默重建")
        // 原库仍在盘上, 用户数据行未被删除/替换
        let verify = try DatabaseQueue(path: url.path)
        let kept = try verify.read { db in
            try String.fetchOne(db, sql: "SELECT groupId FROM courses WHERE id = 1")
        }
        XCTAssertEqual(kept, "keep-me", "失败后原行必须保留")
        let tableCount = try verify.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'courses'")
        }
        XCTAssertEqual(tableCount, 1, "原表不得被删除重建")
        try verify.close()
    }

    /// 从 start 起取第一个花括号配平的块体(不含首尾花括号)。格式无关的函数体提取。
    private func braceBalancedBody(_ text: String, from start: String.Index) -> String? {
        guard let open = text.range(of: "{", range: start..<text.endIndex) else { return nil }
        var depth = 1
        var cursor = open.upperBound
        while depth > 0, cursor < text.endIndex {
            let ch = text[cursor]
            if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1 }
            cursor = text.index(after: cursor)
        }
        guard depth == 0 else { return nil }
        return String(text[open.upperBound..<text.index(before: cursor)])
    }

    func testProductionOpenFailureBranchIsFatalErrorNotSilentEmptyDatabase() throws {
        // A2 结构锁 (deferred minor 收口, 语义 token 版):
        // 行为级覆盖已由 testMigrationFailureThrowsAndOriginalDataIsPreserved 承担
        // (throws 入口真触发迁移失败 + 原行保留)。生产 convenience init() 把打开路径
        // 硬编码为 AppGroupResolver.sharedDirectory(), 无可注入失败点; 加注入点需要改
        // 生产(本任务禁), 故本测试保持结构锁, 但锚定从「字符串区间截段」放宽为语义 token:
        //   1) convenience init 声明容忍空白/换行差异(正则 \s*), 函数体用花括号配平提取,
        //      不再依赖「下一个 convenience init(persistentURL」的文本距离;
        //   2) catch 块体单独配平提取, fatalError 调用与「保原库」语义注释(保留/原数据库/
        //      不删除/不替换 任一)必须落在同一 catch 块内 — 邻近性由块边界保证;
        //   3) throws 语义注释锁放宽为「迁移失败」+「向上抛」两个语义 token 同现。
        // 脆断边界(记录在案): 仍依赖 catch 块内的中文注释措辞与 fatalError 字面调用;
        // 若生产改写注释措辞或改用 preconditionFailure 等等价崩溃 API, 本测试会红,
        // 届时应同步更新 token 而不是删测试。真正的行为防线在上面的 throws 测试。
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../Sleepy/data/AppDatabase.swift")
            .standardized
        guard let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("源文件不在盘(真机宿主?) — 结构锁需在模拟器/主机构建运行")
        }
        // 主 App 分支是文件内第一个 convenience init()(GRDB 版); 第二个是
        // WIDGET_EXT/WATCH_APP 的 LiteSQLite 变体, 不在本锁范围。
        // 已知边界(终审裁定 deferred): 「取首个」依赖生产文件内两个 init 的声明
        // 顺序约定, 若未来在 GRDB 版之前插入新的 convenience init(), 本锁会锚错
        // 对象; 届时应把定位锚升级为语义特征而非顺序位置。
        guard let initDecl = source.range(of: #"convenience\s+init\s*\(\s*\)"#,
                                          options: .regularExpression) else {
            return XCTFail("生产入口 convenience init() 必须存在")
        }
        guard let body = braceBalancedBody(source, from: initDecl.upperBound) else {
            return XCTFail("convenience init() 函数体花括号不配平")
        }
        guard let catchRange = body.range(of: #"\bcatch\b"#, options: .regularExpression),
              let catchBody = braceBalancedBody(body, from: catchRange.upperBound) else {
            return XCTFail("打开失败必须有显式 catch 分支且块体配平")
        }
        XCTAssertTrue(catchBody.range(of: #"fatalError\s*\("#, options: .regularExpression) != nil,
                      "catch 分支必须 fatalError 保原库, 禁止静默空库顶替")
        let preserveTokens = ["保留", "原数据库", "不删除", "不替换"]
        XCTAssertTrue(preserveTokens.contains { catchBody.contains($0) },
                      "catch 块内必须有保原库语义注释(保留/原数据库/不删除/不替换)")
        XCTAssertFalse(catchBody.contains("DatabaseQueue()"), "catch 分支禁止退到内存库")
        XCTAssertFalse(catchBody.contains("temporaryDirectory"), "catch 分支禁止临时库顶替")
        // throws 入口语义注释锁: 迁移失败向上抛, 调用方不得吞掉(token 同现, 不锁整句格式)
        XCTAssertTrue(source.contains("迁移失败") && source.contains("向上抛"),
                      "throws 语义注释锁: 迁移失败必须向上抛")
    }

    // MARK: - A3: 二次打开幂等

    func testSecondOpenIsIdempotentAcrossAllTables() throws {
        let url = dbURL()
        try seedV19Database(at: url)
        try insertSeedRows(at: url)
        let first = try AppDatabase(persistentURL: url)
        let afterFirst = try snapshot(url)
        try first.dbQueue.close()

        let second = try AppDatabase(persistentURL: url)
        let afterSecond = try snapshot(url)
        for table in Self.allTables {
            XCTAssertEqual(afterFirst[table], afterSecond[table], "\(table) 二次打开不得变")
        }
        try second.dbQueue.close()
    }

    // MARK: - A4: grdb_migrations 标识集合锁

    func testAppliedMigrationIdentifiersMatchRegisteredChain() throws {
        let url = dbURL()
        try seedV19Database(at: url)
        try insertSeedRows(at: url)
        let app = try AppDatabase(persistentURL: url)
        try app.dbQueue.read { db in
            let applied = try Set(String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"))
            XCTAssertEqual(applied, Self.expectedIdentifiers,
                           "grdb_migrations 集合必须与 v1..v19 注册标识一致 — 改标识会让老库重跑迁移")
            let viaMigrator = try app.migrator.appliedIdentifiers(db)
            XCTAssertEqual(viaMigrator, Self.expectedIdentifiers)
            XCTAssertTrue(try app.migrator.hasCompletedMigrations(db), "老库重开后必须是已完成态")
            XCTAssertFalse(try app.migrator.hasBeenSuperseded(db))
        }
        try app.dbQueue.close()
    }

    func testFreshDatabaseAppliesSameIdentifierSet() throws {
        // 空库全新建与旧库升级殊途同归: 同一标识集合 (防两条路径漂移)。
        // 改注册标识 → 此集合对不上 → 先红, 拦住「老库重跑迁移」事故。
        let app = try AppDatabase(persistentURL: dbURL("fresh.db"))
        try app.dbQueue.read { db in
            let applied = try Set(String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"))
            XCTAssertEqual(applied, Self.expectedIdentifiers)
        }
        try app.dbQueue.close()
    }

    // MARK: - A5: 种子 DDL 副本对账 (deferred minor 收口)

    /// PRAGMA table_info 列形快照: 列名 → (类型, notnull, 默认值, 主键位)。
    private func columnShape(_ db: Database, table: String) throws -> [String: [String]] {
        var out: [String: [String]] = [:]
        for row in try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))") {
            let name: String = row["name"]
            let type: String = row["type"]
            let notnull: Int = row["notnull"]
            let pk: Int = row["pk"]
            let dflt: String = (row["dflt_value"] as String?) ?? "NULL"
            out[name] = [type.uppercased(), String(notnull), dflt, String(pk)]
        }
        return out
    }

    private func assertColumnShapesEqual(_ seed: [String: [String]], _ prod: [String: [String]],
                                         _ label: String) {
        XCTAssertEqual(Set(seed.keys), Set(prod.keys),
                       "\(label) 列集合漂移: 种子副本与生产真实建表不一致")
        for column in seed.keys.sorted() {
            XCTAssertEqual(seed[column], prod[column],
                           "\(label).\(column) 列形(类型/notnull/默认值/主键)漂移")
        }
    }

    /// 种子 DDL 与生产 v19 终态对账: A4 只夹逼 grdb_migrations 标识集合, 手工 DDL
    /// 副本(seedV19Database / makeV1ShapeDatabaseWithRows 的 partial migrator)与
    /// 生产 AppDatabase.migrator 之间没有单一真源引用, 列漂移此前无告警。
    /// 本测试跑真实 migrator 建全新库, PRAGMA table_info 逐列对账:
    ///   a) v19 终态种子 vs 全新库终态 — 六张业务表逐列(名/类型/notnull/默认值/主键);
    ///   b) v1 形态种子 vs 全新库终态里 v1 已有列的列形 — 两张基础表逐列;
    ///      v1 列集合必须是终态列集合的子集且同列同形(GRDB 无枚举已注册迁移的
    ///      API, 无法只跑到 v1; v4..v19 只加列不改旧列, 旧列不变由 A1a 锁住)。
    /// 任一侧漂移(改列名/类型/默认值/加删列)即红。
    func testSeedDDLColumnShapesMatchProductionMigrator() throws {
        // a) v19 终态对账
        let seedURL = dbURL("seed-v19-shape.db")
        try seedV19Database(at: seedURL)
        let seedQueue = try DatabaseQueue(path: seedURL.path)
        let seedShapes = try seedQueue.read { db in
            try Self.allTables.reduce(into: [String: [String: [String]]]()) {
                $0[$1] = try columnShape(db, table: $1)
            }
        }
        try seedQueue.close()
        let fresh = try AppDatabase(persistentURL: dbURL("prod-v19-shape.db"))
        let prodShapes = try fresh.dbQueue.read { db in
            try Self.allTables.reduce(into: [String: [String: [String]]]()) {
                $0[$1] = try columnShape(db, table: $1)
            }
        }
        try fresh.dbQueue.close()
        for table in Self.allTables {
            assertColumnShapesEqual(seedShapes[table] ?? [:], prodShapes[table] ?? [:], "v19.\(table)")
        }

        // b) v1 形态对账: GRDB 不暴露枚举已注册迁移体的 API, 无法只跑生产 v1 两条;
        //    以「全新库终态里 v1 已有列的列形」为生产真源(v4..v19 只加列不改 v1
        //    旧列, A1a 已锁旧列零变化), v1 副本列集合必须是终态列集合的子集且列形一致。
        let v1SeedURL = dbURL("seed-v1-shape.db")
        try makeV1ShapeDatabaseWithRows(at: v1SeedURL)
        let v1SeedQueue = try DatabaseQueue(path: v1SeedURL.path)
        let v1SeedShapes = try v1SeedQueue.read { db -> [String: [String: [String]]] in
            var out: [String: [String: [String]]] = [:]
            for table in ["time_tables", "courses"] {
                out[table] = try columnShape(db, table: table)
            }
            return out
        }
        try v1SeedQueue.close()
        for table in ["time_tables", "courses"] {
            let seed = v1SeedShapes[table] ?? [:]
            let prod = prodShapes[table] ?? [:]
            XCTAssertFalse(seed.isEmpty, "v1.\(table) 种子列形为空")
            XCTAssertTrue(Set(seed.keys).isSubset(of: Set(prod.keys)),
                          "v1.\(table) 副本出现生产终态没有的列")
            for column in seed.keys.sorted() {
                XCTAssertEqual(seed[column], prod[column],
                               "v1.\(table).\(column) 列形与生产 v1 旧列漂移(v4..v19 不改旧列)")
            }
        }
    }
}
