import XCTest
@testable import Sleepy

final class TimetableEntityIdentifierTests: XCTestCase {
    func testDatabaseIdentifierRoundTripsCanonicalPositiveIDs() {
        for databaseID: Int64 in [1, 42, Int64.max] {
            let entityID = TimetableEntityIdentifier.string(for: databaseID)

            XCTAssertEqual(entityID, String(databaseID))
            XCTAssertEqual(TimetableEntityIdentifier.databaseID(from: entityID), databaseID)
        }
    }

    func testDatabaseIdentifierRejectsMalformedOrNonCanonicalValues() {
        for entityID in ["", "0", "-1", "+1", "01", " 1", "1 ", "1.0", "9223372036854775808"] {
            XCTAssertNil(TimetableEntityIdentifier.databaseID(from: entityID), "Unexpectedly accepted: \(entityID)")
        }
    }
}
