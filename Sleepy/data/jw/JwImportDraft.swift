// JwImportDraft.swift — ← JwImportDraft.kt (GPL-3.0, 逐行翻译)
//
// 教务导入确认流程的可恢复部分 (resumable part)。
// 刻意独立于 Room/Compose/原版本 生命周期, 供未来屏幕或持久化适配器消费。

import Foundation

/// 导入草稿快照: 教务解析后、应用到课表前暂存的全量数据。
struct JwImportDraftSnapshot: Equatable {
    var school: JwSchoolInfo
    var courses: [JwCourse]
    var periods: [JwImportDraftPeriod]
    var termStartDate: String = ""
    var tableName: String = ""
    /// 序列化 SmartPeriodConfig; 对 UI/实体类保持不透明, 避免契约耦合。
    var smartConfigJson: String = ""
    /// 节次行是否被默认作息补齐过 — 恢复草稿后仍需提示用户核对。
    /// 可选字段: 旧快照缺失 = false (schemaVersion 保持 1, 未知键双向忽略)。
    var usedDefaultTimes: Bool = false
    var termWeekCount: Int = 0
    var datedCourseOrigin: String = ""
    var importSourceJson: String = ""
    var comboScheduleJson: String = ""
    var selectedSgAdapterId: String = ""
    var termWeekText: String? = nil
    var phase: JwImportDraftPhase = .configureConfirm
    /// 草稿原是写进这张已有课表(非新建); nil = 新建课表。
    /// ← 对齐安卓 #568 JwImportDraftSnapshot.targetTableId。
    var targetTableId: Int64? = nil

    init(school: JwSchoolInfo,
         courses: [JwCourse],
         periods: [JwImportDraftPeriod],
         termStartDate: String = "",
         tableName: String = "",
         smartConfigJson: String = "",
         usedDefaultTimes: Bool = false,
         phase: JwImportDraftPhase = .configureConfirm,
         termWeekCount: Int = 0,
         datedCourseOrigin: String = "",
         importSourceJson: String = "",
         selectedSgAdapterId: String = "",
         termWeekText: String? = nil,
         comboScheduleJson: String = "",
         targetTableId: Int64? = nil) {
        self.school = school
        self.courses = courses
        self.periods = periods
        self.termStartDate = termStartDate
        self.tableName = tableName
        self.smartConfigJson = smartConfigJson
        self.usedDefaultTimes = usedDefaultTimes
        self.phase = phase
        self.termWeekCount = termWeekCount
        self.datedCourseOrigin = datedCourseOrigin
        self.importSourceJson = importSourceJson
        self.comboScheduleJson = comboScheduleJson
        self.selectedSgAdapterId = selectedSgAdapterId
        self.termWeekText = termWeekText
        self.targetTableId = targetTableId
    }

    /// 恢复登录阶段草稿时, 该草稿的选校准入确认不能被跳过。
    /// ← 原 `JwImportDraftSnapshot.requiresSchoolConfirmation`
    var requiresSchoolConfirmation: Bool {
        phase == .webViewLogin && (!school.canImport || school.isUnverified)
    }
}

struct JwImportDraftPeriod: Equatable {
    var node: Int
    var start: String
    var end: String
}

enum JwImportDraftPhase: String {
    case webViewLogin = "WEBVIEW_LOGIN"
    case configureConfirm = "CONFIGURE_CONFIRM"
}

