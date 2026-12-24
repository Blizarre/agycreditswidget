import Foundation
import Observation

/// Observable application state shared by the menu bar, popover and settings.
@MainActor
@Observable
final class CreditsStore {
    private static let refreshScheduleCheckInterval: TimeInterval = 30

    private let client: QuotaFetching
    private let now: () -> Date

    private var refreshTask: Task<Void, Never>?
    private var consecutiveFailures = 0

    private var slowRefreshInterval: TimeInterval
    private var fastRefreshInterval: TimeInterval
    private var unchangedRefreshLimit: Int
    private var isFastTier = false
    private var unchangedRefreshCount = 0

    private let userDefaults: UserDefaults
    private let notificationService: LowQuotaNotifying
    private var lowQuotaTracker: LowQuotaTracker

    private(set) var snapshot: QuotaSnapshot?
    private(set) var lastUpdated: Date?
    private(set) var error: QuotaError?
    private(set) var isLoading = false
    private(set) var lowQuotaThreshold: Int
    private(set) var cliPath: String
    private(set) var menuBarGroup: String

    init(
        client: QuotaFetching = AgyCLIClient(),
        now: @escaping () -> Date = Date.init,
        userDefaults: UserDefaults = .standard,
        notificationService: LowQuotaNotifying = NotificationService()
    ) {
        self.client = client
        self.now = now
        self.userDefaults = userDefaults
        self.notificationService = notificationService
        self.slowRefreshInterval = AppSettings.slowRefreshInterval(from: userDefaults)
        self.fastRefreshInterval = AppSettings.fastRefreshInterval(from: userDefaults)
        self.unchangedRefreshLimit = AppSettings.unchangedRefreshLimit(from: userDefaults)
        self.lowQuotaThreshold = AppSettings.lowQuotaThreshold(from: userDefaults)
        self.cliPath = AppSettings.cliPath(from: userDefaults)
        self.menuBarGroup = AppSettings.menuBarGroup(from: userDefaults)
        self.lowQuotaTracker = LowQuotaTracker(
            wasBelowThreshold: userDefaults.bool(forKey: AppSettings.lowQuotaWasBelowKey)
        )
    }

    var primaryEntry: (group: QuotaGroup, bucket: QuotaBucket)? {
        snapshot?.lowestEntry(forGroup: menuBarGroup)
    }

    var primaryRemainingPercent: Int? {
        primaryEntry?.bucket.remainingPercent
    }

    var primaryLabel: String? {
        guard let snapshot else { return nil }
        let scoped = snapshot.scopedGroups(for: menuBarGroup)
        if scoped.count == 1, let group = scoped.first {
            return "\(group.name) · 5-Hour / Weekly"
        }
        return "5-Hour / Weekly"
    }

    var menuBarText: String {
        snapshot?.menuBarText(forGroup: menuBarGroup) ?? "--% / --%"
    }

    var resolvedCLIPath: String? {
        AgyCLIClient.resolveCLIPath(customPath: cliPath)?.path
    }

    /// True when the displayed data is older than two slow refresh intervals.
    var isStale: Bool {
        guard let lastUpdated else { return false }
        return now().timeIntervalSince(lastUpdated) > slowRefreshInterval * 2
    }

    /// The interval currently used after a successful refresh.
    var currentRefreshInterval: TimeInterval {
        isFastTier ? fastRefreshInterval : slowRefreshInterval
    }

    var nextRefreshDelay: TimeInterval {
        Backoff.delay(
            afterFailures: consecutiveFailures,
            baseInterval: currentRefreshInterval
        )
    }

    var isLowQuota: Bool {
        guard let percent = primaryRemainingPercent else { return false }
        return percent < lowQuotaThreshold
    }

    /// Re-reads the threshold and display settings without running the CLI.
    func syncDisplaySettings() {
        let threshold = AppSettings.lowQuotaThreshold(from: userDefaults)
        if threshold != lowQuotaThreshold {
            lowQuotaThreshold = threshold
        }

        let group = AppSettings.menuBarGroup(from: userDefaults)
        if group != menuBarGroup {
            menuBarGroup = group
        }

        let path = AppSettings.cliPath(from: userDefaults)
        if path != cliPath {
            cliPath = path
        }
    }

    /// Re-reads the refresh schedule so Settings changes are picked up without
    /// relaunching the app.
    func syncRefreshSettings() {
        slowRefreshInterval = AppSettings.slowRefreshInterval(from: userDefaults)
        fastRefreshInterval = AppSettings.fastRefreshInterval(from: userDefaults)
        unchangedRefreshLimit = AppSettings.unchangedRefreshLimit(from: userDefaults)
    }

