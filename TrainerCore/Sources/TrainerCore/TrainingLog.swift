import Foundation

/// A workout from Apple Health, reduced to what the plan needs.
public struct RecordedWorkout: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var activity: Activity
    public var day: Day
    public var seconds: Double
    public var km: Double?
    public var averagePulse: Double?
    public var peakPulse: Double?
    /// The planned session the watch started it from, when the watch knows.
    public var sessionID: String?

    public init(id: UUID, activity: Activity, day: Day, seconds: Double, km: Double? = nil, averagePulse: Double? = nil, peakPulse: Double? = nil, sessionID: String? = nil) {
        self.id = id
        self.activity = activity
        self.day = day
        self.seconds = seconds
        self.km = km
        self.averagePulse = averagePulse
        self.peakPulse = peakPulse
        self.sessionID = sessionID
    }

    /// Seconds per km.
    public var pace: Double? { km.flatMap { $0 > 0 ? seconds / $0 : nil } }
}

/// A session that's done, with what was planned at the time, so later changes to the plan don't rewrite it.
public struct Completion: Codable, Hashable, Sendable {
    public var day: Day
    public var activity: Activity
    public var title: String
    public var km: Double?
    public var minutes: Int
    public var aim: Int
    /// How hard it was, from 1 to 10.
    public var effort: Int?
    /// The workout in Apple Health that ticked it off.
    public var workoutID: UUID?
    /// The workout this app wrote to Apple Health.
    public var savedID: UUID?

    public init(_ session: Session, workoutID: UUID? = nil) {
        day = session.day
        activity = session.activity
        title = session.title
        km = session.km
        minutes = session.minutes
        aim = session.guide.effort
        self.workoutID = workoutID
    }

    /// Above 0 was harder than intended.
    public var gap: Int? { effort.map { $0 - aim } }
}

/// Everything that happened since the plan started.
public struct TrainingLog: Codable, Hashable, Sendable {
    public var feelings: [Int: Feeling] = [:]
    public var easierWeeks: Set<Int> = []
    public var completions: [String: Completion] = [:]
    /// Finished sets, as "session/exercise/set".
    public var sets: Set<String> = []
    public var workouts: [UUID: RecordedWorkout] = [:]
    /// Workouts that must not tick a session off again, because the person unticked it.
    public var ignored: Set<UUID> = []
    /// Runs the person sent to the watch one by one.
    public var sent: Set<String> = []
    /// Answers to the weekly review's suggestion, by week.
    public var answers: [Int: Bool] = [:]
    /// Which session each run on the watch belongs to.
    public var watchRuns: [UUID: String] = [:]
    /// Sessions brought forward, by their id.
    public var moves: [String: Move] = [:]
    /// Where the plan went on from what was really run, by the first week that changed.
    public var rebuilds: [Int: Rebuild] = [:]
    public init() {}

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        feelings = try box.decode([Int: Feeling].self, forKey: .feelings)
        easierWeeks = try box.decode(Set<Int>.self, forKey: .easierWeeks)
        completions = try box.decode([String: Completion].self, forKey: .completions)
        sets = try box.decode(Set<String>.self, forKey: .sets)
        workouts = try box.decode([UUID: RecordedWorkout].self, forKey: .workouts)
        ignored = try box.decode(Set<UUID>.self, forKey: .ignored)
        sent = try box.decode(Set<String>.self, forKey: .sent)
        answers = try box.decode([Int: Bool].self, forKey: .answers)
        watchRuns = try box.decode([UUID: String].self, forKey: .watchRuns)
        // Files from before sessions could be brought forward don't have it.
        moves = try box.decodeIfPresent([String: Move].self, forKey: .moves) ?? [:]
        // Nor do files from before the plan could be rebuilt.
        rebuilds = try box.decodeIfPresent([Int: Rebuild].self, forKey: .rebuilds) ?? [:]
    }

    public func feeling(on day: Day) -> Feeling { feelings[day.number] ?? .good }

    /// The longest run between two days, in km. A run ticked off by hand counts as planned.
    func longestKm(from: Day, through: Day) -> Double {
        let recorded = workouts.values.filter { $0.activity == .run && $0.day >= from && $0.day <= through }.compactMap(\.km)
        let byHand = completions.values.filter { $0.activity == .run && $0.workoutID.flatMap { workouts[$0] } == nil && $0.day >= from && $0.day <= through }.compactMap(\.km)
        return (recorded + byHand).max() ?? 0
    }

    /// What was run between two days, counting recorded runs once. A finished run whose recording isn't here counts as planned.
    public func km(from: Day, through: Day) -> Double {
        let recorded = workouts.values.filter { $0.activity == .run && $0.day >= from && $0.day <= through }
        let byHand = completions.values.filter { $0.activity == .run && $0.workoutID.flatMap { workouts[$0] } == nil && $0.day >= from && $0.day <= through }
        return recorded.reduce(0) { $0 + ($1.km ?? 0) } + byHand.reduce(0) { $0 + ($1.km ?? 0) }
    }
}

/// Where someone's running stands before the plan, from their recorded runs.
public struct Baseline: Sendable, Equatable {
    public let weeklyKm: Double
    public let longestKm: Double
    public let best: Effort?

    /// - Parameter workouts: the last eight weeks.
    public init?(_ workouts: [RecordedWorkout], today: Day) {
        let runs = workouts.filter { $0.activity == .run && $0.day > today - 56 && $0.day <= today && ($0.km ?? 0) > 0 }
        guard let first = runs.map(\.day).min() else { return nil }
        // Someone who started three weeks ago is averaged over three weeks.
        let weeks = max(1, (Double(today - first + 1) / 7).rounded(.up))
        weeklyKm = runs.reduce(0) { $0 + ($1.km ?? 0) } / min(8, weeks)
        longestKm = runs.compactMap(\.km).max() ?? 0
        best = runs.compactMap(Trainer.effort).min { $0.time(over: 10) < $1.time(over: 10) }
    }
}
