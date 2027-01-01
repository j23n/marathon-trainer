import Foundation

public enum Activity: String, Codable, CaseIterable, Sendable {
    case run, strength, core, yoga
    public var name: String {
        switch self {
        case .run: "Run"
        case .strength: "Strength"
        case .core: "Core"
        case .yoga: "Yoga"
        }
    }
}

/// The place a session has in its week. Its raw value is part of the session's id, so never change one.
public enum Role: String, Codable, Sendable {
    case long = "l", quality = "q", goalPace = "g", easy = "e", recovery = "r"
    case strength = "s", core = "c", yoga = "y"
    /// No longer planned, but older logs can hold one.
    case gentle = "p"

    public var short: String {
        switch self {
        case .long: "Long"
        case .quality: "Hard"
        case .goalPace: "Steady"
        case .easy, .recovery: "Easy"
        case .strength: "Lift"
        case .core: "Core"
        case .yoga, .gentle: "Yoga"
        }
    }
    public var activity: Activity {
        switch self {
        case .strength: .strength
        case .core: .core
        case .yoga, .gentle: .yoga
        default: .run
        }
    }
    /// The runs that need fresh legs.
    public var isKey: Bool { self == .long || self == .quality || self == .goalPace }
}

/// The picture that stands for a kind of session. The log keeps its raw value, so never change one.
public enum Badge: String, Codable, CaseIterable, Sendable {
    case intervals, hills, threshold, goal, easy, long, race, strength, core, yoga, rest
}

/// A session, or a rest day, in one line of a list.
public struct Line: Hashable, Sendable {
    public var badge: Badge
    public var text: String
    public static let rest = Line(badge: .rest, text: "Rest")

    public init(badge: Badge, text: String) {
        self.badge = badge
        self.text = text
    }
}

public struct Step: Hashable, Sendable {
    public var name: String
    public var detail: String
    init(_ name: String, _ detail: String) {
        self.name = name
        self.detail = detail
    }
}

/// How hard a run should feel, from 1 to 10.
public struct Guide: Hashable, Sendable {
    public var effort: Int
    public var feeling: String

    static let easy = Guide(effort: 3, feeling: "You can speak in full sentences the whole way.")
    static let long = Guide(effort: 4, feeling: "Comfortable at the start, steady work by the end.")
    static let hard = Guide(effort: 8, feeling: "Hard, but your last repeat looks like your first.")
    static let goal = Guide(effort: 6, feeling: "Controlled. You could say a short sentence.")
    static let race = Guide(effort: 9, feeling: "Easy at first, honest work by the end.")
}

/// A run in steps a watch can follow.
public struct WatchWorkout: Hashable, Sendable {
    public enum Goal: Hashable, Sendable { case km(Double), seconds(Double) }
    public struct Part: Hashable, Sendable {
        public var name: String
        public var goal: Goal
        /// The heart rate zone to stay in. The Watch knows the person's own.
        public var zone: Zone?
        /// Seconds per km. Only the race has it.
        public var pace: ClosedRange<Double>?
        public var isRecovery = false
    }
    public struct Block: Hashable, Sendable {
        public var times: Int
        public var parts: [Part]
    }
    public var warmup: Part?
    public var blocks: [Block]
    public var cooldown: Part?

    /// The distance of all steps that have one.
    public var km: Double {
        func km(_ part: Part?) -> Double { if case let .km(value) = part?.goal { value } else { 0 } }
        return km(warmup) + km(cooldown) + blocks.reduce(0) { $0 + Double($1.times) * $1.parts.reduce(0) { $0 + km($1) } }
    }
}

/// One stretch of a run's shape: how long it is next to the others, and how hard from 0 to 1.
public struct Stretch: Hashable, Sendable {
    public var length: Double
    public var level: Double
    init(_ length: Double, _ level: Double) {
        self.length = length
        self.level = level
    }
}

public struct Session: Identifiable, Hashable, Sendable {
    public let id: String
    /// The day it's on, which is another than `plannedDay` once it has moved.
    public internal(set) var day: Day
    /// The day the plan has it on, which its id stands for.
    public let plannedDay: Day
    public let role: Role
    public var activity: Activity
    public var title: String
    public var badge: Badge
    /// Strength, core and yoga are only names. What the person does then is up to them, so the rest is for runs.
    public var km: Double?
    public var minutes: Int?
    /// The zone most of a run is in. `nil` for the race and for repeats that are over before the heart catches up.
    public var zone: Zone?
    public var target: String?
    public var goal: String?
    public var steps: [Step] = []
    public var shape: [Stretch] = []
    public var guide: Guide?
    public var isRace = false
    public var watch: WatchWorkout?

    /// "Planned for Tuesday", once it has moved
    public var movedText: String? {
        day == plannedDay ? nil : "Planned for " + plannedDay.text(abs(day - plannedDay) > 6 ? .full : .weekday)
    }

    /// "Hills, 6 km", or just "Core"
    public func text(_ format: Formatter) -> String { title + (km.map { ", " + format.distance($0) } ?? "") }
    public func line(_ format: Formatter) -> Line { Line(badge: badge, text: text(format)) }
    /// "6 km, about 40 min"
    public func summary(_ format: Formatter) -> String? {
        guard let km else { return nil }
        return format.distance(km) + (minutes.map { ", about " + Formatter.duration($0) } ?? "")
    }
}

/// What the person told the trainer about a day.
public enum Feeling: String, Codable, Sendable {
    case good, tired, ache, pain, short
}
