import Foundation

/// How much of a week got done.
public struct WeekReview: Sendable {
    public enum Group: CaseIterable, Sendable {
        case run, strength, yoga
        public var name: String {
            switch self {
            case .run: "Running"
            case .strength: "Strength and core"
            case .yoga: "Yoga and mobility"
            }
        }
        init(_ activity: Activity) {
            self = switch activity {
            case .run: .run
            case .strength, .core: .strength
            case .yoga: .yoga
            }
        }
    }

    public let week: Int
    /// From 0 to 1, for each kind that was planned.
    public let done: [Group: Double]
    public let plannedKm: Double
    public let km: Double
    public let suggestion: Suggestion?
    public let summary: String
}

/// One change the trainer offers after a week.
public enum Suggestion: Sendable, Hashable {
    case easierNextWeek(because: String)
    case slowerPaces(Effort)
    case fasterPaces(Effort)
    /// A recorded run that was better than the effort the paces come from.
    case newBest(Effort, run: String)
    case strength(Int, from: Int)

    public var text: String {
        switch self {
        case let .easierNextWeek(reason): "make next week about 30% lighter. " + reason
        case .slowerPaces: "slow all paces down by 2%. Two runs in a row felt harder than intended, and paces you can hold do more for you."
        case .fasterPaces: "raise all paces by 2%. Your last three runs felt easier than intended."
        case let .newBest(effort, run): "update your paces. \(run) points to a \(effort.reference.rawValue) of \(Formatter.clock(effort.seconds)), faster than what I have."
        case let .strength(count, from) where count > from: "add one strength session a week. It supports your running more than extra distance would."
        case let .strength(count, _): count == 1
            ? "one strength session a week instead of two. One you do every week is worth more than two you skip."
            : "\(count) strength sessions a week instead of \(count + 1). The ones you do are worth more than the ones you skip."
        }
    }
    public var accept: String {
        switch self {
        case .easierNextWeek: "Make it easier"
        case .slowerPaces: "Slow down"
        case .fasterPaces: "Speed up"
        case .newBest: "Update paces"
        case let .strength(count, from): count > from ? "Add one" : count == 1 ? "Make it one" : "Make it \(count)"
        }
    }
    public var decline: String { "Keep the plan" }
}

public struct EstimatePoint: Sendable, Hashable, Identifiable {
    /// Weeks finished.
    public let week: Int
    public let low: Double
    public let middle: Double
    public let high: Double
    public var id: Int { week }
}

extension Trainer {
    /// The latest week that's over, or `nil` in the first week.
    public var finishedWeek: Int? {
        let week = plan.week(of: today) - 1
        return week < 0 ? nil : min(week, plan.weekCount - 1)
    }

    /// `true` once there's something to look back on.
    public var hasHistory: Bool { finishedWeek != nil || stage != .waiting && !log.completions.isEmpty }

    /// A week's sessions, wherever they came from.
    private func planned(_ week: Int) -> [Session] { (0 ..< 7).flatMap { planned(on: plan.day(week: week, weekday: $0)) } }

    public func plannedKm(_ week: Int) -> Double { planned(week).reduce(0) { $0 + ($1.km ?? 0) } }
    public func doneKm(_ week: Int) -> Double { log.km(from: plan.monday(of: week), through: plan.monday(of: week) + 6) }

    public func review(_ week: Int) -> WeekReview {
        var planned: [WeekReview.Group: Double] = [:], done: [WeekReview.Group: Double] = [:]
        for session in self.planned(week) { planned[.init(session.activity), default: 0] += Double(session.minutes) }
        let monday = plan.monday(of: week)
        for completion in log.completions.values where completion.day >= monday && completion.day <= monday + 6 {
            done[.init(completion.activity), default: 0] += Double(completion.minutes)
        }
        var shares: [WeekReview.Group: Double] = [:]
        for (group, minutes) in planned where minutes > 0 { shares[group] = min(1, (done[group] ?? 0) / minutes) }
        let suggestion = week == finishedWeek ? suggest(week, shares) : nil
        return WeekReview(week: week, done: shares, plannedKm: plannedKm(week), km: doneKm(week), suggestion: suggestion, summary: summary(shares))
    }

