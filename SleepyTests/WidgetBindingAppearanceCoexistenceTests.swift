// WidgetBindingAppearanceCoexistenceTests.swift — 绑定+外观并存 (Task 7 B 线)
// 历史事故线「小组件与课表绑定断」的回归防线:
//   B1 同容器目录 widget_bindings.json 与 widget_appearance.json 并存 —
//      写外观不动绑定字节 / 写绑定不动外观字节 / 删绑定文件后外观仍可读;
//   B2 WidgetBindingStore 键语义回归 — v1.0.69 形态绑定 JSON (kind→tableId)
//      逐字段读回; 绑定表被删 = 读端惰性回退且不回写文件;
//   B3 坏 JSON 宽容 — 两个 store 各自坏文件 = 空默认, 不互相污染;
//   B4 备份闭包对称 — 导出清单含外观模块(备份协议键名 widget_today_appearance,
//      对齐安卓 SharedPreferences 文件名, 本地实际存储仍是 widget_appearance.json);
//      含外观文件的包导入后读端能读到, 用安卓自己的键名构造的包同样能被识别;
//      不含外观的旧包导入不报错不动本机。
// 手法沿用 WidgetBackupProductionTests: 生产 store + setUp/tearDown 快照还原,
// 不污染真实容器文件。

import XCTest
@testable import Sleepy

final class WidgetBindingAppearanceCoexistenceTests: XCTestCase {
    private let fileNames = ["widget_bindings", "widget_appearance"]
    private var previousFiles: [String: Data] = [:]
    private let kind = "TodayWidgetRV"

    private var selection: SavedTableSelection!

    override func setUpWithError() throws {
        try super.setUpWithError()
        selection = SavedTableSelection()
        for name in fileNames {
            let url = fileURL(name)
            if FileManager.default.fileExists(atPath: url.path) {
                previousFiles[name] = try Data(contentsOf: url)
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    override func tearDownWithError() throws {
        for name in fileNames {
            let url = fileURL(name)
            if let data = previousFiles[name] { try data.write(to: url, options: .atomic) }
            else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
        previousFiles.removeAll()
        selection.restore()
        try super.tearDownWithError()
    }

    private func fileURL(_ name: String) -> URL {
        AppGroupResolver.sharedDirectory().appendingPathComponent(name + ".json")
    }

    // MARK: - B1: 同目录并存, 互不触碰字节

    func testWritingAppearanceDoesNotTouchBindingBytes() throws {
        WidgetBindingStore.put(kind, tableId: 42)
        WidgetBindingStore.put("WeekListWidgetRV", tableId: 7)
        let bindingBytes = try Data(contentsOf: fileURL("widget_bindings"))

        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 40, courseColorMarker: true,
                                                           backgroundColorHex: "#FFF6EC"))
        WidgetAppearanceStore.addCustomColor("#00897B")
        WidgetAppearanceStore.remove("TwoDayWidgetRV")

        XCTAssertEqual(try Data(contentsOf: fileURL("widget_bindings")), bindingBytes,
                       "写外观/色板/清理均不得动绑定文件字节")
        XCTAssertEqual(WidgetBindingStore.get(kind), 42)
        XCTAssertEqual(WidgetBindingStore.get("WeekListWidgetRV"), 7)
    }

    func testWritingBindingDoesNotTouchAppearanceBytes() throws {
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 30, showRemainingCourseCapsule: false))
        let appearanceBytes = try Data(contentsOf: fileURL("widget_appearance"))

        WidgetBindingStore.put(kind, tableId: 99)
        WidgetBindingStore.put("TwoDayWidgetRV", tableId: 3)
        WidgetBindingStore.remove("WeekViewWidgetRV")

        XCTAssertEqual(try Data(contentsOf: fileURL("widget_appearance")), appearanceBytes,
                       "写绑定/删绑定均不得动外观文件字节")
        XCTAssertEqual(WidgetAppearanceStore.read(kind).opacity, 30)
        XCTAssertFalse(WidgetAppearanceStore.read(kind).showRemainingCourseCapsule)
    }

