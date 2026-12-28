// ShareScheduleSheet.swift — ← ui/component/ShareScheduleSheet.kt (v7.10.7)
// 顶栏分享按钮的格式选择底部弹层 — 沿用导出页格式:
// 原生分享 / 分享文本 / WakeUp JSON / ICS 日历。条目视觉与
// 导出操作全部复用
// ExportScreen 的现成实现,选中即走系统分享,弹层保持展开(用户下滑关闭)。

import SwiftUI
import UIKit

struct ShareScheduleSheet: View {
    @Environment(\.localWakeUpColors) private var colors
    let table: TimeTableEntity
    let courses: [CourseEntity]
    var periodTable: PeriodTableEntity? = nil
    let onDismiss: () -> Void

    @State private var shareSheet: SharePayload? = nil
    @State private var showExportError = false
    // ← 用户令 2026-12-29 核对安卓 v1.1.3 ExportSource.of: table.hydratedWith(bound, date) +
    // periodTable.timeJson = it.effectiveTimeJson(date), 一律按当天生效的作息(含组合季节作息)
    // 解析, 与「我的-导出」页 ScheduleExportSnapshot.effectiveTable/periodExport 同一基准。
    @State private var linkTooLarge = false

    private var effectiveTable: TimeTableEntity {
        table.hydratedWith(periodTable, forDateKey: HolidayTransferOps.dayKey(Date()))
    }
    private var periodExport: SleepyNativeExporter.PeriodTableExport? {
        periodTable.map {
            .init(id: $0.id, name: $0.name, nodesPerDay: $0.nodesPerDay,
                  timeJson: $0.timeJson(forDateKey: HolidayTransferOps.dayKey(Date())))
        }
    }

    /// 网页分享链接的参数组装 — 抽成纯函数以便单测(对齐安卓 ExportSource.of + webLink):
    /// 绑定独立作息表时, 课表与 periodTable 区块都按 dateKey 当天生效的作息(含组合季节作息)
    /// 水合, 不是课表/作息表自身存的基准 timeJson。
    static func webLink(table: TimeTableEntity, periodTable: PeriodTableEntity?,
                        courses: [CourseEntity],
                        dateKey: String = HolidayTransferOps.dayKey(Date())) throws -> String {
        let effective = table.hydratedWith(periodTable, forDateKey: dateKey)
        let period = periodTable.map {
            SleepyNativeExporter.PeriodTableExport(id: $0.id, name: $0.name, nodesPerDay: $0.nodesPerDay,
                                                   timeJson: $0.timeJson(forDateKey: dateKey))
        }
        return try SleepyShareLinkCodec.encodeScheduleLink(
            tableName: effective.name, startDate: effective.startDate,
            maxWeek: effective.maxWeek, nodesPerDay: effective.nodesPerDay,
            timeJson: effective.timeJson, courses: courses, periodTable: period)
    }

