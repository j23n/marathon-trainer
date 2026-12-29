import Foundation

/// One notification.
public struct Reminder: Hashable, Sendable, Identifiable {
    /// What a notification is about, which decides what the person can answer.
    public enum Kind: String, Sendable { case morning, evening, review }

    public let id: String
    public let kind: Kind
    public let day: Day
    /// Minutes after midnight.
    public let minutes: Int
    public let title: String
    public let body: String
    /// Whether there's training left that day to answer about.
    public let canAnswer: Bool
}

extension Trainer {
    /// The reminders for the coming days. They're planned ahead, so they work without a server.
    /// - Parameter minutes: the time now, so that nothing lands in the past.
    public func reminders(days: Int, minutes now: Int) -> [Reminder] {
        let choice = settings.reminders
        var made = (0 ..< days).flatMap { offset -> [Reminder] in
            let day = today + offset
            guard day >= plan.start || !sessions(on: day).isEmpty, day <= plan.raceDay else { return [] }
            let open = sessions(on: day).filter { !isDone($0) }
            var made: [Reminder] = []
            if choice.daily, !isDone(day) { made.append(morning(day, open)) }
            if choice.evening, let first = open.first, !first.isRace { made.append(evening(day, open)) }
            return made
        }
        if choice.daily, let review = nextReview(minutes: now), review.day < today + days { made.append(review) }
        return made.filter { $0.day > today || $0.minutes > now }
    }

    /// What the morning reminder says on a day.
    public func morning(_ day: Day) -> Reminder { morning(day, sessions(on: day).filter { !isDone($0) }) }

    private func morning(_ day: Day, _ sessions: [Session]) -> Reminder {
        var title = "Rest day", body = "Nothing planned today."
        if let first = sessions.first {
            let others = sessions.dropFirst().map(\.title)
            title = first.text(format)
            body = others.isEmpty ? first.target ?? "That is all for today." : "Then " + Formatter.list(others) + "."
            if first.isRace {
                title = "Today is your day" + (settings.name.isEmpty ? "" : ", " + settings.name)
                body = "You have done the work. Start slowly and enjoy it."
            }
        }
        return Reminder(id: "morning-\(day.number)", kind: .morning, day: day, minutes: settings.reminders.morning, title: title, body: body,
                        canAnswer: sessions.first.map { !$0.isRace } ?? false)
    }

    private func evening(_ day: Day, _ open: [Session]) -> Reminder {
        Reminder(id: "evening-\(day.number)", kind: .evening, day: day, minutes: ReminderSettings.eveningTime,
                 title: open.count == 1 ? open[0].title + " is still open" : "Still open: " + Formatter.list(open.map(\.title)),
                 body: "Skip it if today is full.", canAnswer: true)
    }

    /// Next Monday's look back. Only the next one, because what it says isn't known any earlier.
    private func nextReview(minutes now: Int) -> Reminder? {
        let time = settings.reminders.morning
        let monday = today.weekday == 0 && time > now ? today : today.monday + 7
        let week = plan.week(of: monday) - 1
        guard week >= 0, week < plan.weekCount - 1 else { return nil }
        let then = Trainer(settings, log: log, today: monday)
        let ran = format.number(then.doneKm(week)), planned = format.distance(then.plannedKm(week), whole: true)
        var body = "See how it went."
        if let pace = then.pace.map({ format.pace($0.goal) }) {
            body = switch then.targetMove(after: week) {
            case nil: "Your target stays at \(pace)."
            case let move? where move.from == nil: "Your finish estimate is ready. Your target is \(pace)."
            default: "Your target moved to \(pace)."
            }
        }
        return Reminder(id: "review-\(monday.number)", kind: .review, day: monday, minutes: time, title: "Week \(week + 1): \(ran) of \(planned)", body: body, canAnswer: false)
    }

    /// What to say when a run arrived from the Watch while the app was closed. It asks for a rating when there is none.
    public func finished(_ completion: Completion) -> (title: String, body: String) {
        let km = completion.workoutID.flatMap { log.workouts[$0]?.km } ?? completion.km
        let title = (km.map { format.distance($0) } ?? completion.title) + " done"
        guard let effort = log.effort(of: completion) else { return (title, "How hard was it? Tap to tell me.") }
        guard let gap = log.gap(of: completion) else { return (title, "Effort \(effort) of 10.") }
        return (title, "Effort \(effort) of 10" + (gap >= 2 ? ", harder than I intended." : gap <= -2 ? ". You had more in reserve." : ", right where it should be."))
    }
}
