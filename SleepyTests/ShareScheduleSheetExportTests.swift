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
}
