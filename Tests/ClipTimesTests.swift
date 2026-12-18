import XCTest
#if SWIFT_PACKAGE
@testable import BeleefCore
#else
@testable import Beleef
#endif

final class ClipTimesTests: XCTestCase {
    func testTwelveSecondScreenRecordingSchedule() {
        XCTAssertEqual(ClipTimes.samples(seconds: 12), [1, 3, 5, 7, 9, 11])
    }

    func testBoundsAndShortClips() {
        XCTAssertEqual(ClipTimes.samples(seconds: 0.1), [0.05])
        let times = ClipTimes.samples(seconds: 1800)
        XCTAssertEqual(times.count, 12)
        XCTAssertEqual(times.first, 75)
        XCTAssertEqual(times.last, 1725)
        XCTAssertEqual(times.sorted(), times)
        for duration in [Double.nan, .infinity, -1, 0, 1800.1, Double.greatestFiniteMagnitude] {
            XCTAssertTrue(ClipTimes.samples(seconds: duration).isEmpty)
        }
    }

    func testDecoderTimesAreStableAndBounded() {
        XCTAssertEqual(ClipTimes.milliseconds(actual: 62.437), 62_437)
        XCTAssertEqual(ClipTimes.label(milliseconds: 62_437), "01:02.4")
        XCTAssertEqual(ClipTimes.milliseconds(actual: 1.00001), ClipTimes.milliseconds(actual: 1.00002))
        XCTAssertNil(ClipTimes.milliseconds(actual: -.infinity))
        XCTAssertNil(ClipTimes.milliseconds(actual: .nan))
        XCTAssertNil(ClipTimes.milliseconds(actual: -1))
    }

    func testEdgeContrastOnlyRanksDetail() {
        XCTAssertEqual(ClipTimes.contrast([92, 92, 92, 92], width: 2), 0)
        XCTAssertGreaterThan(ClipTimes.contrast([0, 255, 255, 0], width: 2), 0)
        XCTAssertEqual(ClipTimes.contrast([100], width: 0), 0)
        XCTAssertEqual(ClipTimes.contrast([9, 9, 9], width: 2), 0)
    }
}
