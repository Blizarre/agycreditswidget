import Foundation

/// Formats quota percentages and reset countdowns for the menu bar and popover.
enum PercentFormatter {
    static func string(fromFraction fraction: Double) -> String {
        let clamped = min(max(fraction, 0), 1)
        let percent = Int((clamped * 100).rounded(.toNearestOrAwayFromZero))
        return "\(percent)%"
    }

    static func string(fromPercent percent: Int) -> String {
        let clamped = min(max(percent, 0), 100)
        return "\(clamped)%"
    }

    static func resetCountdown(until date: Date, from now: Date = Date()) -> String {
        let interval = date.timeIntervalSince(now)
        if interval <= 60 {
            return "Resets soon"
        }

        let totalMinutes = Int(interval / 60)
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return hours > 0 ? "Resets in \(days)d \(hours)h" : "Resets in \(days)d"
        }
        if hours > 0 {
            return minutes > 0 ? "Resets in \(hours)h \(minutes)m" : "Resets in \(hours)h"
        }
        return "Resets in \(minutes)m"
    }
}
