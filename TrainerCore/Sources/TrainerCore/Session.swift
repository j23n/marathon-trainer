import Foundation

public enum Activity: String, Codable, CaseIterable, Sendable {
    case run, strength, core, yoga
    public var name: String {
        switch self {
        case .run: "Run"
        case .strength: "Strength"
        case .core: "Core"
        case .yoga: "Yoga and mobility"
        }
    }
}

/// The place a session has in its week. Its raw value is part of the session's id, so never change one.
public enum Role: String, Codable, Sendable {
    case long = "l", quality = "q", goalPace = "g", easy = "e", recovery = "r"
    case strength = "s", core = "c", yoga = "y", gentle = "p"

    public var short: String {
        switch self {
        case .long: "Long"
        case .quality: "Hard"
        case .goalPace: "Pace"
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

public struct Exercise: Hashable, Sendable {
    public var name: String
    public var cue: String
    public var sets: Int
    public var amount: String
}

public struct Step: Hashable, Sendable {
    public var name: String
    public var detail: String
    init(_ name: String, _ detail: String) {
        self.name = name
        self.detail = detail
    }
}

/// How hard a session should feel, and what to do when it goes badly.
public struct Guide: Hashable, Sendable {
    public var effort: Int
    public var feeling: String
    public var fallback: String

    static let easy = Guide(effort: 3, feeling: "You can speak in full sentences the whole way.", fallback: "If your breathing gets short, slow down or walk for a minute. Too slow is not a problem today.")
    static let long = Guide(effort: 4, feeling: "Comfortable at the start, steady work by the end.", fallback: "If your stride changes or something starts to hurt, cut it short. A shorter long run still counts.")
    static let hard = Guide(effort: 8, feeling: "Hard, but your last repeat looks like your first.", fallback: "If two repeats in a row fall apart, stop there and jog home. You have done the useful part.")
    static let goal = Guide(effort: 6, feeling: "Controlled. You could say a short sentence.", fallback: "If goal pace feels like racing, ease off by 10 seconds and tell me afterwards. I will check the target.")
    static let strength = Guide(effort: 7, feeling: "You finish each set with two or three good reps left.", fallback: "Muscles working hard is fine. Sharp or joint pain is not, so skip that move and tell me.")
    static let core = Guide(effort: 5, feeling: "Steady tension, normal breathing.", fallback: "If your lower back takes over, shorten the move or do fewer reps.")
    static let yoga = Guide(effort: 2, feeling: "A stretch, never a strain.", fallback: "Skip any position that pinches.")
    static let gentle = Guide(effort: 1, feeling: "Easy and pain-free.", fallback: "Stop if it hurts.")
    static let race = Guide(effort: 9, feeling: "Easy at first, honest work by the end.", fallback: "If it goes wrong, slow down early and walk through the drink stations. Finishing is the goal.")
}

/// A run in steps a watch can follow.
public struct WatchWorkout: Hashable, Sendable {
    public enum Goal: Hashable, Sendable { case km(Double), seconds(Double) }
    public struct Part: Hashable, Sendable {
        public var name: String
        public var goal: Goal
        /// Seconds per km.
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
    /// Runs only.
    public var km: Double?
    public var minutes: Int
    public var target: String?
    public var why: String
    public var steps: [Step] = []
    public var exercises: [Exercise] = []
    public var shape: [Stretch] = []
    public var guide: Guide
    public var isRace = false
    public var watch: WatchWorkout?

    public func size(_ format: Formatter) -> String { km.map { format.distance($0) } ?? "\(minutes) min" }
    /// "Hills, 6 km"
    public func line(_ format: Formatter) -> String { title + ", " + size(format) }
    /// "6 km, about 40 min"
    public func summary(_ format: Formatter) -> String {
        km == nil ? size(format) : size(format) + ", about \(minutes) min"
    }
}

/// What the person told the trainer about a day.
public enum Feeling: String, Codable, Sendable {
    case good, tired, ache, pain, short
}
