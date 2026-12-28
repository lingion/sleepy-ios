import XCTest
@testable import Sleepy

final class JwImportLifecycleTests: XCTestCase {
    private let snapshot = JwImportDraftSnapshot(
        school: JwSchoolInfo(sortKey: "T", name: "Test school"),
        courses: [JwCourse(name: "Math", day: 1, startNode: 1, endNode: 2, startWeek: 1, endWeek: 16)],
        periods: [], tableName: "Parsed snapshot")

    func testRestoredUnverifiedLoginWaitsForCatalogConfirmation() {
        let school = JwSchoolInfo(sortKey: "T", name: "Unverified school", url: "https://jw.example.edu/",
                                  type: "zf_new", status: JwSchoolInfo.STATUS_UNVERIFIED)
        let snapshot = JwImportDraftSnapshot(school: school, courses: [], periods: [], phase: .webViewLogin)
        for newTableOnly in [false, true] {
            let route = JwImportEntryRoute(snapshot: snapshot, newTableOnly: newTableOnly)
            XCTAssertTrue(school.canImport)
            XCTAssertEqual(route.stage, .selectSchool)
            XCTAssertEqual(route.catalogNotice, school)
        }
    }

    func testRestoredUnavailableLoginCannotOpenWebView() {
        let schools = [
            JwSchoolInfo(sortKey: "T", name: "Pending school", url: "https://jw.example.edu/",
                         type: "zf_new", status: JwSchoolInfo.STATUS_PENDING),
            JwSchoolInfo(sortKey: "T", name: "Missing URL", type: "zf_new"),
            JwSchoolInfo(sortKey: "T", name: "Unknown protocol", url: "https://jw.example.edu/",
                         type: "unknown-protocol", status: JwSchoolInfo.STATUS_UNVERIFIED)
        ]
        for school in schools {
            let snapshot = JwImportDraftSnapshot(school: school, courses: [], periods: [], phase: .webViewLogin)
            let route = JwImportEntryRoute(snapshot: snapshot, newTableOnly: true)
            XCTAssertFalse(school.canImport)
            XCTAssertEqual(route.stage, .selectSchool)
            XCTAssertEqual(route.catalogNotice, school)
        }
    }

    func testRestoredSupportedLoginOpensWebViewWithoutNotice() {
        let school = JwSchoolInfo(sortKey: "T", name: "Supported school", url: "https://jw.example.edu/", type: "zf_new")
        let snapshot = JwImportDraftSnapshot(school: school, courses: [], periods: [], phase: .webViewLogin)
        let route = JwImportEntryRoute(snapshot: snapshot, newTableOnly: true)
        XCTAssertEqual(route.stage, .webViewLogin)
        XCTAssertNil(route.catalogNotice)
    }

    func testParsedDraftKeepsItsConfiguredFlowWithoutRepeatingSchoolNotice() {
        var parsed = snapshot
        parsed.school = JwSchoolInfo(sortKey: "T", name: "Unverified school", url: "https://jw.example.edu/",
                                     type: "zf_new", status: JwSchoolInfo.STATUS_UNVERIFIED)
        let newTable = JwImportEntryRoute(snapshot: parsed, newTableOnly: true)
        XCTAssertEqual(newTable.stage, .configureConfirm)
        XCTAssertNil(newTable.catalogNotice)
        let addingCourses = JwImportEntryRoute(snapshot: parsed, newTableOnly: false)
        XCTAssertEqual(addingCourses.stage, .preview)
        XCTAssertNil(addingCourses.catalogNotice)
    }

    func testSupportedSchoolSelectionOpensWebViewWithoutNotice() {
        for status in [JwSchoolInfo.STATUS_SUPPORTED, JwSchoolInfo.STATUS_GRAD_SUPPORTED] {
            let school = JwSchoolInfo(sortKey: "T", name: "Supported school", url: "https://jw.example.edu/",
                                      type: "qz", status: status)
            let route = JwImportEntryRoute(school: school)
            XCTAssertEqual(route.stage, .webViewLogin)
            XCTAssertNil(route.catalogNotice)
        }
    }

