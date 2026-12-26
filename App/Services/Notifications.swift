import Foundation
import TrainerCore
import UserNotifications

/// Hands the reminders to iOS, which delivers them without the app running.
nonisolated struct Notifications: Sendable {
    /// iOS keeps 64 at most. Three a day for three weeks stays below that.
    static let days = 21

    func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func isDeclined() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func replace(with reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for reminder in reminders.prefix(64) {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            var parts = reminder.day.components
            parts.hour = reminder.minutes / 60
            parts.minute = reminder.minutes % 60
            let when = DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}
