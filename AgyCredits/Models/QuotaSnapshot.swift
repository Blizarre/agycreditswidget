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

    /// The bucket with the lowest remaining fraction.
    var lowestBucket: QuotaBucket? {
        allBuckets.min { $0.remainingFraction < $1.remainingFraction }
    }

    /// Returns the requested bucket entry, or falls back to the lowest remaining bucket.
    func selectedEntry(for bucketID: String?) -> (group: QuotaGroup, bucket: QuotaBucket)? {
        let entries = allEntries
        if let bucketID,
           !bucketID.isEmpty,
           bucketID != AppSettings.lowestBucketID,
           let match = entries.first(where: { $0.bucket.id == bucketID }) {
            return match
        }
        return entries.min { $0.bucket.remainingFraction < $1.bucket.remainingFraction }
    }

    /// Remaining percentage (0...100) for the selected bucket, or the lowest bucket if unset.
    func primaryRemainingPercent(for bucketID: String?) -> Int? {
        selectedEntry(for: bucketID)?.bucket.remainingPercent
    }
}