    func testUnverifiedAndUnavailableSchoolSelectionWaitsForNotice() {
        for status in [JwSchoolInfo.STATUS_UNVERIFIED, JwSchoolInfo.STATUS_GRAD_UNVERIFIED,
                       JwSchoolInfo.STATUS_PENDING, JwSchoolInfo.STATUS_GRAD_PENDING, JwSchoolInfo.STATUS_LEGACY] {
            let school = JwSchoolInfo(sortKey: "T", name: "Catalog school", url: "https://jw.example.edu/",
                                      type: "qz", status: status)
            let route = JwImportEntryRoute(school: school)
            XCTAssertEqual(route.stage, .selectSchool, status)
            XCTAssertEqual(route.catalogNotice, school, status)
        }
        let missingURL = JwSchoolInfo(sortKey: "T", name: "Missing URL", type: "qz")
        let route = JwImportEntryRoute(school: missingURL)
        XCTAssertEqual(route.stage, .selectSchool)
        XCTAssertEqual(route.catalogNotice, missingURL)
    }

    func testCatalogConfirmationOnlyAdmitsAvailableUnverifiedSchool() {
        let cases: [(JwSchoolInfo, Bool)] = [
            (.init(sortKey: "T", name: "Unverified", url: "https://jw.example.edu/", type: "qz",
                   status: JwSchoolInfo.STATUS_UNVERIFIED), true),
            (.init(sortKey: "T", name: "Graduate unverified", url: "https://jw.example.edu/", type: "qz",
                   status: JwSchoolInfo.STATUS_GRAD_UNVERIFIED), true),
            (.init(sortKey: "T", name: "Pending", url: "https://jw.example.edu/", type: "qz",
                   status: JwSchoolInfo.STATUS_PENDING), false),
            (.init(sortKey: "T", name: "Unsupported", url: "https://jw.example.edu/", type: "unknown-protocol",
                   status: JwSchoolInfo.STATUS_UNVERIFIED), false),
            (.init(sortKey: "T", name: "Missing URL", type: "qz",
                   status: JwSchoolInfo.STATUS_UNVERIFIED), false)
        ]
        for (school, mayTry) in cases {
            let route = JwImportEntryRoute(school: school, acceptedCatalogNotice: true)
            XCTAssertEqual(route.stage, mayTry ? .webViewLogin : .selectSchool, school.name)
            XCTAssertNil(route.catalogNotice, school.name)
        }
    }

    private func diagnosticSchool(_ name: String, status: String = JwSchoolInfo.STATUS_SUPPORTED,
                                  type: String = "qz") -> JwSchoolInfo {
        JwSchoolInfo(sortKey: "T", name: name, url: "https://jw.example.edu/", type: type, status: status)
    }

    func testDiagnosticEntryStaysOnTheChosenSchoolUntilReset() {
        let school = diagnosticSchool("Supported")
        var entry = JwDiagnosticEntry()
        XCTAssertFalse(entry.isActive)
        XCTAssertEqual(entry.request(school).stage, .webViewLogin)
        XCTAssertEqual(entry.school, school)
        XCTAssertFalse(entry.awaitsCatalogNotice)
        entry.reset()
        XCTAssertNil(entry.school)
        XCTAssertFalse(entry.isActive)
    }

    func testDismissedDiagnosticNoticeDoesNotLeakIntoTheNextSelection() {
        let school = diagnosticSchool("Unverified", status: JwSchoolInfo.STATUS_UNVERIFIED)
        var entry = JwDiagnosticEntry()
        let route = entry.request(school)
        XCTAssertEqual(route.stage, .selectSchool)
        XCTAssertEqual(route.catalogNotice, school)
        XCTAssertFalse(entry.isActive)
        XCTAssertTrue(entry.awaitsCatalogNotice)
        entry.reset()
        XCTAssertFalse(entry.awaitsCatalogNotice)
        XCTAssertFalse(entry.isActive)
    }

