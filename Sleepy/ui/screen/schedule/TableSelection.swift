// TableSelection.swift — ← ui/screen/schedule/TableSelection.kt resolveSelectedTableId
// 纯函数 reducer, 零 UI/平台依赖, 与 ScheduleViewModel.loadTables 的选表逻辑共用。

import Foundation

/// Honor a newly committed default (including imports from another activity).
func resolveSelectedTableId(
    tables: [TimeTableEntity],
    selectedTableId: Int64?,
    previousDefaultTableId: Int64?,
    preserveSelection: Bool
) -> Int64? {
    let defaultId = tables.first(where: { $0.isDefault })?.id
    if let defaultId = defaultId, defaultId != previousDefaultTableId {
        return defaultId
    }
    // While a manual selection is being saved, unrelated table emissions must not undo it.
    if preserveSelection, let selectedTableId = selectedTableId,
       tables.contains(where: { $0.id == selectedTableId }) {
        return selectedTableId
    }
    return defaultId ?? tables.first?.id
}