/// 对齐 Kotlin String.isBlank() = Character.isWhitespace (含 \n/\r/\f):
/// .whitespaces 只覆盖空格+tab, 换行-only 字符串会被误判为非空白。
private func jwIsBlank(_ s: String) -> Bool {
    s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

/// [JwImportDraftSnapshot] 的带版本 JSON 边界。
enum JwImportDraftCodec {
    static let schemaVersion: Int = 1

    /// 不支持的 schema 或任何非法/不完整的外部 payload 返回 nil。
    static func fromJson(_ json: String) -> JwImportDraftSnapshot? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? parse(data)
    }

    /// 合并恢复备份(MERGE)时, 包内课表换了新自增 ID, 不与本机已有课表的 ID 冲突 ——
    /// 草稿记的 targetTableId 是包里的旧 ID, 原样留着会指向错误或根本不存在的课表。
    /// 按 tableIds(旧 ID → 新 ID)改写; 映射不到时(这份草稿原指向的课表没有被这次
    /// 备份收录, 例如课程行已被整表删除导致该表未随备份导出)清掉, 按新建课表处理。
    /// 解析失败一律原样返回 json, 不让这一步本身变成新的损坏源。
    /// 覆盖恢复(OVERWRITE)原样保留包内 ID, 不走这里。
    /// ← 对齐安卓 JwImportDraftCodec.remapTargetTable。
    static func remapTargetTable(_ json: String, tableIds: [Int64: Int64]) -> String {
        guard let inputData = json.data(using: .utf8),
              var root = (try? JSONSerialization.jsonObject(with: inputData)) as? [String: Any] else { return json }
        // Kotlin optLong("targetTableId", 0L); <=0(含缺键)视为没有目标课表, 原样返回。
        guard let raw = root["targetTableId"], !(raw is NSNull),
              let target = Int64(String(describing: raw)), target > 0 else { return json }
        if let mapped = tableIds[target] {
            root["targetTableId"] = mapped
        } else {
            root.removeValue(forKey: "targetTableId")
        }
        guard let outputData = try? JSONSerialization.data(withJSONObject: root),
              let out = String(data: outputData, encoding: .utf8) else { return json }
        return out
    }

    static func toJson(_ snapshot: JwImportDraftSnapshot) -> String {
        var root: [String: Any] = [
            "schemaVersion": schemaVersion,
            "phase": snapshot.phase.rawValue,
            "school": schoolToJson(snapshot.school),
            "termStartDate": snapshot.termStartDate,
            "tableName": snapshot.tableName,
            "smartConfigJson": snapshot.smartConfigJson,
            "termWeekCount": snapshot.termWeekCount,
            "datedCourseOrigin": snapshot.datedCourseOrigin,
            "importSourceJson": snapshot.importSourceJson,
            "selectedSgAdapterId": snapshot.selectedSgAdapterId,
        ]
        // 仅 true 时写出(旧 payload 缺键 = false, 与 optString 默认语义一致)
        if snapshot.usedDefaultTimes { root["usedDefaultTimes"] = true }
        if let text = snapshot.termWeekText { root["termWeekText"] = text }
        if !snapshot.comboScheduleJson.isEmpty { root["comboScheduleJson"] = snapshot.comboScheduleJson }
        if let targetTableId = snapshot.targetTableId, targetTableId > 0 { root["targetTableId"] = targetTableId }
        root["courses"] = snapshot.courses.map(courseToJson)
        root["periods"] = snapshot.periods.map(periodToJson)
        guard let data = try? JSONSerialization.data(withJSONObject: root),
              let out = String(data: data, encoding: .utf8) else { return "{}" }
        return out
    }

    // MARK: - 解析 (失败即返回 nil, 语义对齐 Kotlin runCatching + getOrNull)

    private static func parse(_ data: Data) throws -> JwImportDraftSnapshot? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        // schemaVersion 缺省 = -1 (Kotlin optInt default)
        guard (root["schemaVersion"] as? Int) ?? -1 == schemaVersion else { return nil }

        // Kotlin: optString("phase", 默认) 仅在 key 缺失时取默认; 非字符串/JSON null 会被
        // org.json 强制转成不匹配的名字 → 整包 null。Swift 若直接 ?? 默认值会误接受。
        var phaseName = JwImportDraftPhase.configureConfirm.rawValue
        if let raw = root["phase"] {
            guard let s = raw as? String else { return nil }
            phaseName = s
        }
        guard let phase = JwImportDraftPhase(rawValue: phaseName) else { return nil }

        guard let schoolJson = root["school"] as? [String: Any] else { return nil }
        guard let school = schoolFromJson(schoolJson) else { return nil }

        guard let coursesJson = root["courses"] as? [[String: Any]] else { return nil }
        guard let periodsJson = root["periods"] as? [[String: Any]] else { return nil }

        var courses: [JwCourse] = []
        for item in coursesJson {
            guard let c = courseFromJson(item) else { return nil }
            courses.append(c)
        }
        var periods: [JwImportDraftPeriod] = []
        for item in periodsJson {
            guard let p = periodFromJson(item) else { return nil }
            periods.append(p)
        }

        let termWeekCount: Int
        if let raw = root["termWeekCount"] {
            guard !(raw is NSNull), let count = Int(String(describing: raw)), (0...366).contains(count) else { return nil }
            termWeekCount = count
        } else { termWeekCount = 0 }
        let termWeekText: String?
        if let raw = root["termWeekText"] {
            guard let text = raw as? String else { return nil }
            termWeekText = text
        } else { termWeekText = nil }
        let origin = root["datedCourseOrigin"] as? String ?? ""
        if !origin.isEmpty && JwSourceCalendar.monday(origin) != origin { return nil }
        let metadata = root["importSourceJson"] as? String ?? ""
        if !metadata.isEmpty && JwSgSourceMetadata.read(metadata) == nil { return nil }
        let combo: String
        if let raw = root["comboScheduleJson"] {
            guard let text = raw as? String, text.utf16.count <= 262_144 else { return nil }
            combo = text
        } else { combo = "" }
        // ← 对齐安卓 root.optLong("targetTableId", 0L).coerceAtLeast(0L): 容错解码,
        //   缺键/脏值一律按"没有指定目标课表"处理, 不因为这个补充字段拖垮整份草稿。
        let targetTableId: Int64?
        if let raw = root["targetTableId"] {
            if !(raw is NSNull), let value = Int64(String(describing: raw)), value > 0 {
                targetTableId = value
            } else {
                targetTableId = nil
            }
        } else { targetTableId = nil }
        return JwImportDraftSnapshot(
            school: school,
            courses: courses,
            periods: periods,
            termStartDate: (root["termStartDate"] as? String) ?? "",
            tableName: (root["tableName"] as? String) ?? "",
            smartConfigJson: (root["smartConfigJson"] as? String) ?? "",
            // 旧快照缺键 = false; 非布尔脏值同样按 false 兜底(optString 语义)
            usedDefaultTimes: (root["usedDefaultTimes"] as? Bool) ?? false,
            phase: phase,
            termWeekCount: termWeekCount,
            datedCourseOrigin: origin,
            importSourceJson: metadata,
            selectedSgAdapterId: root["selectedSgAdapterId"] as? String ?? "",
            termWeekText: termWeekText,
            comboScheduleJson: combo,
            targetTableId: targetTableId
        )
    }

    /// Shareable description of the chosen entry. A decoded value is not proof of local import.
    static func toSchoolSourceJson(_ school: JwSchoolInfo, selectedAdapterId: String = "") -> String {
        var fields = schoolToJson(school)
        if school.type == nil { fields["type"] = NSNull() }
        var payload: [String: Any] = ["schemaVersion": 1, "sourceType": "jw", "school": fields]
        // Android 1.0.67 ignores this extension; iOS records the explicit choice for multi-entry schools.
        if !selectedAdapterId.isEmpty { payload["selectedSgAdapterId"] = selectedAdapterId }
        return (try? JwSgSourceMetadata.stringify(payload)) ?? ""
    }

    static func readSchoolSource(_ json: String) -> (school: JwSchoolInfo, selectedAdapterId: String)? {
        guard !json.isEmpty, json.utf8.count <= 65_536,
              let root = JwSgSourceMetadata.object(json),
              JwSgSourceMetadata.strictInteger(root["schemaVersion"]) == 1,
              root["sourceType"] as? String == "jw", let fields = root["school"] as? [String: Any],
              let school = schoolFromJson(fields, portableIdentity: true) else { return nil }
        if let value = root["selectedSgAdapterId"], !(value is String) { return nil }
        return (school, root["selectedSgAdapterId"] as? String ?? "")
    }

    struct AuthorizedSchoolUpdate: Identifiable {
        let id: Int64
        let school: JwSchoolInfo
        let adapterId: String
        let source: String
    }

    /// Authorize against a real database row first. For catalog entries use only the unique
    /// current school/adapter record; never select a destination from a portable payload.
    static func authorizedUpdate(for table: TimeTableEntity, catalog: [JwSchoolInfo],
                                 adapters: (String) throws -> [JwSgAssetBridge.Manifest.Adapter] = {
                                     try JwSgAssetBridge.entries(schoolName: $0)
                                 }) -> AuthorizedSchoolUpdate? {
        guard table.jwSchoolSourceVerified,
              let identity = readSchoolSource(table.jwSchoolSourceJson), identity.school.canImport
        else { return nil }
        let snapshot = identity.school
        let source: JwSchoolInfo
        if !snapshot.catalogId.isEmpty {
            let matches = catalog.filter { $0.catalogId == snapshot.catalogId }
            guard matches.count == 1, matches[0].name == snapshot.name, matches[0].type == snapshot.type,
                  matches[0].sortKey == snapshot.sortKey, matches[0].canImport else { return nil }
            source = matches[0]
        } else if !snapshot.sortKey.isEmpty {
            let matches = catalog.filter {
                $0.sortKey == snapshot.sortKey && $0.name == snapshot.name && $0.type == snapshot.type && $0.url == snapshot.url
            }
            guard matches.count == 1, matches[0].canImport else { return nil }
            source = matches[0]
        } else {
            guard snapshot.isSupported else { return nil }
            source = snapshot
        }
        var resolved = source
        var adapterId = ""
        if source.type == JwProtocol.TYPE_SG_ASSET {
            guard !identity.selectedAdapterId.isEmpty, let entries = try? adapters(source.name),
                  let choice = JwSgAssetBridge.restoreChoice(entries, savedId: identity.selectedAdapterId),
                  choice.importUrl == snapshot.url else { return nil }
            resolved.url = choice.importUrl
            adapterId = choice.id
        } else if !identity.selectedAdapterId.isEmpty {
            return nil
        }
        return AuthorizedSchoolUpdate(id: table.id, school: resolved, adapterId: adapterId, source: table.jwSchoolSourceJson)
    }

    private static func schoolToJson(_ school: JwSchoolInfo) -> [String: Any] {
        // cities 属 v1.0.60 目录展示字段, 与 Kotlin codec 一致不进快照 (往返不保留)。
        var o: [String: Any] = [
            "sortKey": school.sortKey,
            "name": school.name,
            "url": school.url,
            "status": school.status,
            "aliases": school.aliases,
            "sortKeyFull": school.sortKeyFull,
            "enableFetch": school.enableFetch,
            // ← 原版本: 目录条目的稳定身份随草稿往返(旧草稿无此键 → 空 → stableKey 回落)
            "catalogId": school.catalogId,
        ]
        if let type = school.type { o["type"] = type }
        return o
    }

    private static func schoolFromJson(_ json: [String: Any], portableIdentity: Bool = false) -> JwSchoolInfo? {
        let sortKey = (json["sortKey"] as? String) ?? ""
        let name = (json["name"] as? String) ?? ""
        let catalogId = json["catalogId"] as? String ?? ""
        if jwIsBlank(name) || (jwIsBlank(sortKey) && (!portableIdentity || !jwIsBlank(catalogId))) { return nil }

        let aliasesJson = json["aliases"] as? [Any]
        var aliases: [String] = []
        if let arr = aliasesJson {
            for item in arr {
                let alias = (item as? String) ?? ""
                if jwIsBlank(alias) { return nil }
                aliases.append(alias)
            }
        }

        // Kotlin: optString("type","").ifBlank { null }
        let typeRaw = (json["type"] as? String) ?? ""
        let type: String? = jwIsBlank(typeRaw) ? nil : typeRaw

        return JwSchoolInfo(
            sortKey: sortKey,
            name: name,
            url: (json["url"] as? String) ?? "",
            type: type,
            status: JwSchoolInfo.normalizeStatus((json["status"] as? String) ?? ""),
            aliases: aliases,
            sortKeyFull: (json["sortKeyFull"] as? String) ?? "",
            enableFetch: (json["enableFetch"] as? Bool) ?? false,
            catalogId: catalogId
        )
    }

    private static func courseToJson(_ course: JwCourse) -> [String: Any] {
        [
            "name": course.name,
            "room": course.room,
            "teacher": course.teacher,
            "day": course.day,
            "startNode": course.startNode,
            "endNode": course.endNode,
            "startWeek": course.startWeek,
            "endWeek": course.endWeek,
            "type": course.type,
            "startTime": course.startTime,
            "endTime": course.endTime,
            "credit": course.credit,
            "note": course.note,
        ]
    }

    private static func courseFromJson(_ json: [String: Any]) -> JwCourse? {
        let course = JwCourse(
            name: (json["name"] as? String) ?? "",
            room: (json["room"] as? String) ?? "",
            teacher: (json["teacher"] as? String) ?? "",
            day: (json["day"] as? Int) ?? 0,
            startNode: (json["startNode"] as? Int) ?? 0,
            endNode: (json["endNode"] as? Int) ?? 0,
            startWeek: (json["startWeek"] as? Int) ?? 0,
            endWeek: (json["endWeek"] as? Int) ?? 0,
            type: (json["type"] as? Int) ?? 0,
            startTime: json["startTime"] as? String ?? "",
            endTime: json["endTime"] as? String ?? "",
            credit: (json["credit"] as? NSNumber)?.floatValue ?? Float(json["credit"] as? String ?? "") ?? 0,
            note: json["note"] as? String ?? ""
        )
        // Kotlin: JwCourse(...).takeIf { ... } — Swift 无内置 takeIf, 等价为 valid ? course : nil
        let validName = !jwIsBlank(course.name)
        let validDay = (1...7).contains(course.day)
        let validNode = course.startNode >= 1 && course.endNode >= course.startNode
        let validWeek = course.startWeek >= 1 && course.endWeek >= course.startWeek
        let valid = validName && validDay && validNode && validWeek && (0...2).contains(course.type) && course.credit.isFinite
            && ((course.startTime.isEmpty && course.endTime.isEmpty)
                || JwCourse.isValidTimeRange(course.startTime, course.endTime))
        return valid ? course : nil
    }

    private static func periodToJson(_ period: JwImportDraftPeriod) -> [String: Any] {
        ["node": period.node, "start": period.start, "end": period.end]
    }

    private static func periodFromJson(_ json: [String: Any]) -> JwImportDraftPeriod? {
        let period = JwImportDraftPeriod(
            node: (json["node"] as? Int) ?? 0,
            start: (json["start"] as? String) ?? "",
            end: (json["end"] as? String) ?? ""
        )
        // ← 对齐安卓 #568: 确认页的作息编辑器允许某一节只填开始或结束、或先后暂时
        //   颠倒, 草稿按原样保存; 解码不再重复这层严格校验(一行不合格就让整份草稿
        //   读不出来), 只要求节次编号有效。时间是否完整由确认页写入课表前校验, 不变。
        return period.node >= 1 ? period : nil
    }
}
