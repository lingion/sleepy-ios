// ScheduleExporter.swift — ← ScheduleExporter.kt
// 课表导出器 — 支持两种格式:
//
// 1. **WakeUp 兼容 JSON** — 可以被原版 WakeUp app 导入(兼容 schema: name/position/type/day/startNode/step/startWeek/endWeek/color)
// 2. **ICS 日历** — 可以导入到系统日历 / Google Calendar / Apple Calendar

import Foundation

enum ScheduleExporter {

    /// startDate 无法按 ISO yyyy-MM-dd 解析 ← 原版本 LocalDate.parse 抛 DateTimeParseException
    enum ExportError: Error {
        case invalidStartDate(String)
        case invalidPeriodTime(courseName: String, date: String)
    }

    // MARK: - JSON 底层(逐字节对齐 kotlinx Json { prettyPrint = true })

    /// kotlinx buildJsonObject 底层是 LinkedHashMap → 序列化保持插入序。
    /// Swift [String: Any] 不保序, 故用元组数组承载字段(替代原 JSONSerialization 方案)。
    private indirect enum JsonValue {
        case string(String)
        case int(Int)
        case object([(String, JsonValue)])
        case array([JsonValue])
    }

    /// kotlinx prettyPrint 固定格式: 4 空格缩进、`"key": value`(冒号后一个空格)、
    /// 空容器输出 `{}` / `[]`、字符串不转义非 ASCII(原版本 Issue55OwnTimeRoundTripTest
    /// 断言 `"startTime": "20:50"` 即此格式)。
    private static func prettyJson(_ value: JsonValue, _ level: Int = 0) -> String {
        let pad = String(repeating: " ", count: level * 4)
        let inner = String(repeating: " ", count: (level + 1) * 4)
        switch value {
        case .string(let s):
            return "\"\(escapeJsonString(s))\""
        case .int(let i):
            return String(i)
        case .array(let items):
            if items.isEmpty { return "[]" }
            let body = items.map { inner + prettyJson($0, level + 1) }.joined(separator: ",\n")
            return "[\n\(body)\n\(pad)]"
        case .object(let fields):
            if fields.isEmpty { return "{}" }
            let body = fields.map { inner + "\"\(escapeJsonString($0.0))\": " + prettyJson($0.1, level + 1) }
                .joined(separator: ",\n")
            return "{\n\(body)\n\(pad)}"
        }
    }

