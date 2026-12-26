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
                            remainingFraction: 0.35,
                            resetTime: nil,
                            description: nil
                        ),
                        QuotaBucket(
                            id: "gemini-5h",
                            name: "Five Hour Limit Remaining",
                            window: "5h",
                            remainingFraction: 0.82,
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
                        QuotaBucket(
                            id: "3p-5h",
                            name: "Five Hour Limit Remaining",
                            window: "5h",
                            remainingFraction: 1.0,
                            resetTime: nil,
                            description: nil
                        ),
                    ]
                ),
            ]
        )
    }

    func testMenuBarTextShowsFiveHourAndWeeklyAcrossAllGroups() {
        let snapshot = sampleSnapshot()

        XCTAssertEqual(snapshot.menuBarText(forGroup: AppSettings.lowestGroupID), "82% / 35%")
    }

    func testMenuBarTextForSpecificGroupShowsThatGroupsWindows() {
        let snapshot = sampleSnapshot()

        XCTAssertEqual(snapshot.menuBarText(forGroup: "Gemini Models"), "82% / 35%")
        XCTAssertEqual(snapshot.menuBarText(forGroup: "Claude and GPT models"), "100% / 50%")
    }

    func testUnknownGroupFallsBackToAllGroups() {
        let snapshot = sampleSnapshot()

        XCTAssertEqual(snapshot.menuBarText(forGroup: "Unknown Group"), "82% / 35%")
    }

    func testDefaultGroupMatchesGeminiGroupCaseInsensitively() {
        let snapshot = QuotaSnapshot(
            description: nil,
            groups: [
                QuotaGroup(
                    name: "Claude and GPT models",
                    description: nil,
                    buckets: [
                        QuotaBucket(
                            id: "3p-weekly",
                            name: "Weekly Limit Remaining",
                            window: "weekly",
                            remainingFraction: 0.20,
                            resetTime: nil,
                            description: nil
                        ),
                        QuotaBucket(
                            id: "3p-5h",
                            name: "Five Hour Limit Remaining",
                            window: "5h",
                            remainingFraction: 0.90,
                            resetTime: nil,
                            description: nil
                        ),
                    ]
                ),
                QuotaGroup(
                    name: "Gemini",
                    description: nil,
                    buckets: [
                        QuotaBucket(
                            id: "gemini-weekly",
                            name: "Weekly Limit Remaining",
                            window: "weekly",
                            remainingFraction: 0.81,
                            resetTime: nil,
                            description: nil
                        ),
                        QuotaBucket(
                            id: "gemini-5h",
                            name: "Five Hour Limit Remaining",
                            window: "5h",
                            remainingFraction: 0.52,
                            resetTime: nil,
                            description: nil
                        ),
                    ]
                ),
            ]
        )

        XCTAssertEqual(snapshot.menuBarText(forGroup: AppSettings.defaultMenuBarGroup), "52% / 81%")
    }

    func testLowestBucketReturnsMinimumRemainingFraction() {
        let snapshot = sampleSnapshot()

        XCTAssertEqual(snapshot.lowestBucket?.id, "gemini-weekly")
        XCTAssertEqual(snapshot.lowestEntry(forGroup: "Claude and GPT models")?.bucket.id, "3p-weekly")
    }

    func testShortWindowLabels() {
        let snapshot = sampleSnapshot()
        XCTAssertEqual(snapshot.groups[0].buckets[0].shortWindowLabel, "Weekly")
        XCTAssertEqual(snapshot.groups[0].buckets[1].shortWindowLabel, "5-Hour")
    }
}
