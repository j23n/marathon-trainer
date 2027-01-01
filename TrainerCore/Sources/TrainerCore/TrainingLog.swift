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
    /// Active energy, in kcal.
    public var calories: Double?
    /// Meters climbed.
    public var elevation: Double?
    /// How hard it was, from 1 to 10, as rated on the Watch or in Apple's Fitness app.
    public var effort: Int?
    /// The planned session the watch started it from, when the watch knows.
    public var sessionID: String?
    /// The parts of a run that show which pace goes with which heart rate. `nil` until they were looked for.
    public var steady: [SteadyPart]?

    public init(id: UUID, activity: Activity, day: Day, seconds: Double, km: Double? = nil, averagePulse: Double? = nil, peakPulse: Double? = nil, calories: Double? = nil, elevation: Double? = nil, effort: Int? = nil, sessionID: String? = nil, steady: [SteadyPart]? = nil) {
        self.id = id
        self.activity = activity
        self.day = day
        self.seconds = seconds
        self.km = km
        self.averagePulse = averagePulse
        self.peakPulse = peakPulse
        self.calories = calories
        self.elevation = elevation
        self.effort = effort
        self.sessionID = sessionID
        self.steady = steady
    }

    /// Seconds per km.
    public var pace: Double? { km.flatMap { $0 > 0 ? seconds / $0 : nil } }

    /// With the numbers it had before in place of those that are missing now.
    func filled(from old: RecordedWorkout?) -> RecordedWorkout {
        guard let old else { return self }
        var made = self
        made.km = km ?? old.km
        made.averagePulse = averagePulse ?? old.averagePulse
        made.peakPulse = peakPulse ?? old.peakPulse
        made.calories = calories ?? old.calories
        made.elevation = elevation ?? old.elevation
        made.steady = steady ?? old.steady
        return made
    }
}

/// A session that's done, with what was planned at the time, so later changes to the plan don't rewrite it.
public struct Completion: Codable, Hashable, Sendable {
    public var day: Day
    public var activity: Activity
    public var title: String
    public var km: Double?
    /// Runs only, and how hard the plan wanted them.
    public var minutes: Int?
    public var aim: Int?
    /// How hard the person said it was, from 1 to 10. A rating in Apple Health stays with its workout.
    public var effort: Int?
    /// The workout in Apple Health that ticked it off.
    public var workoutID: UUID?
    /// `nil` in files from before it was kept.
    public var badge: Badge?

    public init(_ session: Session, workoutID: UUID? = nil) {
        day = session.day
        activity = session.activity
        title = session.title
        km = session.km
        minutes = session.minutes
        aim = session.guide?.effort
        self.workoutID = workoutID
        badge = session.badge
    }
}

