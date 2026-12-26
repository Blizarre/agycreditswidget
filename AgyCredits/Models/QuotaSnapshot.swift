import Foundation

/// A single quota window (for example 5-hour or weekly) within a model group.
struct QuotaBucket: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let window: String?
    let remainingFraction: Double
    let resetTime: Date?
    let description: String?

    /// Remaining percentage in 0...100, rounded half-up to the nearest integer.
    var remainingPercent: Int {
        let clamped = min(max(remainingFraction, 0), 1)
        return Int((clamped * 100).rounded(.toNearestOrAwayFromZero))
    }

    var isFiveHourWindow: Bool {
        window?.lowercased() == "5h"
    }

    var isWeeklyWindow: Bool {
        window?.lowercased() == "weekly"
    }

    /// Concise window label for compact displays.
    var shortWindowLabel: String {
        switch window?.lowercased() {
        case "5h":
            return "5-Hour"
        case "weekly":
            return "Weekly"
        default:
            return name
        }
    }
}

/// A model group returned by `agy usage --json` (for example Gemini Models).
struct QuotaGroup: Equatable, Sendable, Identifiable {
    var id: String { name }
    let name: String
    let description: String?
    let buckets: [QuotaBucket]
}

/// A point-in-time view of an Antigravity account's quota across model groups.
struct QuotaSnapshot: Equatable, Sendable {
    let description: String?
    let groups: [QuotaGroup]

    var allBuckets: [QuotaBucket] {
        groups.flatMap(\.buckets)
    }

    /// All `(group, bucket)` pairs in response order.
    var allEntries: [(group: QuotaGroup, bucket: QuotaBucket)] {
        groups.flatMap { group in
            group.buckets.map { (group: group, bucket: $0) }
        }
    }

    /// The bucket with the lowest remaining fraction across all groups.
    var lowestBucket: QuotaBucket? {
        allBuckets.min { $0.remainingFraction < $1.remainingFraction }
    }

    /// Returns the buckets scoped to a specific group name, or all buckets when
    /// `groupName` is nil/empty/`lowest` or not found.
    func scopedGroups(for groupName: String?) -> [QuotaGroup] {
        if let groupName,
           !groupName.isEmpty,
           groupName != AppSettings.lowestGroupID {
            if let match = groups.first(where: { $0.name == groupName }) {
                return [match]
            }
            if groupName == AppSettings.defaultMenuBarGroup,
               let geminiMatch = groups.first(where: {
                   $0.name.localizedCaseInsensitiveContains("gemini")
               }) {
                return [geminiMatch]
            }
        }
        return groups
    }

    /// Returns the lowest 5-hour bucket and lowest weekly bucket within the
    /// selected group scope.
    func windowPair(forGroup groupName: String?) -> (fiveHour: QuotaBucket?, weekly: QuotaBucket?) {
        let buckets = scopedGroups(for: groupName).flatMap(\.buckets)
        let fiveHour = buckets
            .filter(\.isFiveHourWindow)
            .min { $0.remainingFraction < $1.remainingFraction }
        let weekly = buckets
            .filter(\.isWeeklyWindow)
            .min { $0.remainingFraction < $1.remainingFraction }
        return (fiveHour, weekly)
    }

    /// Returns the lowest remaining `(group, bucket)` pair within the selected group scope.
    func lowestEntry(forGroup groupName: String?) -> (group: QuotaGroup, bucket: QuotaBucket)? {
        let entries = scopedGroups(for: groupName).flatMap { group in
            group.buckets.map { (group: group, bucket: $0) }
        }
        return entries.min { $0.bucket.remainingFraction < $1.bucket.remainingFraction }
    }

    /// Formats the menu bar text as `5h% / weekly%` (for example `82% / 35%`).
    func menuBarText(forGroup groupName: String?) -> String? {
        let pair = windowPair(forGroup: groupName)
        switch (pair.fiveHour, pair.weekly) {
        case (let fiveHour?, let weekly?):
            return "\(PercentFormatter.string(fromPercent: fiveHour.remainingPercent)) / \(PercentFormatter.string(fromPercent: weekly.remainingPercent))"
        case (let fiveHour?, nil):
            return PercentFormatter.string(fromPercent: fiveHour.remainingPercent)
        case (nil, let weekly?):
            return PercentFormatter.string(fromPercent: weekly.remainingPercent)
        case (nil, nil):
            guard let lowest = lowestEntry(forGroup: groupName)?.bucket else { return nil }
            return PercentFormatter.string(fromPercent: lowest.remainingPercent)
        }
    }
}
