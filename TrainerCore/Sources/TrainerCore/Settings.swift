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
        case .runWalk: "Planned walk breaks from day one. Kind to joints and new runners."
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

public enum Reference: String, Codable, CaseIterable, Sendable {
    case fiveK = "5K", tenK = "10K", half = "Half"
    public var km: Double {
        switch self {
        case .fiveK: 5
        case .tenK: 10
        case .half: 21.0975
        }
    }
    /// How far one tap moves the time, in seconds.
    public var step: Double {
        switch self {
        case .fiveK: 15
        case .tenK: 30
        case .half: 60
        }
    }
}

public enum Injury: String, Codable, CaseIterable, Sendable {
    case none, calf, knee, hip
    public var name: String {
        switch self {
        case .none: "None"
        case .calf: "Calf, shin"
        case .knee: "Knee"
        case .hip: "Hip"
        }
    }
    var history: String { self == .calf ? "calf or shin" : rawValue }
}

public enum Kit: String, Codable, CaseIterable, Sendable { case home, gym }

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

/// A recent race or hard effort. All paces come from it.
public struct Effort: Codable, Hashable, Sendable {
    public var reference: Reference
    public var seconds: Double
    public init(_ reference: Reference, seconds: Double) {
        self.reference = reference
        self.seconds = seconds
    }
    public func time(over km: Double) -> Double { Pace.riegel(seconds, from: reference.km, to: km) }
    public func converted(to other: Reference) -> Effort {
        Effort(other, seconds: (time(over: other.km) / 30).rounded() * 30)
    }
}

public struct ReminderSettings: Codable, Hashable, Sendable {
    public var daily = true
    public var evening = true
    public var beforeLongRun = true
    public var withReason = true
    /// Minutes after midnight.
    public var morning = 7 * 60
    public static let eveningTime = 19 * 60 + 30
    public static let longRunTime = 20 * 60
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
    public var injury = Injury.none
    public var kit = Kit.home
    /// 5 is Saturday and 6 is Sunday.
    public var longRunDay = 6
    /// The first Monday the plan could start, fixed when the plan is made.
    public var firstMonday: Day
    public private(set) var mixes: [Dated<Mix>]
    public private(set) var efforts: [Dated<Effort>]
    public var reminders = ReminderSettings()
    public var sendRunsToWatch = false
    public var saveToHealth = true
    /// Carbs an hour on race day, in grams.
    public var carbs = 45
    /// 0 is ambitious, 1 realistic, 2 cautious.
    public var target = 1

    public init(raceDay: Day, today: Day) {
        self.raceDay = raceDay
        firstMonday = Self.nextMonday(today)
        mixes = [Dated(from: firstMonday, value: Mix())]
        efforts = [Dated(from: firstMonday, value: Effort(.tenK, seconds: 3600))]
    }

    public static func nextMonday(_ day: Day) -> Day { day.weekday == 0 ? day : day.monday + 7 }

    /// Moves the start of a plan that hasn't been started yet.
    public mutating func restart(today: Day) {
        let mix = latestMix, effort = latestEffort
        firstMonday = Self.nextMonday(today)
        mixes = [Dated(from: firstMonday, value: mix)]
        efforts = [Dated(from: firstMonday, value: effort)]
    }

    public var latestMix: Mix { mixes.last?.value ?? Mix() }
    public var latestEffort: Effort { efforts.last?.value ?? Effort(.tenK, seconds: 3600) }
    public func mix(on day: Day) -> Mix { mixes.value(on: day) ?? Mix() }
    public func effort(on day: Day) -> Effort { efforts.value(on: day) ?? latestEffort }

    /// `day` is where the change starts. Without one it replaces the choice for the whole plan.
    public mutating func setMix(_ mix: Mix, from day: Day?) {
        if let day, day > mixes[0].from { mixes.set(mix, from: day) } else { mixes = [Dated(from: firstMonday, value: mix)] }
    }

    public mutating func setEffort(_ effort: Effort, from day: Day?) {
        if let day, day > efforts[0].from { efforts.set(effort, from: day) } else { efforts = [Dated(from: firstMonday, value: effort)] }
    }
}
