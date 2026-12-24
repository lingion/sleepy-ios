import WidgetKit
import XCTest
@testable import Sleepy

final class WidgetPreviewAndTodayOverrideTests: XCTestCase {
    func testPreviewFamilyFollowsRequestedSizeThenKindDefault() {
        for family in [WidgetFamily.systemSmall, .systemMedium, .systemLarge] {
            XCTAssertEqual(WidgetAppearancePreviewLayout.family(kind: "WeekGridWidgetV19", requested: family), family)
            XCTAssertEqual(WidgetAppearancePreviewLayout.family(kind: "TodayWidgetRV", requested: family), family)
        }
        XCTAssertEqual(WidgetAppearancePreviewLayout.family(kind: "WeekGridWidgetV19", requested: nil), .systemLarge)
        XCTAssertEqual(WidgetAppearancePreviewLayout.family(kind: "WeekListWidgetRV", requested: nil), .systemMedium)
    }

    func testPreviewScaleFitsWidthWithoutEnlarging() {
        XCTAssertEqual(WidgetAppearancePreviewLayout.scale(contentWidth: 158, cardWidth: 343), 1)
        XCTAssertEqual(WidgetAppearancePreviewLayout.scale(contentWidth: 338, cardWidth: 193), 0.5, accuracy: 0.0001)
        XCTAssertEqual(WidgetAppearancePreviewLayout.scale(contentWidth: 338, cardWidth: 0), 1)
    }

    func testTodayOverrideExpiresWhenDayOrTargetChanges() {
        let day = Date(timeIntervalSince1970: 1_792_368_000)
        let next = day.addingTimeInterval(86_400)
        let target = day.addingTimeInterval(3 * 86_400)
        let saved: TodayOverrideKey? = TodayOverrideKey(civilDay: day, target: target)
        XCTAssertEqual(saved, TodayOverrideKey(civilDay: day, target: target))
        XCTAssertNotEqual(saved, TodayOverrideKey(civilDay: next, target: target))
        XCTAssertNotEqual(saved, TodayOverrideKey(civilDay: day, target: next))
        XCTAssertNotEqual(saved, TodayOverrideKey(civilDay: day, target: nil))
    }
}
