import Foundation

public enum RaceDistance: String, Codable, CaseIterable, Sendable {
    case half, full
    public var km: Double { self == .full ? 42.195 : 21.0975 }
    public var name: String { self == .full ? "Marathon" : "Half marathon" }
}

public enum PlanKind: String, Codable, CaseIterable, Sendable {
    case runWalk, finish, allRound, time

    public var name: String {
        switch self {
        case .runWalk: "Run-walk"
        case .finish: "Finish strong"
        case .allRound: "All-round"
        case .time: "Chase a time"
        }
    }
    public var summary: String {
        switch self {
        case .runWalk: "Starts with walk breaks and grows into running without them. Kind to joints and new runners."
        case .finish: "Three runs that all count, with room left for strength and life."
        case .allRound: "Four runs plus a proper strength and yoga routine."
        case .time: "Five runs with two harder ones. For runners already used to the load."
        }
    }
    public var runsPerWeek: Int {
        switch self {
        case .runWalk, .finish: 3
        case .allRound: 4
        case .time: 5
        }
    }
    /// The highest weekly distance the plan builds to, in km.
    public func ceiling(_ distance: RaceDistance) -> Double {
        switch (self, distance) {
        case (.runWalk, .full): 44
        case (.runWalk, .half): 28
        case (.finish, .full): 50
        case (.finish, .half): 32
        case (.allRound, .full): 64
        case (.allRound, .half): 44
        case (.time, .full): 80
        case (.time, .half): 56
        }
    }
    /// Below this weekly distance the plan's first week would be a jump.
    public var suggestedMinimum: Double {
        switch self {
        case .runWalk: 0
        case .finish: 15
        case .allRound: 25
        case .time: 40
        }
    }
}

public enum LengthUnit: String, Codable, CaseIterable, Sendable { case km, mi }

/// How often someone wants to do each kind of training besides running.
public struct Mix: Codable, Hashable, Sendable {
    public var strength: Int
    public var core: Int
    public var yoga: Int
    public static let limits = Mix(strength: 3, core: 5, yoga: 7)

    public init(strength: Int = 2, core: Int = 1, yoga: Int = 2) {
        self.strength = strength
        self.core = core
        self.yoga = yoga
    }
}

/// A value that holds from a day on. Earlier days keep what applied then.
public struct Dated<Value: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    public var from: Day
    public var value: Value
    public init(from: Day, value: Value) {
        self.from = from
        self.value = value
    }
}

extension Array {
    func value<Value>(on day: Day) -> Value? where Element == Dated<Value> {
        last { $0.from <= day }?.value ?? first?.value
    }

    mutating func set<Value>(_ value: Value, from day: Day) where Element == Dated<Value> {
        removeAll { $0.from >= day }
        append(Dated(from: day, value: value))
    }
}

/// How fast someone says they are, and what they want to race at. Both are in seconds per km.
public struct PaceChoice: Codable, Hashable, Sendable {
    public var easy: Double
    public var target: Double
    /// Beginners have no finish estimate, until their runs say how fast they are.
    public var isBeginner = false

    public init(easy: Double, target: Double, isBeginner: Bool = false) {
        self.easy = easy
        self.target = target
        self.isBeginner = isBeginner
    }

    /// An easy pace with the target that is realistic for it.
    public init(easy: Double, for distance: RaceDistance) {
        self.init(easy: easy, target: Pace(Fitness(easy: easy, for: distance), for: distance).goal)
    }

    /// What the easy pace says about the finish today.
    public func estimate(for distance: RaceDistance) -> Pace { Pace(Fitness(easy: easy, for: distance), for: distance) }

    /// Whether the target is faster than even the ambitious end of the estimate.
    public func isTooFast(for distance: RaceDistance) -> Bool {
        !isBeginner && target * distance.km < estimate(for: distance).finish[0] - 1
    }

    /// The paces training starts with, or `nil` for a beginner.
    public func pace(for distance: RaceDistance) -> Pace? { fitness(for: distance).map { Pace($0, for: distance) } }

    /// What training starts from. It never follows a target that is too fast, because every run would be too hard.
    func fitness(for distance: RaceDistance) -> Fitness? {
        if isBeginner { return nil }
        return isTooFast(for: distance) ? Fitness(easy: easy, for: distance) : Fitness(goal: target, for: distance)
    }
}

public struct ReminderSettings: Codable, Hashable, Sendable {
    public var daily = true
    public var evening = true
    /// Minutes after midnight.
    public var morning = 7 * 60
    public static let eveningTime = 19 * 60 + 30
    public init() {}
}