    private func summary(_ shares: [WeekReview.Group: Double]) -> String {
        let run = shares[.run] ?? 0, strength = shares[.strength]
        let percent = "\(Int((run * 100).rounded()))%"
        if run >= 0.8, let strength, strength < 0.7 { return "Running is on track. Strength needs a rethink." }
        if run >= 0.8 { return "Running is on track." }
        if run >= 0.5 { return "You ran \(percent) of what we planned. That still moves you forward." }
        return "A light week. It happens, and we carry on from here."
    }

    private func suggest(_ week: Int, _ shares: [WeekReview.Group: Double]) -> Suggestion? {
        let next = week + 1, monday = plan.monday(of: next)
        guard next < plan.weekCount - 1 else { return nil }
        let days = (0 ..< 7).map { log.feeling(on: plan.day(week: week, weekday: $0)) }
        let canEase = plan.phase(next) != .taper && !log.easierWeeks.contains(next)
        if canEase, days.filter({ $0 == .pain || $0 == .ache }).count >= 2 {
            return .easierNextWeek(because: "You reported pain or an ache on more than one day.")
        }
        if canEase, days.filter({ $0 == .tired }).count >= 3 {
            return .easierNextWeek(because: "You were tired on three days or more.")
        }
        if canEase, let run = shares[.run], run < 0.5 {
            return .easierNextWeek(because: "Stepping back in gently is safer than catching up.")
        }

        let effort = settings.effort(on: monday)
        // Only runs since the paces last changed say something about them.
        let since = settings.efforts.last?.from ?? plan.start
        let gaps = log.completions.values
            .filter { $0.activity == .run && $0.day >= since && $0.day < monday }
            .sorted { $0.day < $1.day }.compactMap(\.gap)
        if gaps.count >= 2, gaps.suffix(2).allSatisfy({ $0 >= 2 }) {
            return .slowerPaces(Effort(effort.reference, seconds: (effort.seconds * 1.02).rounded()))
        }
        if let best = best(before: monday), best.time(over: 10) < effort.time(over: 10) * 0.99 {
            return .newBest(best.effort, run: best.name)
        }
        if gaps.count >= 3, gaps.suffix(3).allSatisfy({ $0 <= -2 }) {
            return .fasterPaces(Effort(effort.reference, seconds: (effort.seconds * 0.98).rounded()))
        }
        let strength = settings.mix(on: monday).strength
        if strength > 1, let share = shares[.strength], share < 0.7 { return .strength(strength - 1, from: strength) }
        if strength == 0 { return .strength(1, from: 0) }
        return nil
    }

    private struct Best {
        let effort: Effort
        let name: String
        func time(over km: Double) -> Double { effort.time(over: km) }
    }

    /// The recorded run that promises the fastest race.
    private func best(before day: Day) -> Best? {
        log.workouts.values
            .filter { $0.day >= plan.start && $0.day < day }
            .compactMap { run in
                Self.effort(from: run).map { Best(effort: $0, name: "Your \(format.distance(run.km ?? 0)) on " + Day.fullNames[run.day.weekday]) }
            }
            .min { $0.time(over: 10) < $1.time(over: 10) }
    }

    /// Reads a run as a race result. Short runs say too little.
    public static func effort(from run: RecordedWorkout) -> Effort? {
        guard run.activity == .run, let km = run.km, km >= 4.9, let pace = run.pace, pace > 150 else { return nil }
        let reference = Reference.allCases.last { $0.km <= km * 1.02 } ?? .fiveK
        return Effort(reference, seconds: Pace.riegel(run.seconds, from: km, to: reference.km).rounded())
    }

    /// The finish estimate now, then after every finished week. It moves when a run was faster than the
    /// effort it started from, and the range narrows with each week that was mostly run as planned.
    public var estimates: [EstimatePoint] {
        var steady = 0
        return (0 ... (finishedWeek ?? -1) + 1).map { week in
            let day = week == 0 ? plan.start : plan.monday(of: week)
            if week > 0, doneKm(week - 1) >= plannedKm(week - 1) * 0.8 { steady += 1 }
            var effort = settings.effort(on: day)
            if let best = best(before: day), best.time(over: 10) < effort.time(over: 10) { effort = best.effort }
            let finish = Pace(effort, for: settings.distance).finish
            let width = 1 - 0.5 * Double(steady) / Double(plan.weekCount)
            return EstimatePoint(week: week, low: finish[1] - (finish[1] - finish[0]) * width, middle: finish[1], high: finish[1] + (finish[2] - finish[1]) * width)
        }
    }
}
