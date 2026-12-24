import XCTest

final class QuotaSnapshotTests: XCTestCase {
    private func sampleSnapshot() -> QuotaSnapshot {
        QuotaSnapshot(
            description: nil,
            groups: [
                QuotaGroup(
                    name: "Gemini Models",
                    description: nil,
                    buckets: [
                        QuotaBucket(
                            id: "gemini-weekly",
                            name: "Weekly Limit Remaining",
                            window: "weekly",
                            remainingFraction: 0.37,
                            resetTime: nil,
                            description: nil
                        ),
                        QuotaBucket(
                            id: "gemini-5h",
                            name: "Five Hour Limit Remaining",
                            window: "5h",
                            remainingFraction: 0.91,
                            resetTime: nil,
                            description: nil
                        ),
                    ]
                ),
                QuotaGroup(
                    name: "Claude and GPT models",
                    description: nil,
                    buckets: [
                        QuotaBucket(
                            id: "3p-weekly",
                            name: "Weekly Limit Remaining",
                            window: "weekly",
                            remainingFraction: 0.50,
                            resetTime: nil,
                            description: nil
                        ),
                    ]
                ),
            ]
        )
    }

    func testLowestBucketReturnsMinimumRemainingFraction() {
        let snapshot = sampleSnapshot()

        XCTAssertEqual(snapshot.lowestBucket?.id, "gemini-weekly")
        XCTAssertEqual(snapshot.primaryRemainingPercent(for: AppSettings.lowestBucketID), 37)
    }

    func testSelectedBucketReturnsMatchingEntry() {
        let snapshot = sampleSnapshot()

        let entry = snapshot.selectedEntry(for: "3p-weekly")
        XCTAssertEqual(entry?.group.name, "Claude and GPT models")
        XCTAssertEqual(entry?.bucket.remainingPercent, 50)
    }

    func testUnknownBucketIDFallsBackToLowest() {
        let snapshot = sampleSnapshot()

        XCTAssertEqual(snapshot.selectedEntry(for: "nonexistent")?.bucket.id, "gemini-weekly")
    }

    func testShortWindowLabels() {
        let snapshot = sampleSnapshot()
        XCTAssertEqual(snapshot.groups[0].buckets[0].shortWindowLabel, "Weekly")
        XCTAssertEqual(snapshot.groups[0].buckets[1].shortWindowLabel, "5-Hour")
    }
}
