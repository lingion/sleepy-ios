// ScheduleExportSnapshot+Native.swift
// ScheduleExportSnapshot.periodExport 依赖 SleepyNativeExporter(data/parser), 必须单独
// 放进只编进主 app 的目录: data/repository/ScheduleRepository.swift 同时编进
// SleepyWidget/SleepyWatch/SleepyWatchWidgets 三个 extension target(project.yml 未排除
// 该文件), 而这三个 target 的 sources 都排除了整个 data/parser 目录, 看不到
// SleepyNativeExporter, 放在原处会在这三个 target 里报
// "cannot find type 'SleepyNativeExporter' in scope"。data/parser 在三个 target 的
// excludes 列表里都有, 挪到这里即可只在主 app 编译, 行为不变。

import Foundation

extension ScheduleExportSnapshot {
    /// 导出/分享携带的作息区块 — 时间同样按当天生效的作息解析, 与 effectiveTable 同一基准,
    /// 避免 P 区块(periodTable)和主表 timeJson 各自取了不同日期的值。
    var periodExport: SleepyNativeExporter.PeriodTableExport? {
        periodTable.map {
            SleepyNativeExporter.PeriodTableExport(
                id: $0.id, name: $0.name, nodesPerDay: $0.nodesPerDay,
                timeJson: $0.timeJson(forDateKey: HolidayTransferOps.dayKey(Date())))
        }
    }
}
