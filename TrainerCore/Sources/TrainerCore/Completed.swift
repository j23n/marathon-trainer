import Foundation

/// A finished session in the list of all of them.
public struct CompletedSession: Hashable, Sendable, Identifiable {
    public let id: String
    public let completion: Completion
    public let badge: Badge
    /// `nil` when it was ticked off by hand, or when its recording isn't here.
    public let workout: RecordedWorkout?

    /// A run without a recording counts as planned.
    public var km: Double {
        guard completion.activity == .run else { return 0 }
        return (workout == nil ? completion.km : workout?.km) ?? 0
    }

    /// "6.1 km · 34:10 · 429 kcal · 32 m", as far as the workout has them.
    public func text(_ format: Formatter) -> String {
        guard let workout else { return completion.workoutID == nil ? "Ticked off by hand" : "Recorded in Apple Health" }
        return workout.figures(format).filter { [.distance, .time, .calories, .elevation].contains($0.kind) }
            // A line breaks between two numbers, never between a number and its unit.
            .map { $0.value.replacingOccurrences(of: " ", with: "\u{A0}") }.joined(separator: " · ")
    }
}

/// The finished sessions of one week of the plan, newest first.
public struct CompletedWeek: Hashable, Sendable, Identifiable {
    public let week: Int
    public let sessions: [CompletedSession]
    public var id: Int { week }
    public var km: Double { sessions.reduce(0) { $0 + $1.km } }
}

extension Trainer {
    /// Every finished session of the plan by week, newest first. Workouts that belong to no session aren't in it.
    public var completedWeeks: [CompletedWeek] {
        let place = { (activity: Activity) in Activity.allCases.firstIndex(of: activity) ?? 0 }
        let sessions = log.completions.map { id, done in
            CompletedSession(id: id, completion: done, badge: badge(of: id, done), workout: done.workoutID.flatMap { log.workouts[$0] })
        }
        .sorted { ($0.completion.day, place($0.completion.activity), $0.id) > ($1.completion.day, place($1.completion.activity), $1.id) }
        // A session brought forward to before the start belongs to the first week.
        return Dictionary(grouping: sessions) { min(max(plan.week(of: $0.completion.day), 0), plan.weekCount - 1) }
            .map { CompletedWeek(week: $0.key, sessions: $0.value) }
            .sorted { $0.week > $1.week }
    }

    private func badge(of id: String, _ done: Completion) -> Badge {
        if let badge = done.badge { return badge }
        if let planned = plan.session(id: id), planned.activity == done.activity { return planned.badge }
        return switch done.activity {
        case .run: .easy
        case .strength: .strength
        case .core: .core
        case .yoga: .yoga
        }
    }
}