    func testDeletingBindingFileLeavesAppearanceReadable() throws {
        WidgetBindingStore.put(kind, tableId: 42)
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 55, backgroundColorHex: "#E3EDF7"))

        try FileManager.default.removeItem(at: fileURL("widget_bindings"))

        XCTAssertNil(WidgetBindingStore.get(kind), "绑定文件删除 = 空映射")
        let appearance = WidgetAppearanceStore.read(kind)
        XCTAssertEqual(appearance.opacity, 55, "删绑定文件后外观仍可读")
        XCTAssertEqual(appearance.backgroundColorHex, "#E3EDF7")
    }

    // MARK: - B2: 键语义回归 (v1.0.69 形态) + 惰性回退不回写

    func testLegacyBindingJsonKindSemanticsReadBackFieldByField() throws {
        // 手工构造 v1.0.69 形态: 平铺 JSON 对象, 键 = kind, 值 = tableId 整数。
        let legacy = """
        {"TodayWidgetRV":101,"TwoDayWidgetRV":102,"WeekGridWidgetV19":103,"WeekListWidgetRV":104,"WeekViewWidgetRV":105,"WeekGridVerticalWidget":106,"WeekGridHorizontalWidget":107}
        """
        try Data(legacy.utf8).write(to: fileURL("widget_bindings"), options: .atomic)
        let expected: [String: Int64] = [
            "TodayWidgetRV": 101, "TwoDayWidgetRV": 102, "WeekGridWidgetV19": 103,
            "WeekListWidgetRV": 104, "WeekViewWidgetRV": 105,
            "WeekGridVerticalWidget": 106, "WeekGridHorizontalWidget": 107
        ]
        for (key, value) in expected {
            XCTAssertEqual(WidgetBindingStore.get(key), value, "kind→tableId 逐字段相等: \(key)")
        }
        XCTAssertNil(WidgetBindingStore.get("unknown-kind"))
        // 读不改变文件字节
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_bindings")), Data(legacy.utf8))
    }

    func testDeletedBoundTableFallsBackLazilyWithoutRewritingFile() throws {
        let db = try AppDatabase.inMemory()
        let repo = ScheduleRepository(db)
        let boundId = try repo.insertTable(TimeTableEntity(name: "绑定表", startDate: "2026-02-23", isDefault: false))
        let fallbackId = try repo.insertTable(TimeTableEntity(name: "默认表", startDate: "2026-02-23", isDefault: true))
        _ = try repo.insertCourse(CourseEntity(groupId: "g1", tableId: boundId, courseName: "绑定课",
                                               day: 1, startNode: 1, step: 2, startWeek: 1, endWeek: 16,
                                               color: "#FF6750A4"))
        _ = try repo.insertCourse(CourseEntity(groupId: "g2", tableId: fallbackId, courseName: "默认课",
                                               day: 1, startNode: 3, step: 2, startWeek: 1, endWeek: 16,
                                               color: "#FF00897B"))
        WidgetBindingStore.put(kind, tableId: boundId)
        let bytesBefore = try Data(contentsOf: fileURL("widget_bindings"))

        XCTAssertEqual(WidgetBindingStore.resolveBoundTable(kind, repo: repo)?.id, boundId)

        // 删除绑定的表 (直接 DAO 删, 绕开 repo.deleteTable 的通知副作用)
        try db.dbQueue.write { database in
            try database.execute(sql: "DELETE FROM time_tables WHERE id = ?", arguments: [boundId])
        }

        XCTAssertNil(WidgetBindingStore.resolveBoundTable(kind, repo: repo), "绑定表被删 → 读端回退 nil")
        XCTAssertEqual(WidgetTableResolver.resolveCurrentTable(repo)?.id, fallbackId, "回退 resolver 选默认表")
        XCTAssertEqual(WidgetBindingStore.get(kind), boundId, "存储条目保留 (惰性失效)")
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_bindings")), bytesBefore,
                       "读端惰性回退绝不回写绑定文件")
    }

    // MARK: - B3: 坏 JSON 宽容, 不互相污染

    func testCorruptBindingFileYieldsEmptyDefaultWithoutTouchingAppearance() throws {
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 60))
        let appearanceBytes = try Data(contentsOf: fileURL("widget_appearance"))
        let broken = Data("{not json".utf8)
        try broken.write(to: fileURL("widget_bindings"), options: .atomic)

        XCTAssertNil(WidgetBindingStore.get(kind), "坏绑定文件 = 空默认")
        XCTAssertEqual(WidgetAppearanceStore.read(kind).opacity, 60, "外观不受污染")
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_appearance")), appearanceBytes)
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_bindings")), broken, "读坏文件不重写")
    }

    func testCorruptAppearanceFileYieldsDefaultsWithoutTouchingBinding() throws {
        WidgetBindingStore.put(kind, tableId: 42)
        let bindingBytes = try Data(contentsOf: fileURL("widget_bindings"))
        let broken = Data("][garbage".utf8)
        try broken.write(to: fileURL("widget_appearance"), options: .atomic)

        XCTAssertEqual(WidgetAppearanceStore.read(kind), WidgetAppearance(), "坏外观文件 = 空默认")
        XCTAssertTrue(WidgetAppearanceStore.readCustomColors().isEmpty)
        XCTAssertEqual(WidgetBindingStore.get(kind), 42, "绑定不受污染")
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_bindings")), bindingBytes)
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_appearance")), broken, "读坏文件不重写")
    }

    // MARK: - B4: 备份闭包对称 (导出含外观 / 导入可读 / 旧包兼容)

    func testWidgetsBackupClosureContainsAppearanceAlongsideBindings() {
        // 备份闭包里的协议键名是 widget_today_appearance(对齐安卓 SharedPreferences
        // 文件名, 本地实际存储仍是 widget_appearance.json) — 断言存在。
        XCTAssertTrue(MigrationPrefsFileMap.WIDGETS.contains("widget_today_appearance"))
        XCTAssertTrue(MigrationPrefsFileMap.WIDGETS.contains("widget_bindings"))
        XCTAssertEqual(MigrationPrefsFileMap.files(of: .WIDGETS), MigrationPrefsFileMap.WIDGETS)
    }

    func testPackageUsingAndroidsOwnFileNameKeyIsRecognizedAndRestored() throws {
        // 对齐安卓 MigrationPrefsCodec.kt WIDGETS 的真实文件名 "widget_today_appearance"
        // (#566 修复后) —— 来自安卓的真实备份包就是这个键名, 这里直接用它构造包,
        // 不借助本端 export(), 验证跨端互相恢复时键名真能对上 (改前 iOS 用
        // "widget_appearance" 当键名, 安卓产出的包会被当成"包内无此文件"静默忽略)。
        let database = try AppDatabase.inMemory()
        let modules = [MigrationModule.WIDGETS: try MigrationPrefsCodec.encode(.init(files: [
            "widget_today_appearance": .init(entries: [
                "opacity_" + kind: .init(type: .INT, number: 72),
                "marker_" + kind: .init(type: .BOOL, bool: true),
                "capsule_" + kind: .init(type: .BOOL, bool: false),
                "bg_" + kind: .init(type: .STRING, string: "#AABBCC"),
            ])]))]
        let bytes = try MigrationPackageCodec.write(modules: modules, createdAt: 1)

        try restore(bytes, database)

        let restored = WidgetAppearanceStore.read(kind)
        XCTAssertEqual(restored.opacity, 72, "安卓键名的包必须被当作外观数据恢复, 不能被当作未知文件跳过")
        XCTAssertTrue(restored.courseColorMarker)
        XCTAssertFalse(restored.showRemainingCourseCapsule)
        XCTAssertEqual(restored.backgroundColorHex, "#AABBCC")
    }

    private func export(_ database: AppDatabase) throws -> Data {
        try MigrationExecutor.export(selected: [.WIDGETS], prefsStore: RuntimeMigrationPrefsStore(),
            courseDao: database.courseDao, timeTableDao: database.timeTableDao,
            periodTableDao: database.periodTableDao, importDraftDao: database.importDraftDao,
            dbQueue: database.dbQueue).bytes
    }

    @discardableResult
    private func restore(_ bytes: Data, _ database: AppDatabase,
                         mode: MigrationExecutor.ImportMode = .OVERWRITE) throws -> MigrationExecutor.ImportReport {
        try MigrationExecutor.import(bytes: bytes, mode: mode, prefsStore: RuntimeMigrationPrefsStore(),
            courseDao: database.courseDao, timeTableDao: database.timeTableDao,
            periodTableDao: database.periodTableDao, importDraftDao: database.importDraftDao,
            dbQueue: database.dbQueue)
    }

    func testExportedPackageCarriesAppearanceAndImportRestoresReaderView() throws {
        let database = try AppDatabase.inMemory()
        WidgetBindingStore.put(kind, tableId: 11)
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 45, courseColorMarker: true,
                                                           showRemainingCourseCapsule: false,
                                                           backgroundColorHex: "#262A30"))
        let bytes = try export(database)
        let content = try MigrationPackageCodec.read(bytes)
        let files = try MigrationPrefsCodec.decode(XCTUnwrap(content.modules[.WIDGETS])).files
        XCTAssertNotNil(files["widget_today_appearance"], "导出清单必须含 widget_today_appearance")
        XCTAssertEqual(files["widget_today_appearance"]?.entries["opacity_" + kind], .init(type: .INT, number: 45))

        // 本机改动后导入 → 读端 (Store.read) 恢复备份值, 绑定同包恢复
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 90))
        WidgetBindingStore.put(kind, tableId: 99)
        try restore(bytes, database)
        let restored = WidgetAppearanceStore.read(kind)
        XCTAssertEqual(restored.opacity, 45)
        XCTAssertTrue(restored.courseColorMarker)
        XCTAssertFalse(restored.showRemainingCourseCapsule)
        XCTAssertEqual(restored.backgroundColorHex, "#262A30")
        XCTAssertEqual(WidgetBindingStore.get(kind), 11)
    }

    func testOldPackageWithoutAppearanceImportsCleanlyAndLeavesLocalUntouched() throws {
        let database = try AppDatabase.inMemory()
        WidgetAppearanceStore.write(kind, WidgetAppearance(opacity: 33))
        let appearanceBefore = try Data(contentsOf: fileURL("widget_appearance"))
        // v1.0.69 旧包: WIDGETS 模块只有 widget_bindings, 无外观文件。
        let modules = [MigrationModule.WIDGETS: try MigrationPrefsCodec.encode(.init(files: [
            "widget_bindings": .init(entries: [kind: .init(type: .LONG, number: 5)])]))]
        let bytes = try MigrationPackageCodec.write(modules: modules, createdAt: 1)

        XCTAssertNoThrow(try restore(bytes, database), "旧包导入不得报错 (向后兼容)")
        XCTAssertEqual(WidgetBindingStore.get(kind), 5)
        XCTAssertEqual(try Data(contentsOf: fileURL("widget_appearance")), appearanceBefore,
                       "包内缺失的外观文件不动本机")
        XCTAssertEqual(WidgetAppearanceStore.read(kind).opacity, 33)
    }
}
