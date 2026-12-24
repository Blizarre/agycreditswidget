import XCTest

final class PercentFormatterTests: XCTestCase {
    func testZeroFraction() {
        XCTAssertEqual(PercentFormatter.string(fromFraction: 0), "0%")
    }

    func testFullFraction() {
        XCTAssertEqual(PercentFormatter.string(fromFraction: 1), "100%")
    }

    func testRoundsHalfUp() {
        XCTAssertEqual(PercentFormatter.string(fromFraction: 0.3671), "37%")
        XCTAssertEqual(PercentFormatter.string(fromFraction: 0.505), "51%")
    }

    func testClampsOutOfRangeValues() {
        XCTAssertEqual(PercentFormatter.string(fromFraction: -0.2), "0%")
        XCTAssertEqual(PercentFormatter.string(fromFraction: 1.5), "100%")
        XCTAssertEqual(PercentFormatter.string(fromPercent: -10), "0%")
        XCTAssertEqual(PercentFormatter.string(fromPercent: 120), "100%")
    }

    func testResetCountdownFormatting() {
        let now = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertEqual(
            PercentFormatter.resetCountdown(until: now.addingTimeInterval(30), from: now),
            "Resets soon"
        )
        XCTAssertEqual(
            PercentFormatter.resetCountdown(until: now.addingTimeInterval(45 * 60), from: now),
            "Resets in 45m"
        )
        XCTAssertEqual(
            PercentFormatter.resetCountdown(until: now.addingTimeInterval(4 * 3600 + 34 * 60), from: now),
            "Resets in 4h 34m"
        )
        XCTAssertEqual(
            PercentFormatter.resetCountdown(until: now.addingTimeInterval(2 * 86400 + 15 * 3600), from: now),
            "Resets in 2d 15h"
        )
    }
}