    func testAcceptedDiagnosticNoticeActivatesOnlyImportableSchools() {
        var entry = JwDiagnosticEntry()
        let unverified = diagnosticSchool("Unverified", status: JwSchoolInfo.STATUS_UNVERIFIED)
        _ = entry.request(unverified)
        XCTAssertEqual(entry.acceptCatalogNotice(unverified).stage, .webViewLogin)
        XCTAssertEqual(entry.school, unverified)
        XCTAssertFalse(entry.awaitsCatalogNotice)

        let pending = diagnosticSchool("Pending", status: JwSchoolInfo.STATUS_PENDING)
        _ = entry.request(pending)
        XCTAssertFalse(entry.isActive, "a new request must drop the previous school")
        XCTAssertEqual(entry.acceptCatalogNotice(pending).stage, .selectSchool)
        XCTAssertFalse(entry.isActive)
        XCTAssertFalse(entry.awaitsCatalogNotice)
    }

    func testNewParseAndFlowExitRejectEarlierAsyncReplies() {
        var lifecycle = JwImportParseLifecycle()
        let old = lifecycle.beginParse()
        let current = lifecycle.beginParse()
        XCTAssertFalse(lifecycle.accepts(old, didFinishFlow: false))
        XCTAssertTrue(lifecycle.accepts(current, didFinishFlow: false))
        XCTAssertFalse(lifecycle.accepts(current, didFinishFlow: true))
        lifecycle.invalidate()
        XCTAssertFalse(lifecycle.accepts(current, didFinishFlow: false))
    }

    func testDeleteDraftRemovesAnAutosaveThatCompletesAfterExit() throws {
        let repository = ImportDraftRepository(try AppDatabase.inMemory())
        var lifecycle = JwImportParseLifecycle()
        let epoch = lifecycle.beginParse()
        lifecycle.invalidate(keepingDraft: false)
        let lateId = try repository.save(snapshot)
        XCTAssertFalse(lifecycle.accepts(epoch, didFinishFlow: true))
        XCTAssertTrue(lifecycle.shouldDeleteLateSave(lateId, retainedDraftId: nil))
        if lifecycle.shouldDeleteLateSave(lateId, retainedDraftId: nil) {
            try repository.delete(lateId)
        }
        XCTAssertTrue(try repository.getAll().isEmpty)
    }

    func testKeepDraftRetainsLatestSnapshotAndRemovesOnlyTheDiscardedAutosave() throws {
        let repository = ImportDraftRepository(try AppDatabase.inMemory())
        var lifecycle = JwImportParseLifecycle()
        _ = lifecycle.beginParse()
        var latest = snapshot
        latest.tableName = "Kept user changes"
        let keptId = try repository.save(latest)
        lifecycle.invalidate(keepingDraft: true)
        let lateId = try repository.save(snapshot)
        XCTAssertFalse(lifecycle.shouldDeleteLateSave(keptId, retainedDraftId: keptId))
        XCTAssertTrue(lifecycle.shouldDeleteLateSave(lateId, retainedDraftId: keptId))
        if lifecycle.shouldDeleteLateSave(lateId, retainedDraftId: keptId) {
            try repository.delete(lateId)
        }
        XCTAssertEqual(try repository.getAll().map(\.id), [keptId])
        XCTAssertEqual(try repository.get(keptId), latest)
    }

    func testKeepDraftFallsBackToPendingAutosaveIfItsExplicitSaveFailed() {
        var lifecycle = JwImportParseLifecycle()
        _ = lifecycle.beginParse()
        lifecycle.invalidate(keepingDraft: true)
        XCTAssertFalse(lifecycle.shouldDeleteLateSave("pending-save", retainedDraftId: nil))
    }

    func testSupersededParseDiscardsItsUnadoptedAutosave() {
        var lifecycle = JwImportParseLifecycle()
        let old = lifecycle.beginParse()
        _ = lifecycle.beginParse()
        XCTAssertFalse(lifecycle.accepts(old, didFinishFlow: false))
        XCTAssertTrue(lifecycle.shouldDeleteLateSave("old-save", retainedDraftId: "current-save"))
    }

    // MARK: - 草稿恢复落哪个子页 (← 对齐安卓 JwImportSession.restoreDraft, #575)

