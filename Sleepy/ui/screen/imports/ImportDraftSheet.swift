// ImportDraftSheet.swift — ← ui/screen/imports/ImportDraftSheet.kt
// 导入草稿的展示模型; 持久化由调用方负责。

import Foundation

/// UI-only representation of an import draft; persistence belongs to the caller.
/// ← 原 data class ImportDraft(savedAt: String? = null) — explicit init keeps the default.
struct ImportDraftRowModel: Identifiable, Equatable {
    let id: String
    let name: String
    let details: String
    let savedAt: String?

    init(id: String, name: String, details: String, savedAt: String? = nil) {
        self.id = id
        self.name = name
        self.details = details
        self.savedAt = savedAt
    }
}
