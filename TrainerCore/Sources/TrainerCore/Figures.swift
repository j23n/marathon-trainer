import Foundation

/// One number of a workout, such as "640 kcal" for its calories.
public struct Figure: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case distance = "Distance", time = "Time", pace = "Pace", calories = "Calories", elevation = "Elevation"
        case pulse = "Average pulse", effort = "Effort"
    }

    public let kind: Kind
    public let value: String
    public var id: Kind { kind }
    public var name: String { kind.rawValue }

    /// `nil` without a value, so that a number the workout doesn't have stays away.
    public init?(_ kind: Kind, _ value: String?) {
        guard let value else { return nil }
        self.kind = kind
        self.value = value
    }
}

extension RecordedWorkout {
    /// What there is to say about it, depending on what kind of workout it is.
    public func figures(_ format: Formatter) -> [Figure] {
        let time = Figure(.time, Formatter.clock(seconds)), calories = Figure(.calories, Formatter.calories(calories))
        let all: [Figure?] = activity == .run
            ? [Figure(.distance, km.map { format.distance($0) }), time, Figure(.pace, pace.map { format.pace($0) }), calories, Figure(.elevation, format.elevation(elevation))]
            : [time, calories, Figure(.pulse, averagePulse.map { "\(Int($0.rounded()))" })]
        return all.compactMap(\.self)
    }
}

extension Trainer {
    /// The workout in Apple Health that ticked a session off. `nil` when the person did it by hand.
    public func workout(for session: Session) -> RecordedWorkout? {
        log.completions[session.id]?.workoutID.flatMap { log.workouts[$0] }
    }

    /// The numbers of the workout that ticked a session off, with how hard it was. Empty without a workout.
    public func figures(for session: Session) -> [Figure] {
        guard let done = log.completions[session.id], let workout = workout(for: session) else { return [] }
        let effort = session.activity == .run ? log.effort(of: done) : nil
        return workout.figures(format) + [Figure(.effort, effort.map { "\($0) of 10" })].compactMap(\.self)
    }
}
