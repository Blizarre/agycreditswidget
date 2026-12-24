import XCTest

final class LowQuotaTrackerTests: XCTestCase {
    func testDownwardCrossingNotifies() {
        var tracker = LowQuotaTracker()

        XCTAssertTrue(tracker.shouldNotify(remainingPercent: 18, threshold: 20))
    }

    func testStayingBelowDoesNotNotifyAgain() {
        var tracker = LowQuotaTracker()

        XCTAssertTrue(tracker.shouldNotify(remainingPercent: 18, threshold: 20))
        XCTAssertFalse(tracker.shouldNotify(remainingPercent: 15, threshold: 20))
        XCTAssertFalse(tracker.shouldNotify(remainingPercent: 5, threshold: 20))
    }

    func testRisingAboveRearmsNotification() {
        var tracker = LowQuotaTracker()

        XCTAssertTrue(tracker.shouldNotify(remainingPercent: 18, threshold: 20))
        XCTAssertFalse(tracker.shouldNotify(remainingPercent: 40, threshold: 20))
        XCTAssertTrue(tracker.shouldNotify(remainingPercent: 10, threshold: 20))
    }

    func testExactlyAtThresholdIsNotBelow() {
        var tracker = LowQuotaTracker()

        XCTAssertFalse(tracker.shouldNotify(remainingPercent: 20, threshold: 20))
    }

    func testPersistedBelowStateSuppressesNotification() {
        var tracker = LowQuotaTracker(wasBelowThreshold: true)

        XCTAssertFalse(tracker.shouldNotify(remainingPercent: 5, threshold: 20))
    }
}