    var body: some View {
        ContentFittingSheet {
            VStack(spacing: 0) {
                SheetHeader(title: L10n.format("share_sheet_title"),
                            closeIdentifier: "share_close", onClose: onDismiss)

                VStack(spacing: 0) {
                    // ← v1.1.0 #520: 网页预览分享链接在原生分享组首位。
                    // ← 用户令 2026-12-29 更正: 这条"与安卓 Sheet 一致不带 periodTable"的旧注释已经过时——
                    // 安卓 v1.1.3 ShareScheduleSheet.kt 的网页链接改用 source.webLink(courses),
                    // ExportSource.webLink 传的就是水合后的 table 与 periodTable; 这里同步改用
                    // effectiveTable/periodExport, 与原生/分享文本/JSON 三个条目保持同一基准。
                    ShareRow(icon: "link",
                             title: L10n.format("export_web_link_title"),
                             subtitle: L10n.format("export_web_link_subtitle")) {
                        do {
                            let link = try Self.webLink(table: table, periodTable: periodTable, courses: courses)
                            shareSheet = SharePayload(text: link, subject: table.name, url: nil)
                        } catch {
                            // ← 对齐安卓 #566: 课表超出链接容量时提示改用文件分享, 不与其它失败共用泛化文案。
                            if ExportLinkFailure.messageKey(for: error) == "export_link_too_large" {
                                linkTooLarge = true
                            } else {
                                showExportError = true
                            }
                        }
                    }
                    .accessibilityIdentifier("share_format_web_link")
                    ShareRowDivider()
                    // ← 对齐安卓 #566: 原生格式条目改为与「我的-导出」页一致的 .sleepy 文件导出
                    // (之前只分享可粘贴文本, 写文件失败也没有任何提示)。
                    ShareRow(icon: "star",
                             title: L10n.format("export_native_title"),
                             subtitle: L10n.format("export_native_subtitle")) {
                        exportFile(ext: "sleepy", mime: "text/plain", content: SleepyNativeExporter.exportFile(
                            tableName: effectiveTable.name, startDate: effectiveTable.startDate,
                            maxWeek: effectiveTable.maxWeek, nodesPerDay: effectiveTable.nodesPerDay,
                            timeJson: effectiveTable.timeJson, courses: courses,
                            // issue#40 §6: 绑定了独立时间节次表时携带 P 区块(共享关系可往返)
                            periodTable: periodExport,
                            importSourceJson: table.importSourceJson, jwSchoolSourceJson: table.jwSchoolSourceJson))
                    }
                    .accessibilityIdentifier("share_format_native")
                    ShareRowDivider()
                    ShareRow(icon: "square.and.arrow.up",
                             title: L10n.format("export_share_title"),
                             subtitle: L10n.format("export_share_subtitle")) {
                        // 分享文本与原生行使用相同的可粘贴格式。
                        //   (原版本 v1.0.61 弹层从不提供 WakeUp URL 编码 JSON 这一格式)
                        // ← 对齐安卓 #566: 补上绑定作息表的水合, 与导出页分享文本口径一致。
                        shareSheet = SharePayload(
                            text: SleepyNativeExporter.exportShareText(
                                tableName: effectiveTable.name, startDate: effectiveTable.startDate,
                                maxWeek: effectiveTable.maxWeek, nodesPerDay: effectiveTable.nodesPerDay,
                                timeJson: effectiveTable.timeJson, courses: courses,
                                periodTable: periodExport, importSourceJson: table.importSourceJson,
                                                       jwSchoolSourceJson: table.jwSchoolSourceJson),
                            subject: table.name, url: nil)
                    }
                    .accessibilityIdentifier("share_format_text")
                    ShareRowDivider()
                    ShareRow(icon: "curlybraces",
                             title: L10n.format("export_json_title"),
                             subtitle: L10n.format("export_json_subtitle")) {
                        // ← 对齐安卓 #566: JSON 导出同样改用水合后的当前作息。
                        exportFile(ext: "json", mime: "application/json",
                                   content: ScheduleExporter.exportWakeUpJson(effectiveTable, courses))
                    }
                    .accessibilityIdentifier("share_format_json")
                    ShareRowDivider()
                    ShareRow(icon: "calendar",
                             title: L10n.format("export_ics_title"),
                             subtitle: L10n.format("export_ics_subtitle")) {
                        do {
                            // ← 用户令 2026-12-29 核对安卓 v1.1.3 ShareScheduleSheet.kt: ICS 条目同样传
                            // source().table(水合后的当前作息), 不是原始 table; exportIcs 本身没有
                            // periodTable 形参(本端 exportIcsOrThrow 多出的这个参数是 iOS 自己的能力,
                            // 安卓没有对应项, 不比对、保持传原始实体不变——与 ExportScreen.swift 同款调用一致)。
                            let content = try ScheduleExporter.exportIcsOrThrow(effectiveTable, courses,
                                transfers: AppPrefs.shared.getHolidayTransfers(table.id), periodTable: periodTable)
                            exportFile(ext: "ics", mime: "text/calendar", content: content)
                        } catch { showExportError = true }
                    }
                    .accessibilityIdentifier("share_format_ics")
                }
            }
            .padding(.bottom, 24)
        }
        // 有意差异: 原 containerColor = colors.surface,iOS 用系统弹层背景;条目图标 Material outlined → SF Symbols
        .alert(L10n.t("export_failed"), isPresented: $showExportError) {
            Button(L10n.t("ok"), role: .cancel) {}
        }
        .alert(L10n.t("export_link_too_large"), isPresented: $linkTooLarge) {
            Button(L10n.t("ok"), role: .cancel) {}
        }
        .sheet(item: $shareSheet) { item in
            SharePayloadSheet(text: item.text, subject: item.subject, url: item.url)
                .onAppear {
                    // 成就：分享弹窗显示
                    AchievementTracker.shared.checkShareSuccess()
                }
        }
    }