    /// 恢复出的 CONFIGURE_CONFIRM 阶段草稿落哪个子页, 只看这份草稿自己是否还指向一张
    /// 现成课表 —— 调用方(JwImportFlow.restoreIncomingDraftIfNeeded)传的 newTableOnly
    /// 必须是"这份草稿解析出的 targetTableId == nil", 不能是启动入口所在页面的上下文,
    /// 否则在添加课程页恢复一份"新建课表"草稿会被错误地送进预览页。
    func testConfigureConfirmDraftRoutesByItsOwnResolvedTargetNotTheLaunchPage() {
        var newTableDraft = snapshot
        newTableDraft.phase = .configureConfirm
        newTableDraft.targetTableId = nil
        XCTAssertEqual(JwImportEntryRoute(snapshot: newTableDraft, newTableOnly: true).stage, .configureConfirm)

        var existingTableDraft = snapshot
        existingTableDraft.phase = .configureConfirm
        existingTableDraft.targetTableId = 7
        XCTAssertEqual(JwImportEntryRoute(snapshot: existingTableDraft, newTableOnly: false).stage, .preview)
    }

    // MARK: - 恢复/继续草稿写入成功后自动关闭添加页 (← 对齐安卓 #575 第二个子提交)

    /// 只有「来自添加课表/添加课程页内的导入方式入口」且确实写入成功, 才自动关闭添加页;
    /// 取消、保留草稿, 或直接教务导入入口(origin .direct, 没有可关的添加页)都不触发。
    func testReturnStateClosesTheHostPageOnlyAfterACompletedImportMethodsFlow() {
        var fromMethods = JwImportReturnState(origin: .importMethods)
        fromMethods.record(.completed)
        XCTAssertTrue(fromMethods.didDismiss())
        // defer 读后复位: 再读一次不会重复触发关闭。
        XCTAssertFalse(fromMethods.didDismiss())
    }

    func testReturnStateStaysOpenWhenTheFlowWasCancelledOrKeptAsDraft() {
        var cancelled = JwImportReturnState(origin: .importMethods)
        XCTAssertFalse(cancelled.didDismiss(), "没有 record(.completed) 就不该自动关闭")

        var kept = JwImportReturnState(origin: .importMethods)
        kept.record(.cancelled)
        XCTAssertFalse(kept.didDismiss())
    }

    func testReturnStateNeverClosesForADirectEntryWithoutAHostPage() {
        var direct = JwImportReturnState(origin: .direct)
        direct.record(.completed)
        XCTAssertFalse(direct.didDismiss(), "直接教务导入入口没有可关的添加页")
    }

    // MARK: - 排查包导出

    private final class ExportCalls {
        var replayed = 0, packed = 0, shared = 0, statuses = 0
    }

    private let zipping = DiagDumpProgress(stage: .zipAssembly, stepsDone: 7)

    func testExportAndImportConfirmationExcludeEachOther() {
        var export = JwDiagnosticExport()
        XCTAssertTrue(export.canExport(isApplying: false))
        XCTAssertFalse(export.canExport(isApplying: true), "开始导入后不能导出")
        XCTAssertTrue(export.canConfirmImport(isApplying: false))
        XCTAssertFalse(export.canConfirmImport(isApplying: true))

        let token = export.begin(zipping)
        XCTAssertFalse(export.canExport(isApplying: false), "同一时间只打一个包")
        XCTAssertFalse(export.canConfirmImport(isApplying: false), "打包期间不能确认导入")

        XCTAssertTrue(export.finish(token, status: "已保存"))
        XCTAssertTrue(export.canConfirmImport(isApplying: false))
        XCTAssertEqual(export.status, "已保存")
        XCTAssertNil(export.progress)
        XCTAssertTrue(export.accepts(token), "打包成功后仍可打开分享面板")
    }

    func testLeavingDropsProgressResultAndShareOfUnfinishedExport() {
        var export = JwDiagnosticExport()
        let token = export.begin(zipping)
        export.cancel()
        XCTAssertNil(export.progress)
        export.update(token, DiagDumpProgress(stage: .saveShare, stepsDone: 9))
        XCTAssertNil(export.progress, "迟到的进度不能重新占住界面")
        XCTAssertFalse(export.finish(token, status: "已保存"))
        XCTAssertNil(export.status)
        XCTAssertFalse(export.accepts(token), "迟到的分享面板不能弹出")
        XCTAssertTrue(export.canExport(isApplying: false))
    }