    /// Starts the background refresh loop. Refreshes immediately, then uses the
    /// slow interval while quota is steady and the fast interval after a
    /// change (or sooner when backing off from a transient failure).
    func start() {
        guard refreshTask == nil else { return }

        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                guard !Task.isCancelled else { return }

                let refreshedAt = self.now()
                while !Task.isCancelled {
                    let remaining = self.nextRefreshDelay
                        - self.now().timeIntervalSince(refreshedAt)
                    if remaining <= 0 { break }

                    let slice = min(remaining, Self.refreshScheduleCheckInterval)
                    do {
                        try await Task.sleep(nanoseconds: UInt64(slice * 1_000_000_000))
                    } catch {
                        return
                    }
                }
            }
        }
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    /// Restarts the loop when the refresh schedule changes so the new delays
    /// take effect immediately. Does nothing if the loop was never started.
    func restartRefreshLoop() {
        guard refreshTask != nil else { return }
        stop()
        start()
    }

    /// Refreshes when there is no data yet or the last update is older than
    /// the current refresh interval. Used when the popover opens.
    func refreshIfNeeded() async {
        syncDisplaySettings()
        syncRefreshSettings()

        if let lastUpdated,
           error == nil,
           now().timeIntervalSince(lastUpdated) < currentRefreshInterval {
            return
        }
        await refresh()
    }

    /// Fetches quota from the `agy` CLI unless a request is already running.
    func refresh() async {
        syncDisplaySettings()
        syncRefreshSettings()
        guard !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let newSnapshot = try await client.fetchQuota(cliPath: cliPath.isEmpty ? nil : cliPath)
            let previousSnapshot = snapshot
            snapshot = newSnapshot
            lastUpdated = now()
            error = nil
            resetFailureState()
            updateRefreshTier(previousSnapshot: previousSnapshot, newSnapshot: newSnapshot)
            if let entry = primaryEntry {
                evaluateLowQuota(
                    remainingPercent: entry.bucket.remainingPercent,
                    label: "\(entry.group.name) · \(entry.bucket.shortWindowLabel)"
                )
            }
        } catch is CancellationError {
            return
        } catch let quotaError as QuotaError {
            error = quotaError
            recordFailure(quotaError)
        } catch {
            self.error = .commandFailed(exitCode: 1, message: error.localizedDescription)
            recordFailure(self.error!)
        }
    }

    /// Validates the CLI without altering the currently displayed snapshot.
    func testCLI(cliPath overridePath: String? = nil) async -> Result<QuotaSnapshot, QuotaError> {
        let trimmed = overridePath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let effectivePath = trimmed.isEmpty ? (cliPath.isEmpty ? nil : cliPath) : trimmed

        do {
            let snapshot = try await client.fetchQuota(cliPath: effectivePath)
            return .success(snapshot)
        } catch is CancellationError {
            return .failure(.timedOut)
        } catch let quotaError as QuotaError {
            return .failure(quotaError)
        } catch {
            return .failure(.commandFailed(exitCode: 1, message: error.localizedDescription))
        }
    }

    /// A change in any bucket switches to the fast interval. While fast,
    /// consecutive unchanged checks count toward returning to the slow
    /// interval. The first successful load is a baseline, not a change.
    private func updateRefreshTier(previousSnapshot: QuotaSnapshot?, newSnapshot: QuotaSnapshot) {
        guard let previousSnapshot else {
            isFastTier = false
            unchangedRefreshCount = 0
            return
        }

        if previousSnapshot != newSnapshot {
            isFastTier = true
            unchangedRefreshCount = 0
            return
        }

        guard isFastTier else { return }

        unchangedRefreshCount += 1
        if unchangedRefreshCount >= unchangedRefreshLimit {
            isFastTier = false
            unchangedRefreshCount = 0
        }
    }

    private func recordFailure(_ quotaError: QuotaError) {
        guard quotaError.isRetryable else {
            resetFailureState()
            return
        }

        consecutiveFailures = min(consecutiveFailures + 1, 10)
    }

    private func resetFailureState() {
        consecutiveFailures = 0
    }

    private func evaluateLowQuota(remainingPercent: Int, label: String?) {
        let threshold = lowQuotaThreshold
        let storedThreshold = userDefaults.object(
            forKey: AppSettings.lastLowQuotaThresholdKey
        ) as? Int

        // A threshold change only rebases the crossing state. Notifications
        // are for quota movements, not for the user editing the threshold.
        // A missing stored threshold means this is the first evaluation.
        if let storedThreshold, storedThreshold != threshold {
            lowQuotaTracker = LowQuotaTracker(
                wasBelowThreshold: remainingPercent < threshold
            )
            persistLowQuotaState(threshold: threshold)
            return
        }

        let shouldNotify = lowQuotaTracker.shouldNotify(
            remainingPercent: remainingPercent,
            threshold: threshold
        )
        persistLowQuotaState(threshold: threshold)

        if shouldNotify {
            notificationService.notifyLowQuota(
                percent: remainingPercent,
                threshold: threshold,
                label: label
            )
        }
    }

    private func persistLowQuotaState(threshold: Int) {
        userDefaults.set(threshold, forKey: AppSettings.lastLowQuotaThresholdKey)
        userDefaults.set(
            lowQuotaTracker.wasBelowThreshold,
            forKey: AppSettings.lowQuotaWasBelowKey
        )
    }
}