/// Everything that happened since the plan started.
public struct TrainingLog: Codable, Hashable, Sendable {
    public var feelings: [Int: Feeling] = [:]
    public var easierWeeks: Set<Int> = []
    public var completions: [String: Completion] = [:]
    public var workouts: [UUID: RecordedWorkout] = [:]
    /// Workouts that must not tick a session off again, because the person unticked it.
    public var ignored: Set<UUID> = []
    /// Runs the person sent to the watch one by one.
    public var sent: Set<String> = []
    /// Answers to the weekly review's suggestion, by week.
    public var answers: [Int: Bool] = [:]
    /// Which session each run on the watch belongs to.
    public var watchRuns: [UUID: String] = [:]
    /// Sessions done on another day than planned, by their id.
    public var moves: [String: Move] = [:]
    /// Where the plan went on from what was really run, by the first week that changed.
    public var rebuilds: [Int: Rebuild] = [:]
    /// Weeks whose Monday would have moved the target pace, but the person kept the old one.
    public var keptPaces: Set<Int> = []
    /// The heart rate zones in Apple Health when it was last read.
    public var zones: HeartZones?
    public init() {}

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        feelings = try box.decode([Int: Feeling].self, forKey: .feelings)
        easierWeeks = try box.decode(Set<Int>.self, forKey: .easierWeeks)
        completions = try box.decode([String: Completion].self, forKey: .completions)
        workouts = try box.decode([UUID: RecordedWorkout].self, forKey: .workouts)
        ignored = try box.decode(Set<UUID>.self, forKey: .ignored)
        sent = try box.decode(Set<String>.self, forKey: .sent)
        answers = try box.decode([Int: Bool].self, forKey: .answers)
        watchRuns = try box.decode([UUID: String].self, forKey: .watchRuns)
        // Files from before sessions could be brought forward don't have it.
        moves = try box.decodeIfPresent([String: Move].self, forKey: .moves) ?? [:]
        // Nor do files from before the plan could be rebuilt.
        rebuilds = try box.decodeIfPresent([Int: Rebuild].self, forKey: .rebuilds) ?? [:]
        // Nor do files from before the target pace moved by itself.
        keptPaces = try box.decodeIfPresent(Set<Int>.self, forKey: .keptPaces) ?? []
        // Nor do files from before the training went by heart rate.
        zones = try box.decodeIfPresent(HeartZones.self, forKey: .zones)
    }

    /// How hard a session was, from Apple Health or else from the person.
    public func effort(of completion: Completion) -> Int? {
        completion.workoutID.flatMap { workouts[$0]?.effort } ?? completion.effort
    }

    /// Above 0 was harder than intended.
    public func gap(of completion: Completion) -> Int? {
        guard completion.activity == .run, let aim = completion.aim else { return nil }
        return effort(of: completion).map { $0 - aim }
    }

    /// Puts what Apple Health has now in place of the workouts.
    ///
    /// People can choose to share only the last 30 days with an app. So workouts from before the first one found stay,
    /// and so do the numbers a workout had before.
    public mutating func replaceWorkouts(with found: [RecordedWorkout]) {
        guard let first = found.map(\.day).min() else { return }
        let old = workouts
        workouts = old.filter { $0.value.day < first }
        for workout in found { workouts[workout.id] = workout.filled(from: old[workout.id]) }
    }

    public func feeling(on day: Day) -> Feeling { feelings[day.number] ?? .good }

    func runs(from: Day, before end: Day) -> [RecordedWorkout] {
        workouts.values.filter { $0.activity == .run && $0.day >= from && $0.day < end }
    }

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
    /// The distance of each of the last eight weeks, oldest first.
    public let weeks: [Double]
    /// Seconds per km of a typical run, or `nil` when no run was long enough to tell.
    private let usualPace: Double?
    /// What the heart rates of the runs say. `nil` without zones or without steady running in them.
    private let fitness: Fitness?

    /// - Parameter workouts: the last eight weeks.
    public init?(_ workouts: [RecordedWorkout], zones: HeartZones? = nil, today: Day) {
        let runs = workouts.filter { $0.activity == .run && $0.day > today - 56 && $0.day <= today && ($0.km ?? 0) > 0 }
        guard let first = runs.map(\.day).min() else { return nil }
        // Someone who started three weeks ago is averaged over three weeks.
        let count = max(1, (Double(today - first + 1) / 7).rounded(.up))
        weeklyKm = runs.reduce(0) { $0 + ($1.km ?? 0) } / min(8, count)
        longestKm = runs.compactMap(\.km).max() ?? 0
        var weeks = [Double](repeating: 0, count: 8)
        for run in runs { weeks[7 - (today - run.day) / 7] += run.km ?? 0 }
        self.weeks = weeks
        // Many people run their easy runs too fast. Their heart rate shows what easy is.
        fitness = zones.flatMap { ZoneCalibration(runs, zones: $0).fitness(for: .full) }
        // Without it, most runs are easy ones, so the one in the middle is too.
        let paces = runs.filter { ($0.km ?? 0) >= 2 }.compactMap(\.pace).sorted()
        usualPace = paces.isEmpty ? nil : paces[paces.count / 2]
    }

    /// Seconds per km of an easy run, or `nil` when no run was long enough to tell.
    public func easyPace(for distance: RaceDistance) -> Double? {
        fitness.map { Pace($0, for: distance).easyAverage } ?? usualPace
    }
}
