import XCTest
@testable import Sleepy

/// 对齐安卓 #566 ShareScheduleSheet/ExportSource 改动:
/// 1. 课表压缩后超出分享链接容量(payloadTooLarge)要落到专属文案 export_link_too_large,
///    提示改用文件分享, 不与其它失败共用通用的 export_failed。
/// 2. 其余异常(含解码/认证类)一律落到通用 export_failed, 不应误判为容量超限。
final class ShareScheduleSheetExportTests: XCTestCase {
    func testPayloadTooLargeMapsToDedicatedMessage() {
        XCTAssertEqual(ExportLinkFailure.messageKey(for: SleepyShareLinkCodecError.payloadTooLarge),
                       "export_link_too_large")
    }

    func testOtherCodecErrorsFallBackToGenericExportFailed() {
        XCTAssertEqual(ExportLinkFailure.messageKey(for: SleepyShareLinkCodecError.invalidBody), "export_failed")
        XCTAssertEqual(ExportLinkFailure.messageKey(for: SleepyShareLinkCodecError.authenticationFailed), "export_failed")
    }

    func testUnrelatedErrorFallsBackToGenericExportFailed() {
        struct OtherError: Error {}
        XCTAssertEqual(ExportLinkFailure.messageKey(for: OtherError()), "export_failed")
    }

    /// 绑定独立作息表时, 分享弹层的「原生/分享文本/JSON」三种格式都要按当天生效的作息水合,
    /// 与「我的-导出」页同一基准(对齐安卓 ExportSource.of 的统一口径)。
    func testEffectiveTableHydratesWithBoundPeriodTable() {
        let stale = #"[{"node":1,"start":"08:00","end":"08:45"}]"#
        let current = #"[{"node":1,"start":"08:30","end":"09:15"}]"#
        let table = TimeTableEntity(id: 1, name: "课表", startDate: "2026-03-02",
                                     nodesPerDay: 1, timeJson: stale, periodTableId: 7)
        let bound = PeriodTableEntity(id: 7, name: "夏季作息", nodesPerDay: 1, timeJson: current)

        XCTAssertEqual(table.hydratedWith(bound).timeJson, current,
                       "绑定作息表后导出要用表的当前作息, 不是课表自身的旧基准列")
        XCTAssertEqual(table.hydratedWith(nil).timeJson, stale, "未绑定时原样导出, 不受影响")
    }

    /// 用户令 2026-12-29: 网页分享链接必须按绑定作息表"当天生效"的作息编码(含组合季节作息),
    /// 不是课表或作息表自身存的基准 timeJson —— 对齐安卓 ExportSource.of(date)/webLink(courses)。
    /// 解码生成的链接验证里面确实带着这份"当天生效"的时间, 不是旧基准列。
    func testWebLinkEncodesBoundPeriodTablesCurrentSchedule() throws {
        let staleBaseline = #"[{"node":1,"start":"08:00","end":"08:45"}]"#
        // 课表自己的基准列与作息表的基准列刻意设成同一个旧值, 这样"09:30"只能来自
        // 按 dateKey 解析组合季节作息这一步, 不是随便哪个基准列不同就会命中。
        let seasonal = """
        {"publicSchedules":[{"name":"秋季调课","startDate":"2026-09-20","endDate":"2026-09-20",
          "timeSlots":[{"number":1,"startTime":"09:30","endTime":"10:15"}]}]}
        """
        let table = TimeTableEntity(id: 1, name: "课表", startDate: "2026-09-01", nodesPerDay: 1,
                                    timeJson: staleBaseline, periodTableId: 7)
        let bound = PeriodTableEntity(id: 7, name: "秋季作息", nodesPerDay: 1,
                                      timeJson: staleBaseline, comboScheduleJson: seasonal)
        let course = CourseEntity(groupId: "g1", tableId: 1, courseName: "高数", day: 1,
                                  startNode: 1, step: 1, startWeek: 1, endWeek: 16, color: "#FF6750A4")

        let link = try ShareScheduleSheet.webLink(table: table, periodTable: bound,
                                                   courses: [course], dateKey: "2026-09-20")
        let token = try XCTUnwrap(link.components(separatedBy: SleepyShareLinkCodec.SHARE_HASH_PREFIX).last)
        let body = try SleepyShareLinkCodec.decodeToken(token)
        let parsed: ScheduleParser.ParseResult
        switch ScheduleParser.parse(body, defaultTableId: 1) {
        case .success(let r): parsed = r
        case .failure(let e): throw e
        }
        XCTAssertTrue(parsed.timeJson.contains("09:30"),
                      "链接里的作息要是绑定作息表当天生效的值, 不是课表或作息表自己存的旧基准; body=\(body)")
        XCTAssertFalse(parsed.timeJson.contains("08:00"), "不能还停在旧基准列上; body=\(body)")
    }

    /// 未绑定作息表时网页链接仍用课表自己的 timeJson, dateKey 不改变结果
    /// (hydratedWith(nil, forDateKey:) 原样返回, 与未绑定场景的既有行为一致)。
    func testWebLinkWithoutBoundPeriodTableUsesTableOwnSchedule() throws {
        let own = #"[{"node":1,"start":"08:00","end":"08:45"}]"#
        let table = TimeTableEntity(id: 1, name: "课表", startDate: "2026-09-01", nodesPerDay: 1, timeJson: own)
        let course = CourseEntity(groupId: "g1", tableId: 1, courseName: "高数", day: 1,
                                  startNode: 1, step: 1, startWeek: 1, endWeek: 16, color: "#FF6750A4")

        let link = try ShareScheduleSheet.webLink(table: table, periodTable: nil,
                                                   courses: [course], dateKey: "2026-09-20")
        let token = try XCTUnwrap(link.components(separatedBy: SleepyShareLinkCodec.SHARE_HASH_PREFIX).last)
        let body = try SleepyShareLinkCodec.decodeToken(token)
        let parsed: ScheduleParser.ParseResult
        switch ScheduleParser.parse(body, defaultTableId: 1) {
        case .success(let r): parsed = r
        case .failure(let e): throw e
        }
        XCTAssertTrue(parsed.timeJson.contains("08:00"))
    }
}
