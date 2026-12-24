import Foundation

/// Tracks whether the remaining quota percentage has crossed below the
/// configured threshold.
///
/// A notification is emitted only on a downward crossing. Staying below the
/// threshold does not notify again; rising back to or above it re-arms the
/// tracker for the next crossing.
struct LowQuotaTracker {
    private(set) var wasBelowThreshold: Bool

    init(wasBelowThreshold: Bool = false) {
        self.wasBelowThreshold = wasBelowThreshold
    }

    mutating func shouldNotify(remainingPercent: Int, threshold: Int) -> Bool {
        let isBelow = remainingPercent < threshold
        let shouldNotify = isBelow && !wasBelowThreshold
        wasBelowThreshold = isBelow
        return shouldNotify
    }
}
