import Foundation

/// One notification.
public struct Reminder: Hashable, Sendable, Identifiable {
    public let id: String
    public let day: Day
    /// Minutes after midnight.
    public let minutes: Int
    public let title: String
    public let body: String
}

extension Trainer {
    /// The reminders for the coming days. They're planned ahead, so they work without a server.
    /// - Parameter minutes: the time now, so that nothing lands in the past.
    public func reminders(days: Int, minutes now: Int) -> [Reminder] {
        let choice = settings.reminders
        return (0 ..< days).flatMap { offset -> [Reminder] in
            let day = today + offset
            var made: [Reminder] = []
            if day >= plan.start || !sessions(on: day).isEmpty, day <= plan.raceDay {
                let open = sessions(on: day).filter { !isDone($0) }
                if choice.daily, !isDone(day) { made.append(morning(day, open)) }
                if choice.evening, let first = open.first, !first.isRace {
                    made.append(Reminder(id: "evening-\(day.number)", day: day, minutes: ReminderSettings.eveningTime,
                                         title: open.count == 1 ? "\(first.title) is still open, \(first.size(format))" : "Still open: " + Formatter.list(open.map(\.title)),
                                         body: "If today is full, skip it. The week still works."))
                }
            }
            if choice.beforeLongRun, let long = sessions(on: day + 1).first(where: { $0.role == .long && !isDone($0) }) {
                let sent = settings.sendRunsToWatch || log.sent.contains(long.id)
                made.append(Reminder(id: "before-\(day.number)", day: day, minutes: ReminderSettings.longRunTime,
                                     title: long.isRace ? "Race day tomorrow" : "Long run tomorrow, \(long.size(format))",
                                     body: "Eat a proper dinner and charge your Watch." + (sent ? " The run is already on it." : "")))
            }
            return made.filter { $0.day > today || $0.minutes > now }
        }
    }

    /// What the morning reminder says on a day.
    public func morning(_ day: Day) -> Reminder { morning(day, sessions(on: day).filter { !isDone($0) }) }

    private func morning(_ day: Day, _ sessions: [Session]) -> Reminder {
        let reason = settings.reminders.withReason
        var title = "Rest day", body = reason ? "Your body adapts to this week’s training while you recover." : "Nothing planned today."
        if let first = sessions.first {
            title = first.title + ", " + first.summary(format)
            var parts: [String] = []
            if reason { parts.append(first.why.split(separator: ". ").first.map { $0.hasSuffix(".") ? String($0) : $0 + "." } ?? "") }
            let others = sessions.dropFirst().map { "\($0.title), \($0.size(format))" }
            if !others.isEmpty { parts.append("Then " + Formatter.list(others) + ".") }
            if reason, !first.isRace { parts.append("Tell me if you are tired or sore and I will adjust it.") }
            if parts.isEmpty { parts.append(first.target ?? "Open the app to see the session.") }
            body = parts.joined(separator: " ")
        }
        return Reminder(id: "morning-\(day.number)", day: day, minutes: settings.reminders.morning, title: title, body: body)
    }
}
