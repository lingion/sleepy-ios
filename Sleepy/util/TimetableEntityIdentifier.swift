import Foundation

/// Converts stable SQLite timetable IDs to the String identifiers accepted by AppIntents.
enum TimetableEntityIdentifier {
    static func string(for databaseID: Int64) -> String {
        String(databaseID)
    }

    /// Reject malformed, zero, negative, and non-canonical identifiers before querying SQLite.
    static func databaseID(from entityID: String) -> Int64? {
        guard let databaseID = Int64(entityID),
              databaseID > 0,
              string(for: databaseID) == entityID else { return nil }
        return databaseID
    }
}