    // ← exportAndShare: 写临时文件 + 分享
    private func exportFile(ext: String, mime: String, content: String) {
        let url = ExportScreen.temporaryExportURL(displayName: table.name, ext: ext)
        do {
            try Data(content.utf8).write(to: url)
            shareSheet = SharePayload(text: nil, subject: table.name, url: url)
        } catch { showExportError = true }
    }
}

/// 分享/导出链接失败归类 — 对齐安卓 #566: 课表压缩后超出链接容量有专属文案(改用文件分享),
/// 其余异常一律走通用导出失败文案; 抽成纯函数以便单测, 不依赖 SwiftUI 渲染。
enum ExportLinkFailure {
    static func messageKey(for error: Error) -> String {
        if case SleepyShareLinkCodecError.payloadTooLarge = error { return "export_link_too_large" }
        return "export_failed"
    }
}

// 分享载荷(Identifiable for sheet(item:))
private struct SharePayload: Identifiable {
    let id = UUID()
    let text: String?
    let subject: String
    let url: URL?
}

// UIActivityViewController 包装
private struct SharePayloadSheet: UIViewControllerRepresentable {
    let text: String?
    let subject: String
    let url: URL?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = []
        if let text = text { items.append(text) }
        if let url = url { items.append(url) }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.setValue(subject, forKey: "subject")
        return vc
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// 弹层条目(视觉对齐 ExportScreen ExportItem)
private struct ShareRow: View {
    @Environment(\.localWakeUpColors) private var colors
    @ScaledMetric(relativeTo: .subheadline) private var titleSize: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var subtitleSize: CGFloat = 12
    let icon: String
    let title: String
    let subtitle: String
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 16) {
                Group {
                    switch icon {
                    case "curlybraces": AndroidSettingsIcon(name: .code, size: 24)
                    case "square.and.arrow.up": AndroidSettingsIcon(name: .share, size: 24)
                    case "calendar": AndroidMaterialIcon(name: .calendarMonth, size: 24)
                    case "star": AndroidSettingsIcon(name: .star, size: 24)
                    case "link": AndroidSettingsIcon(name: .link, size: 24)
                    default: Image(systemName: icon).font(.system(size: 24))
                    }
                }   // ← M3 Icon 默认 24dp(原 ExportItem 未覆写 size),此前 20
                    .foregroundColor(colors.onPrimaryContainer)
                    .frame(width: 44, height: 44)
                    .background(colors.primaryContainer)
                    .cornerRadius(SleepyShapes.medium)
                VStack(alignment: .leading, spacing: SettingsLayout.descriptionGap) {
                    Text(title)
                        .font(.system(size: titleSize))
                        .foregroundColor(colors.onSurface)
                    Text(subtitle)
                        .font(.system(size: subtitleSize))
                        .foregroundColor(colors.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(SleepyButtonStyle())
    }
}

private struct ShareRowDivider: View {
    @Environment(\.localWakeUpColors) private var colors
    var body: some View {
        Rectangle()
            .fill(colors.outlineVariant.opacity(SleepyTheme.Alpha.hairline))
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }
}
