import Foundation

enum AppSettings {
    static let lowQuotaThresholdKey = "lowQuotaThreshold"
    static let lowQuotaWasBelowKey = "lowQuotaWasBelow"
    static let lastLowQuotaThresholdKey = "lastLowQuotaThreshold"
    static let slowRefreshIntervalKey = "slowRefreshInterval"
    static let fastRefreshIntervalKey = "fastRefreshInterval"
    static let unchangedRefreshLimitKey = "unchangedRefreshLimit"
    static let cliPathKey = "agyCLIPath"
    static let menuBarGroupKey = "menuBarGroup"

    static let lowestGroupID = "lowest"
    static let defaultMenuBarGroup = "Gemini Models"

    static let defaultLowQuotaThreshold = 20
    static let defaultSlowRefreshInterval: TimeInterval = 300
    static let defaultFastRefreshInterval: TimeInterval = 60
    static let defaultUnchangedRefreshLimit = 5

    static let minimumSlowRefreshInterval: TimeInterval = 60
    static let minimumFastRefreshInterval: TimeInterval = 30
    static let minimumUnchangedRefreshLimit = 1

    static func lowQuotaThreshold(from defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: lowQuotaThresholdKey) != nil else {
            return defaultLowQuotaThreshold
        }
        return min(max(defaults.integer(forKey: lowQuotaThresholdKey), 0), 100)
    }

    static func cliPath(from defaults: UserDefaults = .standard) -> String {
        (defaults.string(forKey: cliPathKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func menuBarGroup(from defaults: UserDefaults = .standard) -> String {
        let value = (defaults.string(forKey: menuBarGroupKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? defaultMenuBarGroup : value
    }

    /// The interval used while quota is steady.
    static func slowRefreshInterval(from defaults: UserDefaults = .standard) -> TimeInterval {
        let stored = defaults.object(forKey: slowRefreshIntervalKey) != nil
            ? defaults.double(forKey: slowRefreshIntervalKey)
            : defaultSlowRefreshInterval
        guard stored.isFinite else { return defaultSlowRefreshInterval }
        return max(stored, minimumSlowRefreshInterval)
    }

    /// The interval used after quota changes. Never exceeds the slow
    /// interval, so the fast tier can only speed things up.
    static func fastRefreshInterval(from defaults: UserDefaults = .standard) -> TimeInterval {
        let stored = defaults.object(forKey: fastRefreshIntervalKey) != nil
            ? defaults.double(forKey: fastRefreshIntervalKey)
            : defaultFastRefreshInterval
        guard stored.isFinite else { return defaultFastRefreshInterval }
        let clamped = max(stored, minimumFastRefreshInterval)
        return min(clamped, slowRefreshInterval(from: defaults))
    }

    /// How many consecutive unchanged checks are needed before returning to
    /// the slow interval.
    static func unchangedRefreshLimit(from defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: unchangedRefreshLimitKey) != nil else {
            return defaultUnchangedRefreshLimit
        }
        return max(defaults.integer(forKey: unchangedRefreshLimitKey), minimumUnchangedRefreshLimit)
    }
}