/// Everything the person chose. A plan is worked out from this and `TrainingLog`, and never stored.
public struct PlanSettings: Codable, Hashable, Sendable {
    public var name = ""
    public var distance = RaceDistance.full
    public var raceDay: Day
    public var plan = PlanKind.allRound
    public var unit = LengthUnit.km
    public var weeklyKm = 25.0
    /// Monday is 0.
    public var longRunDay = 6
    /// The day the plan starts, which is the day it was made. It can be in the middle of a week.
    public private(set) var firstDay: Day
    public private(set) var mixes: [Dated<Mix>]
    public private(set) var paces: [Dated<PaceChoice>]
    public var reminders = ReminderSettings()
    public var sendRunsToWatch = false

    public init(raceDay: Day, today: Day) {
        self.raceDay = raceDay
        firstDay = today
        mixes = [Dated(from: today, value: Mix())]
        paces = [Dated(from: today, value: PaceChoice(easy: 450, target: 410))]
    }

    /// Moves the start of a plan that hasn't been started yet.
    public mutating func restart(today: Day) {
        let mix = latestMix, pace = latestPace
        firstDay = today
        mixes = [Dated(from: today, value: mix)]
        paces = [Dated(from: today, value: pace)]
    }

    public var latestMix: Mix { mixes.last?.value ?? Mix() }
    public var latestPace: PaceChoice { paces.last?.value ?? PaceChoice(easy: 450, target: 410) }
    public func mix(on day: Day) -> Mix { mixes.value(on: day) ?? Mix() }

    /// The plan to recommend. Whoever runs a steady pace already doesn't need planned walk breaks, also on few km a week.
    public var suggestedPlan: PlanKind {
        if weeklyKm >= PlanKind.allRound.suggestedMinimum { return .allRound }
        let isRunner = !latestPace.isBeginner && latestPace.easy < 450
        return weeklyKm >= PlanKind.finish.suggestedMinimum || isRunner ? .finish : .runWalk
    }

    /// `day` is where the change starts. Without one it replaces the choice for the whole plan.
    public mutating func setMix(_ mix: Mix, from day: Day?) {
        if let day, day > mixes[0].from { mixes.set(mix, from: day) } else { mixes = [Dated(from: firstDay, value: mix)] }
    }

    public mutating func setPace(_ pace: PaceChoice, from day: Day?) {
        if let day, day > paces[0].from { paces.set(pace, from: day) } else { paces = [Dated(from: firstDay, value: pace)] }
    }
}

// MARK: Reading older files

extension PlanSettings {
    private enum CodingKeys: String, CodingKey {
        case name, distance, raceDay, plan, unit, weeklyKm, longRunDay, firstDay, mixes, paces, reminders, sendRunsToWatch
    }

    /// Before there was a target pace, the paces came from a race or a hard effort.
    private struct Effort: Codable, Hashable, Sendable {
        var reference: String
        var seconds: Double
        var fitness: Fitness { Fitness(running: seconds, km: ["5K": 5, "Half": 21.0975][reference] ?? 10) }
    }
    private enum OldKeys: String, CodingKey { case efforts, firstMonday }

    /// Plans used to start on a Monday, and only 20 weeks before a marathon or 14 before a half. The log refers to
    /// their weeks by number, so they keep that start.
    private static func oldStart(_ firstMonday: Day, race: Day, _ distance: RaceDistance) -> Day {
        max(firstMonday, race.monday - (distance == .full ? 19 : 13) * 7)
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        name = try box.decode(String.self, forKey: .name)
        distance = try box.decode(RaceDistance.self, forKey: .distance)
        raceDay = try box.decode(Day.self, forKey: .raceDay)
        plan = try box.decode(PlanKind.self, forKey: .plan)
        unit = try box.decode(LengthUnit.self, forKey: .unit)
        weeklyKm = try box.decode(Double.self, forKey: .weeklyKm)
        longRunDay = try box.decode(Int.self, forKey: .longRunDay)
        let old = try decoder.container(keyedBy: OldKeys.self)
        firstDay = try box.decodeIfPresent(Day.self, forKey: .firstDay)
            ?? Self.oldStart(old.decode(Day.self, forKey: .firstMonday), race: raceDay, distance)
        mixes = try box.decode([Dated<Mix>].self, forKey: .mixes)
        reminders = try box.decode(ReminderSettings.self, forKey: .reminders)
        sendRunsToWatch = try box.decode(Bool.self, forKey: .sendRunsToWatch)
        if let paces = try box.decodeIfPresent([Dated<PaceChoice>].self, forKey: .paces), !paces.isEmpty {
            self.paces = paces
        } else {
            let distance = distance
            paces = try old.decode([Dated<Effort>].self, forKey: .efforts).map { effort in
                let pace = Pace(effort.value.fitness, for: distance)
                return Dated(from: effort.from, value: PaceChoice(easy: pace.easyAverage, target: pace.goal))
            }
        }
    }
}
