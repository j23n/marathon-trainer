import Foundation
import TrainerCore
import UserNotifications

/// Hands the reminders to iOS, which delivers them without the app running, and knows what can be answered on them.
nonisolated struct Notifications: Sendable {
    /// iOS keeps 64 at most. Two a day and a review for three weeks stay below that.
    static let days = 21

    /// What a notification is about. It's written into the notification's id, so that it's known when someone taps it.
    enum Subject: Hashable, Sendable {
        case morning(Day), evening(Day), review(Day)
        /// A run that was just recorded, by its session's id.
        case finished(String, Day)
        case howBad(Day)
        case proposal(Feeling, Day)

        var id: String {
            switch self {
            case let .morning(day): "morning-\(day.number)"
            case let .evening(day): "evening-\(day.number)"
            case let .review(day): "review-\(day.number)"
            case let .finished(session, day): "finished-\(day.number)-\(session)"
            case let .howBad(day): "howBad-\(day.number)"
            case let .proposal(feeling, day): "proposal-\(day.number)-\(feeling.rawValue)"
            }
        }

        init?(id: String) {
            let parts = id.split(separator: "-", maxSplits: 2).map(String.init)
            guard parts.count >= 2, let day = Int(parts[1]).map(Day.init(number:)) else { return nil }
            switch (parts[0], parts.count > 2 ? parts[2] : nil) {
            case ("morning", _): self = .morning(day)
            case ("evening", _): self = .evening(day)
            case ("review", _): self = .review(day)
            case ("howBad", _): self = .howBad(day)
            case let ("finished", session?): self = .finished(session, day)
            case let ("proposal", feeling?):
                guard let feeling = Feeling(rawValue: feeling) else { return nil }
                self = .proposal(feeling, day)
            default: return nil
            }
        }
    }

    /// A button below a notification. Its raw value is the action's id.
    enum Answer: String, Sendable {
        case see, tired, ache, short, mild, severe, change, keep, done, skip

        var title: String {
            switch self {
            case .see: "See the session"
            case .tired: "I am tired"
            case .ache: "Ache or pain"
            case .short: "Short on time"
            case .mild: "Mild. I move normally"
            case .severe: "It changes how I walk or run"
            case .change: "Change today"
            case .keep: "Keep the plan"
            case .done: "Done"
            case .skip: "Skip it today"
            }
        }
    }

    /// A notification to send right away.
    struct Message: Hashable, Sendable {
        let subject: Subject
        let title: String
        let body: String
    }

    private static let answers: [String: [Answer]] = [
        "morning": [.see, .tired, .ache, .short],
        "evening": [.done, .skip],
        "howBad": [.mild, .severe],
        "proposal": [.change, .keep],
    ]

    /// Tells iOS which buttons there are. Call it on every launch.
    func register() {
        UNUserNotificationCenter.current().setNotificationCategories(Set(Self.answers.map { name, answers in
            UNNotificationCategory(identifier: name, actions: answers.map {
                UNNotificationAction(identifier: $0.rawValue, title: $0.title, options: $0 == .see ? .foreground : [])
            }, intentIdentifiers: [])
        }))
    }

    func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func isDeclined() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func replace(with reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for reminder in reminders.sorted(by: { ($0.day, $0.minutes) < ($1.day, $1.minutes) }).prefix(64) {
            var parts = reminder.day.components
            parts.hour = reminder.minutes / 60
            parts.minute = reminder.minutes % 60
            let when = DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute)
            let content = content(reminder.title, reminder.body, buttons: reminder.canAnswer ? reminder.kind.rawValue : "")
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    /// Sends a notification now. One about the same thing takes the earlier one's place.
    func send(_ message: Message) async {
        let id = message.subject.id
        let content = content(message.title, message.body, buttons: String(id.prefix { $0 != "-" }))
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    private func content(_ title: String, _ body: String, buttons: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = buttons
        return content
    }
}