    /// kotlinx escapeString 语义: \" \\ \n \r \t \b \f, 其余 <U+0020 → \u00xx(小写十六进制),
    /// 非 ASCII 原样输出(不转义)
    private static func escapeJsonString(_ s: String) -> String {
        var out = ""
        for ch in s.unicodeScalars {
            switch ch.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            default:
                if ch.value < 0x20 {
                    out += String(format: "\\u%04x", ch.value)
                } else {
                    out.unicodeScalars.append(ch)
                }
            }
        }
        return out
    }

    /// Kotlin String.isNotBlank() 对应: 纯空白视同缺失(非标准时间两路 JSON + ICS 共用同一闸)
    private static func isNotBlank(_ s: String) -> Bool {
        !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 导出 WakeUp 兼容 JSON ← exportWakeUpJson (prettyPrint)
    static func exportWakeUpJson(_ table: TimeTableEntity, _ courses: [CourseEntity]) -> String {
        let obj: JsonValue = .object([
            ("name", .string(table.name)),
            ("startDate", .string(table.startDate)),
            ("tableInfo", .object([
                ("name", .string(table.name)),
                ("startDate", .string(table.startDate)),
                ("maxWeek", .int(table.maxWeek)),
                ("nodesPerDay", .int(table.nodesPerDay)),
                ("time", .string(table.timeJson)),
                ("importSourceJson", .string(table.importSourceJson)),
                ("jwSchoolSourceJson", .string(table.jwSchoolSourceJson))
            ])),
            ("courses", courseArray(courses))
        ])
        return prettyJson(obj)
    }

    /// 导出 WakeUp 分享文本格式 (URL 编码的 JSON 字符串) ← exportWakeUpShareText
    static func exportWakeUpShareText(_ table: TimeTableEntity, _ courses: [CourseEntity]) -> String {
        // ← 原版本: courseDetailJson 与 root 都经 prettyPrint=true 的 Json 实例序列化;
        //   URLEncoder.encode(json, "UTF-8") 表单编码(空格→+), 非 componentEncoding(空格→%20)
        let courseDetailJson = prettyJson(courseArray(courses))
        let encoded = formURLEncode(courseDetailJson)

        let root: JsonValue = .object([
            ("name", .string(table.name)),
            ("startDate", .string(table.startDate)),
            ("courseDetailJson", .string(encoded)),
            ("tableInfo", .object([
                ("importSourceJson", .string(table.importSourceJson)),
                ("jwSchoolSourceJson", .string(table.jwSchoolSourceJson))
            ]))
        ])

        // ← 原版本 实字节: 课程分享 后跟全角冒号 U+FF1A(EF BC 9A), 非 ASCII ':'
        return "【来自Sleepy】\n课程分享：\n\n" + prettyJson(root)
    }

    private static func courseArray(_ courses: [CourseEntity]) -> JsonValue {
        var items: [JsonValue] = []
        for c in courses {
            var fields: [(String, JsonValue)] = [
                ("name", .string(c.courseName)),
                ("teacher", .string(c.teacher)),
                ("position", .string(c.room)),
                ("day", .int(c.day)),
                ("startNode", .int(c.startNode)),
                ("step", .int(c.step)),
                ("startWeek", .int(c.startWeek)),
                ("endWeek", .int(c.endWeek)),
                ("type", .int(c.type)),
                ("color", .string(c.color))
            ]
            // issue#55: 非标准时间课程往返保真 — startTime/endTime 为该卡覆盖值,
            // 丢了导入端会退化成按节次定位(用户实测 20:50-22:00 变 11-12 节)
            if c.ownTime && isNotBlank(c.startTime) && isNotBlank(c.endTime) {
                fields.append(("startTime", .string(c.startTime)))
                fields.append(("endTime", .string(c.endTime)))
            }
            if isNotBlank(c.note) { fields.append(("note", .string(c.note))) }
            if !c.selectedWeeks.isEmpty { fields.append(("selectedWeeks", .string(c.selectedWeeks))) }
            if let fixedDate = c.fixedDate { fields.append(("fixedDate", .string(fixedDate))) }
            items.append(.object(fields))
        }
        return .array(items)
    }

    /// 导出 ICS 日历 ← exportIcs (既有调用点签名不变)
    /// ← 原 `LocalDate.parse` 对非法 startDate 抛异常; 旧实现静默返回缺
    /// `END:VCALENDAR` 的 header-only 残缺日历(非法 ICS)。这里改为拒绝输出:
    /// 非法日期返回空串, 需要错误传播的新调用点走 exportIcsOrThrow。
    static func exportIcs(_ table: TimeTableEntity, _ courses: [CourseEntity], transfers: [HolidayTransferEntry] = [],
                          periodTable: PeriodTableEntity? = nil) -> String {
        return (try? exportIcsOrThrow(table, courses, transfers: transfers, periodTable: periodTable)) ?? ""
    }

    /// ← exportIcs 真身: startDate 无法按 ISO yyyy-MM-dd 解析时抛 ExportError.invalidStartDate
    /// 字段/事件结构对齐安卓 v1.1.3 #566 重做后的格式: 指定周次(type=3)逐周写单次事件并带
    /// X-SLEEPY-WEEKS, 固定日期带 X-SLEEPY-FIXED-DATE, 教师/备注恒写 X-SLEEPY-TEACHER/NOTE
    /// (即使为空, 与安卓逐字节对齐), 节次缺失兜底时间标 X-SLEEPY-NO-TIME。
    /// 调休展开(transfers)与按日作息(hasDatedBells)为本端扩展, 安卓同样支持 transfers 参数,
    /// hasDatedBells 为本端"组合作息"功能的附加触发条件。
    static func exportIcsOrThrow(_ table: TimeTableEntity, _ courses: [CourseEntity],
                                 transfers: [HolidayTransferEntry] = [], periodTable: PeriodTableEntity? = nil) throws -> String {
        // 所有逻辑行都走 line(_:) → foldedLine(_:), 统一折行与行尾, 不在这个函数外再拼字符串。
        var output = ""
        func line(_ text: String) { output += foldedLine(text) }
        line("BEGIN:VCALENDAR")
        line("VERSION:2.0")
        line("PRODID:-//Sleepy//课程表//ZH")
        line("CALSCALE:GREGORIAN")
        line("METHOD:PUBLISH")
        line("X-WR-CALNAME:\(escapeIcs(table.name))")

        // 学期起始日规范化为周一(应用约定 day=1 对应周一;导入数据可能非周一,直接 plusDays(day-1) 会整体偏移)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        // ← LocalDate.parse 严格 ISO: 形状(4-2-2)与日历语义双重校验
        guard isIsoDateShape(table.startDate), let parsedStart = isoDate(table.startDate) else {
            throw ExportError.invalidStartDate(table.startDate)
        }
        let start = mondayOfWeek(parsedStart, cal)
        let nodeTimesByNode = nodeTimesByNumber(table.hydratedWith(periodTable).timeJson)
        let hasDatedBells = periodTable.map {
            !$0.comboScheduleJson.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } ?? false
        var bellCache: [String: ReminderBellTimes] = [:]

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = cal.timeZone
        df.dateFormat = "yyyyMMdd"
        // ← 原版本 写原始 table.startDate(非周一归一值); 周数仍按下面归一的 start 计算,
        // 两端各自在回导时重新归一周一, 字段值保持与安卓逐字节一致。
        line("X-SLEEPY-START-DATE:\(table.startDate)")
        line("X-SLEEPY-MAX-WEEK:\(table.maxWeek)")

        func dateOf(_ week: Int, _ day: Int) -> Date {
            cal.date(byAdding: .day, value: (week - 1) * 7 + (day - 1), to: start)!
        }

        // ← 原版本 nested `event()`: 单个 VEVENT 落盘。hasDatedBells 优先于 own(ReminderBellTimes.bounds
        // 内部已处理 ownTime/isIrregularTime), 其次本课自定义时间, 否则按节次反查(反查失败兜底 08:00-09:00
        // 并标 X-SLEEPY-NO-TIME)。TEACHER/NOTE 恒写(即使为空), 与安卓逐字节对齐。
        func writeEvent(_ c: CourseEntity, date: Date, rrule: String?, uidSuffix: String, extra: [String]) throws {
            let usesOwnTime = c.ownTime || c.isIrregularTime
            let own = usesOwnTime && isNotBlank(c.startTime) && isNotBlank(c.endTime)
            let startTime: String
            let endTime: String
            var missing = false
            if hasDatedBells, let period = periodTable {
                let key = HolidayTransferOps.dayKey(date)
                let resolved = period.timeJson(forDateKey: key)
                let bells = bellCache[resolved] ?? ReminderBellTimes(resolved)
                bellCache[resolved] = bells
                let times = bells.bounds(for: c)
                guard let s = times.start, let e = times.end, e > s else {
                    throw ExportError.invalidPeriodTime(courseName: c.courseName, date: key)
                }
                startTime = compactTime(ReminderBellTimes.clockText(s))
                endTime = compactTime(ReminderBellTimes.clockText(e))
            } else if own {
                startTime = compactTime(c.startTime)
                endTime = compactTime(c.endTime)
            } else {
                // 按节次号(node)建表查, 不按数组位置 — 作息缺节或含第 0 节时不会取到别的节次的时间。
                let s = nodeTimesByNode[c.startNode]?.0
                let e = nodeTimesByNode[c.startNode + c.step - 1]?.1
                missing = (s == nil || e == nil)
                // 起止只要缺一个就整体用兜底时间, 不能缺哪个补哪个 — 否则会写出
                // "开始取到了真实节次时间、结束却是兜底 09:00"这种开始晚于结束的事件。
                startTime = missing ? "080000" : s!
                endTime = missing ? "090000" : e!
            }

            let ymd = df.string(from: date)
            line("BEGIN:VEVENT")
            // ← UID:${c.id}-${c.courseName.hashCode()}$uidSuffix@sleepy (hashCode 用稳定 djb2 代理,Kotlin hashCode 不跨语言)
            line("UID:\(c.id)-\(stableHash(c.courseName))\(uidSuffix)@sleepy")
            // ← ZonedDateTime.now(UTC) 形如 2026-08-24T09:30:00.123Z[TZID 无],剔非数字保留 15 位+"Z"
            let stamp = utcStampCompact()
            line("DTSTAMP:\(stamp)Z")
            line("DTSTART:\(ymd)T\(startTime)")
            line("DTEND:\(ymd)T\(endTime)")
            if let rrule = rrule { line(rrule) }
            line("SUMMARY:\(escapeIcs(c.courseName))")
            if isNotBlank(c.room) { line("LOCATION:\(escapeIcs(c.room))") }
            // DESCRIPTION 布局固定为 节次\n教室\n教师[\n时间], 空项保留空行, 与 WakeUp 按行号读取一致。
            // issue#55: ownTime 卡再追加 "\nHH:mm-HH:mm" 行(导入端按末行恢复 ownTime)。
            let ownTimeLine = own ? "\\n\(c.startTime)-\(c.endTime)" : ""
            line("DESCRIPTION:第\(c.startNode) - \(c.startNode + c.step - 1)节" +
                "\\n\(escapeIcs(c.room))\\n\(escapeIcs(c.teacher))" + ownTimeLine)
            // ← 原版本 X-SLEEPY-TEACHER/NOTE 恒写(即使为空), 不按 isNotBlank 跳过
            line("X-SLEEPY-TEACHER:\(escapeIcs(c.teacher))")
            line("X-SLEEPY-NOTE:\(escapeIcs(c.note))")
            if own { line("X-SLEEPY-OWN-TIME:TRUE") }
            // 兜底时间不是真实作息, 回导时不得收进节次表
            if missing { line("X-SLEEPY-NO-TIME:TRUE") }
            extra.forEach { line($0) }
            line("END:VEVENT")
        }

        if !transfers.isEmpty || hasDatedBells {
            // 浮动节次时间走周重复 RRULE 表达不了逐日差异(调休/按日作息) → 逐个实际发生日写单次事件。
            // 只有本来就指定日期的课带 X-SLEEPY-FIXED-DATE 标记, 其余(含调休挪动的常规课)按
            // 实际发生日单写, 回导时仍按 (课名,星期,节次,教师,备注) 聚合还原周次区间。
            var days = Set(CourseOccurrences.dates(table: table, transfers: transfers))
            for key in courses.compactMap(\.fixedDate) {
                guard let day = CourseOccurrences.parseDate(key) else { throw ExportError.invalidStartDate(key) }
                days.insert(day)
            }
            for date in days.sorted() {
                let dateKey = HolidayTransferOps.dayKey(date)
                let dayCourses = CourseOccurrences.coursesForDate(date, startDate: table.startDate, maxWeek: table.maxWeek,
                    courses: courses, transfers: transfers)
                for c in dayCourses {
                    var extra: [String] = []
                    if c.fixedDate != nil { extra.append("X-SLEEPY-FIXED-DATE:\(dateKey)") }
                    // 没有调休(transfers 为空)、只是组合作息展开成逐日事件时, 指定周次(type=3)的课
                    // 也要带上 X-SLEEPY-WEEKS, 否则回导时这些单日事件会丢掉"指定周次"身份,
                    // 被当成普通周课重新聚合。真正有调休时与安卓一致, 不带这个标记。
                    if transfers.isEmpty, c.type == 3, let weeks = c.explicitWeeks()?.sorted() {
                        extra.append("X-SLEEPY-WEEKS:\(escapeIcs(encodeSelectedWeeks(weeks)))")
                    }
                    try writeEvent(c, date: date, rrule: nil, uidSuffix: "-\(dateKey)", extra: extra)
                }
            }
        } else {
            for c in courses {
                if let fixed = c.fixedDate {
                    guard isIsoDateShape(fixed), let parsed = isoDate(fixed),
                          CourseOccurrences.parseDate(fixed) != nil else { throw ExportError.invalidStartDate(fixed) }
                    try writeEvent(c, date: parsed, rrule: nil, uidSuffix: "-\(fixed)", extra: ["X-SLEEPY-FIXED-DATE:\(fixed)"])
                    continue
                }
                // 指定周次(type=3): 逐周写单次事件, 用 X-SLEEPY-WEEKS 记下周集合供本应用还原;
                // RRULE 表达不了离散周, 其他日历应用会忽略 X- 字段但仍能看到每周各自的事件。
                if c.type == 3, let weeks = c.explicitWeeks()?.sorted() {
                    let marker = "X-SLEEPY-WEEKS:\(escapeIcs(encodeSelectedWeeks(weeks)))"
                    for week in weeks {
                        try writeEvent(c, date: dateOf(week, c.day), rrule: nil, uidSuffix: "-w\(week)", extra: [marker])
                    }
                    continue
                }
                // 单双周(type=1 单周/2 双周)按起止周奇偶选第一个实际发生周
                let firstWeek: Int
                switch c.type {
                case 1: firstWeek = c.startWeek % 2 == 1 ? c.startWeek : c.startWeek + 1
                case 2: firstWeek = c.startWeek % 2 == 0 ? c.startWeek : c.startWeek + 1
                default: firstWeek = c.startWeek
                }
                // 起止周奇偶不符导致无实际发生周时跳过,避免生成错误事件
                if firstWeek > c.endWeek { continue }

                let startDate = dateOf(firstWeek, c.day)
                let endDate = dateOf(c.endWeek, c.day)

                let byDay: String?
                switch c.day {
                case 1: byDay = "MO"
                case 2: byDay = "TU"
                case 3: byDay = "WE"
                case 4: byDay = "TH"
                case 5: byDay = "FR"
                case 6: byDay = "SA"
                case 7: byDay = "SU"
                default: byDay = nil
                }

                // 单双周加 INTERVAL=2 表示隔周重复
                let interval = (c.type == 1 || c.type == 2) ? ";INTERVAL=2" : ""
                let until = ";UNTIL=\(df.string(from: endDate))T235959Z"
                let rrule: String
                if let byDay = byDay {
                    rrule = "RRULE:FREQ=WEEKLY;BYDAY=\(byDay)\(interval)\(until)"
                } else {
                    rrule = "RRULE:FREQ=WEEKLY\(interval)\(until)"
                }
                try writeEvent(c, date: startDate, rrule: rrule, uidSuffix: "", extra: [])
            }
        }
        line("END:VCALENDAR")
        return output
    }

    private static func escapeIcs(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// RFC 5545 §3.1 行折叠: 按 UTF-8 字节每行最多 75 字节折行(续行以一个空格开头,
    /// 不拆开一个码点), 行尾统一 CRLF。导出函数里所有逻辑行都要经过这个函数,
    /// 不能有的走折行有的不走。← Kotlin appendFolded(sb, text): 逐 codePoint 累计字节数,
    /// 超过 75 就先换行(续行前缀一个空格,计 1 字节)再继续追加同一个码点。
    private static func foldedLine(_ text: String) -> String {
        var out = ""
        var bytes = 0
        for scalar in text.unicodeScalars {
            let size: Int
            switch scalar.value {
            case 0..<0x80: size = 1
            case 0x80..<0x800: size = 2
            case 0x800..<0x10000: size = 3
            default: size = 4
            }
            if bytes + size > 75 {
                out += "\r\n "
                bytes = 1
            }
            out.unicodeScalars.append(scalar)
            bytes += size
        }
        out += "\r\n"
        return out
    }

    /// 将 "HH:mm" 自定义时间压缩为 ICS 的 "HHmmss" 格式(补足秒)
    private static func compactTime(_ hhmm: String) -> String {
        let t = hhmm.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces)
        if t.count == 4 { return t + "00" }
        return t
    }

    /// 节次号 → (开始, 结束) 的 ICS 紧凑时间; 复用仓库里统一的节次解析(TimeTableUtils.parseNodes),
    /// 不再自行重新解析 timeJson, 并按节次号(而非数组位置)建表 — 对齐安卓 associate { it.node to ... }。
    private static func nodeTimesByNumber(_ jsonStr: String) -> [Int: (String, String)] {
        Dictionary(uniqueKeysWithValues: TimeTableUtils.parseNodes(jsonStr).map { node in
            (node.node, (compactTime(TimeTableUtils.formatTime(node.start)),
                         compactTime(TimeTableUtils.formatTime(node.end))))
        })
    }

    // MARK: - URL 编码

    /// java.net.URLEncoder.encode 表单语义: 保留 a-zA-Z0-9 与 .-*_,
    /// 空格→+, 其余(含非 ASCII)按 UTF-8 字节百分号编码(大写十六进制)。
    /// 注意: allowed 集必须 ASCII 限定 — CharacterSet.alphanumerics 含 Unicode 字母,
    /// 会把中文原样留下 → 与 原版本 的 %XX 字节串分叉。
    private static func formURLEncode(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-*_")
        return s.addingPercentEncoding(withAllowedCharacters: allowed)?
            .replacingOccurrences(of: "%20", with: "+") ?? s
    }

    // MARK: - 日期/杂项

    /// Kotlin String.hashCode() 不跨语言稳定 → djb2 替代(UID 只需唯一性,不需与 原版本 相同)
    private static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 5381
        for b in s.utf8 {
            h = (h &* 33) &+ UInt64(b)
        }
        return h
    }

    /// UTC now → "20260824T093000" 形(15 字符,与 Kotlin take(15) 同长)
    private static func utcStampCompact() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss"
        return f.string(from: Date())
    }

    /// ISO 形状校验 ← LocalDate.parse 要求严格 4-2-2 数字位(yyyy-M-d 拒绝)
    private static func isIsoDateShape(_ s: String) -> Bool {
        s.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil
    }

    private static func isoDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false   // ← "2026-02-30" 等语义非法日期拒绝(LocalDate.parse 抛异常)
        return f.date(from: s)
    }

    /// LocalDate.with(DayOfWeek.MONDAY): 本周的周一(ISO 周)
    private static func mondayOfWeek(_ d: Date, _ cal: Calendar) -> Date {
        let weekday = cal.component(.weekday, from: d)   // 1=Sun..7=Sat
        let iso = weekday == 1 ? 7 : weekday - 1          // 1=Mon..7=Sun
        return cal.date(byAdding: .day, value: -(iso - 1), to: d)!
    }
}
