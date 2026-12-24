import Foundation

/// The JSON shape returned by `agy usage --json`.
struct QuotaResponse: Decodable {
    struct Command: Decodable {
        let name: String?
        let data: UsageData?
    }

    struct UsageData: Decodable {
        let description: String?
        let groups: [Group]?
    }

    struct Group: Decodable {
        let name: String
        let description: String?
        let buckets: [Bucket]?
    }

    struct Bucket: Decodable {
        let id: String
        let name: String
        let description: String?
        let window: String?
        let remainingFraction: Double
        let resetTime: String?

        enum CodingKeys: String, CodingKey {
            case id
            case name
            case description
            case window
            case remainingFraction = "remaining_fraction"
            case resetTime = "reset_time"
        }
    }

    let status: String?
    let response: String?
    let command: Command?

    var snapshot: QuotaSnapshot? {
        guard let data = command?.data, let rawGroups = data.groups else {
            return nil
        }

        let groups = rawGroups.map { rawGroup in
            let buckets = (rawGroup.buckets ?? []).map { rawBucket in
                QuotaBucket(
                    id: rawBucket.id,
                    name: rawBucket.name,
                    window: rawBucket.window,
                    remainingFraction: min(max(rawBucket.remainingFraction, 0), 1),
                    resetTime: Self.parseISO8601(rawBucket.resetTime),
                    description: rawBucket.description
                )
            }
            return QuotaGroup(
                name: rawGroup.name,
                description: rawGroup.description,
                buckets: buckets
            )
        }

        return QuotaSnapshot(description: data.description, groups: groups)
    }

    private static func parseISO8601(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }
}
