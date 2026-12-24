#if compiler(>=5.9)
import AppIntents
import Foundation
import WidgetKit

@available(iOS 17.0, *)
struct TimetableEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("widget_edit_section_schedule")
    )
    static let defaultQuery = TimetableQuery()

    let id: String
    let name: String

    var databaseID: Int64? { TimetableEntityIdentifier.databaseID(from: id) }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

@available(iOS 17.0, *)
struct TimetableQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [TimetableEntity] {
        let databaseIDs = Set(identifiers.compactMap(TimetableEntityIdentifier.databaseID(from:)))
        guard !databaseIDs.isEmpty,
              let repo = WidgetLoader.makeRepo(),
              let tables = try? repo.getAllTables() else { return [] }
        return tables.filter { databaseIDs.contains($0.id) }
            .map { TimetableEntity(id: TimetableEntityIdentifier.string(for: $0.id), name: $0.name) }
    }

    func suggestedEntities() async throws -> [TimetableEntity] {
        guard let repo = WidgetLoader.makeRepo(),
              let tables = try? repo.getAllTables() else { return [] }
        return tables.map { TimetableEntity(id: String($0.id), name: $0.name) }
    }

    func defaultResult() async -> TimetableEntity? {
        nil
    }
}

@available(iOS 17.0, *)
struct SelectTimetableIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("widget_edit_section_schedule")
    static let description: IntentDescription? = IntentDescription(LocalizedStringResource("widget_edit_section_schedule"))

    @Parameter(title: LocalizedStringResource("widget_edit_section_schedule"))
    var timetable: TimetableEntity?

    init() {}

    init(timetable: TimetableEntity?) {
        self.timetable = timetable
    }
}

@available(iOS 17.0, *)
struct TodayNavIntent: AppIntent {
    static let title: LocalizedStringResource = LocalizedStringResource("widget_today_label")
    static let isDiscoverable: Bool = false

    @Parameter(title: "Delta")
    var delta: Int

    @Parameter(title: "Widget Key")
    var widgetKey: String

    /// 点击时画面显示的日期(天序号); 自动跳日后翻页要从它起算。
    @Parameter(title: "Shown Day")
    var shownDay: Int?

    init() {
        self.delta = 0
        self.widgetKey = "TodayWidgetRV"
    }

    init(delta: Int, widgetKey: String = "TodayWidgetRV", shownDay: Int? = nil) {
        self.delta = delta
        self.widgetKey = widgetKey
        self.shownDay = shownDay
    }

    func perform() async throws -> some IntentResult {
        let key = widgetKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetKey = key.isEmpty ? "TodayWidgetRV" : key
        TodayDateNavStore.navigate(targetKey, Date(), delta: delta, shownDay: shownDay)
        WidgetCenter.shared.reloadTimelines(ofKind: "TodayWidgetRV")
        WidgetCenter.shared.reloadTimelines(ofKind: "LockScreenCourseWidget")
        return .result()
    }
}
#endif