    func testNewExportClearsOldResultAndIgnoresTheOldRun() {
        var export = JwDiagnosticExport()
        let old = export.begin(zipping)
        export.finish(old, status: "旧结果")
        let current = export.begin(zipping)
        XCTAssertNil(export.status)
        XCTAssertFalse(export.finish(old, status: "旧结果"))
        XCTAssertEqual(export.progress, zipping)
        export.update(current, DiagDumpProgress(stage: .saveShare, stepsDone: 9))
        XCTAssertEqual(export.progress?.stage, .saveShare)
        export.finish(current, status: "新结果")
        export.update(current, zipping)
        XCTAssertNil(export.progress, "结束后排队的进度不再采用")
        export.clearStatus()
        XCTAssertNil(export.status)
    }

    func testRejectedExportStillReportsItsReason() {
        var export = JwDiagnosticExport()
        export.reject("没有抓取记录")
        XCTAssertEqual(export.status, "没有抓取记录")
        XCTAssertNil(export.progress)
    }

    func testExportStaysVisibleAfterItsDialogIsClosed() {
        var export = JwDiagnosticExport()
        XCTAssertNil(export.pageNotice(sectionVisible: false))

        // 弹窗关闭时还在打包，页面上没有排查包区域，由底部提示接着显示。
        let token = export.begin(zipping)
        XCTAssertEqual(export.pageNotice(sectionVisible: false),
                       L10n.format("jw_diag_progress_step", 8, 9) + " " + DumpStage.zipAssembly.label)
        export.finish(token, status: "打包失败")
        XCTAssertEqual(export.pageNotice(sectionVisible: false), "打包失败")
    }

    func testVisibleDiagnosticSectionReplacesThePageNotice() {
        var export = JwDiagnosticExport()
        let token = export.begin(zipping)
        XCTAssertNil(export.pageNotice(sectionVisible: true))
        export.finish(token, status: "打包失败")
        XCTAssertNil(export.pageNotice(sectionVisible: true))
    }

    func testCancelledExportNeitherReplaysNorPacksNorShares() async {
        let school = diagnosticSchool("Supported")
        let result = FrameCaptureResult(selectedFramePath: ["(top)"], html: "<html/>", matchedAnchors: [], status: .ok)
        let calls = ExportCalls()
        let task = Task {
            var flow = JwImportDiagnosticsFlow(onProgress: { _ in }, onStatus: { _ in calls.statuses += 1 })
            await flow.run(
                school: school, lastCaptureResult: result,
                evalJs: { _ in withUnsafeCurrentTask { $0?.cancel() }; return nil },
                replayEval: { _, _ in calls.replayed += 1; return nil },
                fetchCookies: { nil },
                dumpExport: { _, _, _, _, _, _, _, _, _ in calls.packed += 1; return .fail(reason: "不应执行") },
                share: { _, _ in calls.shared += 1 },
                noCaptureMsg: "", failFmt: { $0 }, savedFmt: { $0 })
        }
        await task.value
        XCTAssertEqual([calls.replayed, calls.packed, calls.shared, calls.statuses], [0, 0, 0, 0])
    }

    func testExportCancelledWhilePackingDoesNotShare() async {
        let school = diagnosticSchool("Supported")
        let result = FrameCaptureResult(selectedFramePath: ["(top)"], html: "<html/>", matchedAnchors: [], status: .ok)
        let calls = ExportCalls()
        let task = Task {
            var flow = JwImportDiagnosticsFlow(onProgress: { _ in }, onStatus: { _ in calls.statuses += 1 })
            await flow.run(
                school: school, lastCaptureResult: result,
                evalJs: { _ in nil }, replayEval: { _, _ in nil }, fetchCookies: { nil },
                dumpExport: { _, _, _, _, _, _, _, _, _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return .ok(zipName: "a.zip", url: URL(fileURLWithPath: "/dev/null"))
                },
                share: { _, _ in calls.shared += 1 },
                noCaptureMsg: "", failFmt: { $0 }, savedFmt: { $0 })
        }
        await task.value
        XCTAssertEqual([calls.shared, calls.statuses], [0, 0])
    }
}
