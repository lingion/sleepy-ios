import XCTest
@testable import Sleepy

final class SliderHapticTicksTests: XCTestCase {
    func testStepProducesOneIntervalPerIncrement() {
        XCTAssertEqual(SliderHapticTicks.intervals(span: 100, step: 1), 100)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 1, step: 0.05), 20)
        for value in 0...100 {
            XCTAssertEqual(SliderHapticTicks.index(value: Double(value), lower: 0, upper: 100, intervals: 100), value)
        }
    }

    func testContinuousSliderUsesFortyIntervalsAndOverrideWins() {
        XCTAssertEqual(SliderHapticTicks.intervals(span: 360, step: nil), 40)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 100, step: 1, override: 40), 40)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 2, step: nil, override: 20), 20)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 100, step: 1, override: 0), 100)
    }

    func testIndexCoversBothEndsAndClampsOutside() {
        XCTAssertEqual(SliderHapticTicks.index(value: -1, lower: -1, upper: 1, intervals: 20), 0)
        XCTAssertEqual(SliderHapticTicks.index(value: 0, lower: -1, upper: 1, intervals: 20), 10)
        XCTAssertEqual(SliderHapticTicks.index(value: 1, lower: -1, upper: 1, intervals: 20), 20)
        XCTAssertEqual(SliderHapticTicks.index(value: 5, lower: -1, upper: 1, intervals: 20), 20)
    }

    func testDegenerateInputsStayFinite() {
        XCTAssertEqual(SliderHapticTicks.index(value: 3, lower: 3, upper: 3, intervals: 40), 0)
        XCTAssertEqual(SliderHapticTicks.index(value: .nan, lower: 0, upper: 1, intervals: 40), 0)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 0, step: 1), 40)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 1, step: .infinity), 40)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 1, step: 0), 40)
        XCTAssertEqual(SliderHapticTicks.intervals(span: 1, step: 5), 1)
    }
}
