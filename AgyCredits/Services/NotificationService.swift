import Foundation
import UserNotifications

protocol LowQuotaNotifying {
    /// Fire-and-forget: the caller must not wait for notification delivery.
    func notifyLowQuota(percent: Int, threshold: Int, label: String?)
}

/// Sends a local notification when the remaining quota crosses below the threshold.
/// If authorization is denied or unavailable (for example an unsigned local
/// build), the store still shows an in-app warning.
final class NotificationService: LowQuotaNotifying {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func notifyLowQuota(percent: Int, threshold: Int, label: String?) {
        Task {
            await send(percent: percent, threshold: threshold, label: label)
        }
    }

    private func send(percent: Int, threshold: Int, label: String?) async {
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                guard granted else { return }
            } catch {
                return
            }
        case .authorized, .provisional, .ephemeral:
            break
        case .denied:
            return
        @unknown default:
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "Agy quota is low"
        if let label, !label.isEmpty {
            content.body = "\(label) is at \(PercentFormatter.string(fromPercent: percent)), below your \(PercentFormatter.string(fromPercent: threshold)) threshold."
        } else {
            content.body = "Remaining quota is \(PercentFormatter.string(fromPercent: percent)), below your \(PercentFormatter.string(fromPercent: threshold)) threshold."
        }
        content.sound = .default
        content.threadIdentifier = "agy-low-quota"

        // A unique identifier per alert avoids macOS treating a later alert
        // as an update to an older notification that is still in Notification
        // Center.
        let request = UNNotificationRequest(
            identifier: "agy-low-quota-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}
