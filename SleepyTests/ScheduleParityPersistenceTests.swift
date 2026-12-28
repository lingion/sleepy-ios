import XCTest
@testable import Sleepy

final class ScheduleParityPersistenceTests: XCTestCase {
    func testNonpositiveCreateAndEditFailBeforeSaving() throws {
        let db = try AppDatabase.inMemory()
        let repo = ScheduleRepository(db)
        var invalid = TimeTableEntity(name: "Invalid", startDate: "2026-08-31", maxWeek: 0)

        assertInvalidWeekCount { _ = try repo.insertTable(invalid) }
        assertInvalidWeekCount {
            _ = try repo.importNewTable(table: invalid, courses: [], periodTable: nil)
        }
        XCTAssertTrue(try repo.getAllTables().isEmpty)

        let id = try db.timeTableDao.insert(TimeTableEntity(name: "Valid", startDate: "2026-08-31", maxWeek: 21))
        invalid.id = id
        invalid.maxWeek = -1
        assertInvalidWeekCount { try repo.updateTable(invalid) }
        assertInvalidWeekCount { try repo.updateTableMetadata(invalid) }
        assertInvalidWeekCount { try repo.updateTableMetadataAndBind(table: invalid, periodTableId: nil) }
        assertInvalidWeekCount { try repo.updateTableRemappingCourses(invalid) }
        XCTAssertEqual(try repo.getTable(id)?.maxWeek, 21)
        XCTAssertEqual(try repo.getTable(id)?.name, "Valid")
    }

    func testExportSnapshotMatchesRequestedTimetableAndRejectsDeletedTarget() throws {
        let db = try AppDatabase.inMemory()
        let repo = ScheduleRepository(db)
        let period = PeriodTableEntity(name: "Later", timeJson: """
          [{"node":1,"start":"09:30","end":"10:15"}]
          """)
        let periodId = try db.periodTableDao.insert(period)
        let current = try db.timeTableDao.insert(TimeTableEntity(name: "Current", startDate: "2026-08-31", isDefault: true))
        let target = try db.timeTableDao.insert(TimeTableEntity(name: "Selected", startDate: "2026-08-31", periodTableId: periodId))
        _ = try db.courseDao.insert(CourseEntity(groupId: "a", tableId: current, courseName: "Wrong course",
            day: 1, startNode: 1, step: 1, startWeek: 1, endWeek: 20, color: ""))
        _ = try db.courseDao.insert(CourseEntity(groupId: "b", tableId: target, courseName: "Selected course",
            day: 3, startNode: 1, step: 1, startWeek: 1, endWeek: 20, color: ""))

        let snapshot = try repo.loadExportSnapshot(tableId: target)
        XCTAssertEqual(snapshot.table.id, target)
        XCTAssertEqual(snapshot.courses.map(\.courseName), ["Selected course"])
        XCTAssertEqual(snapshot.effectiveTable.timeJson, period.timeJson)
        try db.timeTableDao.deleteById(target)
        XCTAssertThrowsError(try repo.loadExportSnapshot(tableId: target))
        XCTAssertEqual(try repo.getDefaultTable()?.id, current)
    }

    /// 对齐安卓 ExportSource.of(date): 绑定了组合季节作息时, 主表与 periodExport 的
    /// timeJson 必须是同一天解析出来的同一份结果, 不是课表或作息表自己存的基准列。
    /// effectiveTable/periodExport 内部只会取"今天", 没有可注入的日期参数, 所以这里
    /// 把组合作息的生效区间写成覆盖今天在内的一整段, 不写死具体某一天。
    func testEffectiveTableAndPeriodExportShareTodayEffectiveSchedule() throws {
        let staleBaseline = #"[{"node":1,"start":"08:00","end":"08:45"}]"#
        let seasonal = """
        {"publicSchedules":[{"name":"测试期间的季节覆盖","startDate":"2020-01-01","endDate":"2099-12-31",
          "timeSlots":[{"number":1,"startTime":"09:30","endTime":"10:15"}]}]}
        """
        let table = TimeTableEntity(id: 1, name: "课表", startDate: "2026-09-01", nodesPerDay: 1,
                                    timeJson: staleBaseline, periodTableId: 7)
        let bound = PeriodTableEntity(id: 7, name: "作息", nodesPerDay: 1,
                                      timeJson: staleBaseline, comboScheduleJson: seasonal)
        let snapshot = ScheduleExportSnapshot(table: table, courses: [], periodTable: bound)

        XCTAssertEqual(snapshot.effectiveTable.timeJson, snapshot.periodExport?.timeJson,
                       "主表与 periodExport 的作息要是同一天解析出来的同一份结果")
        XCTAssertTrue(snapshot.effectiveTable.timeJson.contains("09:30"),
                      "覆盖区间含今天, 当天生效的应是季节覆盖值, 不是旧基准列")
        XCTAssertFalse(snapshot.effectiveTable.timeJson.contains("08:00"))
    }

    private func assertInvalidWeekCount(_ operation: () throws -> Void,
                                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            guard case ScheduleRepository.TableEditSaveError.invalidWeekCount = error else {
                return XCTFail("Unexpected error: \(error)", file: file, line: line)
            }
        }
    }
}
