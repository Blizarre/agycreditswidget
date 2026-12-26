import XCTest

private final class MockClient: QuotaFetching, @unchecked Sendable {
    var result: Result<QuotaSnapshot, Error>
    var callCount = 0

    init(result: Result<QuotaSnapshot, Error>) {
        self.result = result
    }

    func fetchQuota(cliPath: String?) async throws -> QuotaSnapshot {
        callCount += 1
        return try result.get()
    }
}

private final class TestClock {
    var now = Date(timeIntervalSince1970: 1_000_000)
}

private actor BlockingClient: QuotaFetching {
    private var continuation: CheckedContinuation<QuotaSnapshot, Error>?
    private(set) var callCount = 0

    func fetchQuota(cliPath: String?) async throws -> QuotaSnapshot {
        callCount += 1
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    func resume(returning snapshot: QuotaSnapshot) {
        continuation?.resume(returning: snapshot)
        continuation = nil
    }
}

private final class MockNotifier: LowQuotaNotifying {
    struct Call: Equatable {
        let percent: Int
        let threshold: Int
    }

    var calls: [Call] = []

    func notifyLowQuota(percent: Int, threshold: Int, label: String?) {
        calls.append(Call(percent: percent, threshold: threshold))
    }
}

private func makeTestDefaults() -> UserDefaults {
    let suite = "AgyCreditsTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

private func makeSnapshot(fraction: Double, fiveHourFraction: Double? = nil) -> QuotaSnapshot {
    var buckets = [
        QuotaBucket(
            id: "gemini-weekly",
            name: "Weekly Limit Remaining",
            window: "weekly",
            remainingFraction: fraction,
            resetTime: nil,
            description: nil
        )
    ]
    if let fiveHourFraction {
        buckets.append(
            QuotaBucket(
                id: "gemini-5h",
                name: "Five Hour Limit Remaining",
                window: "5h",
                remainingFraction: fiveHourFraction,
                resetTime: nil,
                description: nil
            )
        )
    }
    return QuotaSnapshot(
        description: nil,
        groups: [
            QuotaGroup(
                name: "Gemini Models",
                description: nil,
                buckets: buckets
            )
        ]
    )
}

@MainActor
final class CreditsStoreTests: XCTestCase {
    func testRefreshPopulatesSnapshotAndMenuBarText() async {
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.35, fiveHourFraction: 0.82)))
        let store = CreditsStore(
            client: client,
            userDefaults: makeTestDefaults(),
            notificationService: MockNotifier()
        )

        XCTAssertEqual(store.menuBarText, "--% / --%")

        await store.refresh()

        XCTAssertEqual(client.callCount, 1)
        XCTAssertEqual(store.primaryRemainingPercent, 35)
        XCTAssertEqual(store.menuBarText, "82% / 35%")
        XCTAssertNil(store.error)
    }

    func testDefaultMenuBarGroupShowsGeminiOnlyEvenWhenOtherGroupIsLower() async {
        let snapshot = QuotaSnapshot(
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
        let defaults = makeTestDefaults()
        let client = MockClient(result: .success(snapshot))
        let store = CreditsStore(
            client: client,
            userDefaults: defaults,
            notificationService: MockNotifier()
        )

        await store.refresh()

        XCTAssertEqual(store.menuBarGroup, AppSettings.defaultMenuBarGroup)
        XCTAssertEqual(store.menuBarText, "52% / 81%")
        XCTAssertEqual(store.primaryRemainingPercent, 52)
    }

    func testStaleAfterTwoRefreshIntervals() async {
        let clock = TestClock()
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.8)))
        let store = CreditsStore(
            client: client,
            now: { clock.now },
            userDefaults: makeTestDefaults(),
            notificationService: MockNotifier()
        )

        await store.refresh()
        XCTAssertFalse(store.isStale)

        clock.now = clock.now.addingTimeInterval(AppSettings.defaultSlowRefreshInterval * 2 + 1)
        XCTAssertTrue(store.isStale)
    }

    func testLowQuotaNotifiesOnlyOnDownwardCrossing() async {
        let notifier = MockNotifier()
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.15)))
        let store = CreditsStore(
            client: client,
            userDefaults: makeTestDefaults(),
            notificationService: notifier
        )

        await store.refresh()
        XCTAssertEqual(notifier.calls.count, 1)
        XCTAssertTrue(store.isLowQuota)

        await store.refresh()
        XCTAssertEqual(notifier.calls.count, 1)

        client.result = .success(makeSnapshot(fraction: 0.50))
        await store.refresh()
        XCTAssertFalse(store.isLowQuota)

        client.result = .success(makeSnapshot(fraction: 0.10))
        await store.refresh()
        XCTAssertEqual(notifier.calls.count, 2)
    }

    func testLowQuotaStatePersistsAcrossStores() async {
        let defaults = makeTestDefaults()
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.15)))

        let firstNotifier = MockNotifier()
        let first = CreditsStore(
            client: client,
            userDefaults: defaults,
            notificationService: firstNotifier
        )
        await first.refresh()
        XCTAssertEqual(firstNotifier.calls.count, 1)

        let secondNotifier = MockNotifier()
        let second = CreditsStore(
            client: client,
            userDefaults: defaults,
            notificationService: secondNotifier
        )
        await second.refresh()
        XCTAssertEqual(secondNotifier.calls.count, 0)
    }

    func testOverlappingRefreshIsIgnored() async {
        let client = BlockingClient()
        let store = CreditsStore(
            client: client,
            userDefaults: makeTestDefaults(),
            notificationService: MockNotifier()
        )

        let first = Task { await store.refresh() }
        for _ in 0..<200 {
            if await client.callCount == 1 { break }
            await Task.yield()
        }

        let firstCallCount = await client.callCount
        XCTAssertEqual(firstCallCount, 1)
        await store.refresh()
        let secondCallCount = await client.callCount
        XCTAssertEqual(secondCallCount, 1)

        await client.resume(returning: makeSnapshot(fraction: 0.65))
        await first.value

        XCTAssertEqual(store.primaryRemainingPercent, 65)
    }

    func testRefreshIfNeededSkipsFreshDataAndRefreshesWhenStale() async {
        let clock = TestClock()
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.8)))
        let store = CreditsStore(
            client: client,
            now: { clock.now },
            userDefaults: makeTestDefaults(),
            notificationService: MockNotifier()
        )

        await store.refresh()
        XCTAssertEqual(client.callCount, 1)

        clock.now = clock.now.addingTimeInterval(store.currentRefreshInterval - 1)
        await store.refreshIfNeeded()
        XCTAssertEqual(client.callCount, 1)

        clock.now = clock.now.addingTimeInterval(2)
        await store.refreshIfNeeded()
        XCTAssertEqual(client.callCount, 2)
    }

    func testRefreshIfNeededRetriesAfterError() async {
        let clock = TestClock()
        let client = MockClient(result: .failure(QuotaError.timedOut))
        let store = CreditsStore(
            client: client,
            now: { clock.now },
            userDefaults: makeTestDefaults(),
            notificationService: MockNotifier()
        )

        await store.refresh()
        XCTAssertEqual(client.callCount, 1)

        clock.now = clock.now.addingTimeInterval(1)
        await store.refreshIfNeeded()
        XCTAssertEqual(client.callCount, 2)
    }

    func testRaisingThresholdAboveQuotaDoesNotNotify() async {
        let defaults = makeTestDefaults()
        defaults.set(10, forKey: AppSettings.lowQuotaThresholdKey)
        let notifier = MockNotifier()
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.30)))
        let store = CreditsStore(
            client: client,
            userDefaults: defaults,
            notificationService: notifier
        )

        await store.refresh()
        XCTAssertEqual(notifier.calls.count, 0)

        defaults.set(50, forKey: AppSettings.lowQuotaThresholdKey)
        await store.refresh()
        XCTAssertEqual(notifier.calls.count, 0)
        XCTAssertTrue(store.isLowQuota)
    }

    func testQuotaChangeSwitchesToFastIntervalAndReturnsToSlow() async {
        let defaults = makeTestDefaults()
        defaults.set(2, forKey: AppSettings.unchangedRefreshLimitKey)
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.80)))
        let store = CreditsStore(
            client: client,
            userDefaults: defaults,
            notificationService: MockNotifier()
        )

        await store.refresh()
        XCTAssertEqual(store.currentRefreshInterval, 300)

        client.result = .success(makeSnapshot(fraction: 0.75))
        await store.refresh()
        XCTAssertEqual(store.currentRefreshInterval, 60)

        await store.refresh()
        XCTAssertEqual(store.currentRefreshInterval, 60)

        await store.refresh()
        XCTAssertEqual(store.currentRefreshInterval, 300)
    }

    func testFailureBackoffOverridesFastInterval() async {
        let defaults = makeTestDefaults()
        defaults.set(30.0, forKey: AppSettings.fastRefreshIntervalKey)
        let client = MockClient(result: .success(makeSnapshot(fraction: 0.80)))
        let store = CreditsStore(
            client: client,
            userDefaults: defaults,
            notificationService: MockNotifier()
        )

        await store.refresh()
        client.result = .success(makeSnapshot(fraction: 0.70))
        await store.refresh()
        XCTAssertEqual(store.nextRefreshDelay, 30)

        client.result = .failure(QuotaError.timedOut)
        await store.refresh()
        XCTAssertEqual(store.nextRefreshDelay, 60)
    }

    func testRefreshSettingsAreClamped() {
        let defaults = makeTestDefaults()
        defaults.set(10.0, forKey: AppSettings.slowRefreshIntervalKey)
        defaults.set(600.0, forKey: AppSettings.fastRefreshIntervalKey)
        defaults.set(0, forKey: AppSettings.unchangedRefreshLimitKey)

        XCTAssertEqual(AppSettings.slowRefreshInterval(from: defaults), 60)
        XCTAssertEqual(AppSettings.fastRefreshInterval(from: defaults), 60)
        XCTAssertEqual(AppSettings.unchangedRefreshLimit(from: defaults), 1)
    }
}
