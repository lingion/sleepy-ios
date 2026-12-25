//
// ImportReceiverActivity.swift
// 1:1 移植自 原版本 ui/screen/imports/ImportReceiverActivity.kt (v1.0.61).
//
// 外部 app (文件管理器、邮件附件、其他课表 app) 打开 json 课表时:
//   原版本: ACTION_VIEW → ImportReceiverActivity 读 URI 内容 → 写
//            MainActivity.pendingImportText(+EXTRA_IMPORT_TEXT) → forward
//            MainActivity → ImportSheet 自动弹预览 → 一键确认
//   iOS:     系统"打开方式"投递 file:// URL → AppRoot.handleDeepLink 的
//            isFileURL 分支调用 receive(url:) → PendingImportText.value = text
//            → AppRoot.onChange 切 Manage → ManagementPage(autoShowImportSheet:)
//            → ImportSheet.onAppear 一次性消费并弹预览
//
// 平台翻译(平台差异表#4, 见 util/PlatformParityNotes.swift):
//   - Intent extras EXTRA_FROM_IMPORT_RECEIVER / EXTRA_IMPORT_TEXT → iOS 无
//     Intent: 文本直写全局 PendingImportText(= MainActivity companion 的 iOS 形态);
//   - 外部「文本」经 URL 传入的兄弟路径 sleepy://import?text= 已由
//     AppRoot.handleDeepLink 的 "import" 分支实现, 与本文件互补不重复;
//   - uri == null → finishWithError("no_uri"): onOpenURL 必有 URL, 该分支平台不可达,
//     不再生造对应代码。
//

import Foundation

/// 外部文本文件的统一读取: 先限体积, 再按 BOM、UTF-8、GB18030 顺序解码。
/// 国内教务导出的 csv/html 常见 GBK, 记事本另存常见 UTF-16。
enum ImportTextFile {
    static let maxBytes = 10 * 1024 * 1024

    enum ReadError: LocalizedError, Equatable {
        case tooLarge
        case unsupportedEncoding

        var errorDescription: String? {
            switch self {
            case .tooLarge:
                return L10n.format("import_file_too_large", ImportTextFile.maxBytes / (1024 * 1024))
            case .unsupportedEncoding:
                return L10n.format("import_file_encoding")
            }
        }
    }

    /// 复制或读入内存之前先看文件大小, 避免超大文件占满内存。
    static func checkSize(of url: URL) throws {
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes {
            throw ReadError.tooLarge
        }
    }

    static func read(_ url: URL) throws -> String {
        try checkSize(of: url)
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> String {
        guard data.count <= maxBytes else { throw ReadError.tooLarge }
        let text: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            text = String(data: data, encoding: .utf16)
        } else if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            text = String(data: data.dropFirst(3), encoding: .utf8)
        } else {
            let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb18030)
        }
        // NUL 只会出现在二进制内容里, 宽松编码解出来也不能当课表文本。
        guard let text, !text.contains("\0") else { throw ReadError.unsupportedEncoding }
        return text
    }
}

enum ImportReceiverActivity {

    /// 系统文档打开先于 sleepy:// 深链分派；网络 URL 不进入文件读取通路。
    @discardableResult
    static func receiveIfFileURL(_ url: URL, onReceived: @escaping @MainActor () -> Void = {}) -> Bool {
        guard url.isFileURL else { return false }
        receive(url: url, onReceived: onReceived)
        return true
    }

    static let failureNotification = Notification.Name("sleepy.import.external.failed")
    /// 冷启动时主壳可能还没订阅通知, 失败原因先留在这里等它来取。
    @MainActor private(set) static var pendingFailure: String?

    @MainActor static func takeFailure() -> String? {
        defer { pendingFailure = nil }
        return pendingFailure
    }

    /// 入口(← onCreate): 读 URI → 空/失败报出原因 → 成功写 PendingImportText。
    static func receive(url: URL, onReceived: @escaping @MainActor () -> Void = {}) {
        // ← lifecycleScope.launch { withContext(Dispatchers.IO) { ... } }
        Task.detached(priority: .userInitiated) {
            do {
                let text = try readText(from: url)
                // ← text.isNullOrBlank() → finishWithError("empty")
                let blank = text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
                if blank {
                    await finishWithError(L10n.format("import_content_empty"))
                    return
                }
                await MainActor.run {
                    // ← MainActivity.pendingImportText = text
                    PendingImportText.value = text
                    // ← startActivity(forward: SINGLE_TOP|CLEAR_TOP + extras):
                    //   iOS 主壳此时已在前台(或冷启即达), PendingImportText 写入即触发
                    //   AppRoot.onChange(currentTab=.manage) + ImportSheet 自动弹预览,
                    //   等价 原版本 "forward MainActivity 由 ImportSheet 接收"。
                    // 管理页可能已常驻；显式请求在载荷就绪后呈现，不能只依赖切 Tab。
                    onReceived()
                }
            } catch {
                // ← android.util.Log.e("Sleepy", "external import failed", e)
                NSLog("Sleepy: external import failed: %@", error.localizedDescription)
                // ← finishWithError(e.message ?: "unknown")
                await finishWithError(L10n.format("read_failed", error.localizedDescription))
            }
        }
    }

    /// ← withContext(Dispatchers.IO) 的读取体。两种来源 1:1:
    /// - file://: 先复制进 cache 读一次即删(原版本 7+ Scoped Storage 对 file://
    ///   openInputStream 会 EACCES 的规避形态; iOS "打开方式"在
    ///   LSSupportsOpeningDocumentsInPlace=false 下通常已复制进容器 Inbox,
    ///   但来源可为 Files 远端/安全作用域 URL → 保留同一复制→读→删形态,
    ///   并按 ImportSheet.swift fileImporter 既有惯例做 security-scoped 访问)。
    /// - 非 file(← content:// SAF picker 已授权直读): 直接流式读取。
    static func readText(from url: URL) throws -> String? {
        if url.isFileURL {
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            try ImportTextFile.checkSize(of: url)
            // 同时收到多个文档也使用独立临时副本。
            let cacheFile = FileManager.default.temporaryDirectory
                .appendingPathComponent("shared_import_\(UUID().uuidString).json")
            // ← inputStream().copyTo(out)
            try FileManager.default.copyItem(at: url, to: cacheFile)
            // ← cacheFile.readText().also { cacheFile.delete() }
            defer { try? FileManager.default.removeItem(at: cacheFile) }
            return try ImportTextFile.read(cacheFile)
        }
        // ← contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
        //   iOS 无 ContentResolver: 通用 Data(contentsOf:) 直读, 解码规则同上。
        return try ImportTextFile.decode(Data(contentsOf: url))
    }

    /// ← finishWithError(msg): 停在当前页, 由主壳弹窗说明为什么没有导入。
    @MainActor private static func finishWithError(_ message: String) {
        pendingFailure = message
        NotificationCenter.default.post(name: failureNotification, object: nil)
    }
}
