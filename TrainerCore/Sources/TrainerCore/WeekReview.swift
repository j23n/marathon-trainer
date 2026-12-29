import Foundation

/// How much of a week got done.
public struct WeekReview: Sendable {
    public enum Group: CaseIterable, Sendable {
        case run, strength, yoga
        public var name: String {
            switch self {
            case .run: "Running"
            case .strength: "Strength and core"
            case .yoga: "Yoga"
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
    public let offer: Offer?
    public let title: String
    public let text: String
}

/// One change the trainer offers after a week. The target pace isn't one, because it changes by itself.
public enum Suggestion: Sendable, Hashable {
    case easierWeek
    case strength(Int)
    /// Goes on from what was really run, instead of from what was planned.
    case rebuild(Rebuild)
}

/// A suggestion with everything needed to decide on it.
public struct Offer: Sendable, Hashable {
    public struct Change: Sendable, Hashable, Identifiable {
        public let name: String
        public let from: String
        public let to: String
        public var id: String { name }

        public init(name: String, from: String, to: String) {
            self.name = name
            self.from = from
            self.to = to
        }
    }

    public let suggestion: Suggestion
    public let title: String
    public var text: String?
    /// What was run in the last two weeks, next to what was planned, in km.
    public var ran: Double?
    public var planned: Double?
    public let changes: [Change]
    public var caution: String?
    public let accept: String
    public var decline: String { "Keep the plan" }
}

public struct EstimatePoint: Sendable, Hashable, Identifiable {
    /// Weeks finished.
    public let week: Int
    public let low: Double
    public let middle: Double
    public let high: Double
    public var id: Int { week }

    init(week: Int, low: Double, middle: Double, high: Double) {
        self.week = week
        self.low = low
        self.middle = middle
        self.high = high
    }

    /// Before any training, with the whole range.
    public init(start pace: Pace) { self.init(week: 0, low: pace.finish[0], middle: pace.finish[1], high: pace.finish[2]) }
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
    public func doneKm(_ week: Int) -> Double { log.km(from: max(plan.monday(of: week), plan.start), through: plan.monday(of: week) + 6) }

    public func review(_ week: Int) -> WeekReview {
        var planned: [WeekReview.Group: Double] = [:], done: [WeekReview.Group: Double] = [:]
        for session in self.planned(week) where session.activity != .run { planned[.init(session.activity), default: 0] += 1 }
        let monday = plan.monday(of: week)
        for completion in log.completions.values where completion.day >= monday && completion.day <= monday + 6 && completion.activity != .run {
            done[.init(completion.activity), default: 0] += 1
        }
        // Running counts in distance. The rest has no length, so it counts in sessions.
        (planned[.run], done[.run]) = (plannedKm(week), doneKm(week))
        var shares: [WeekReview.Group: Double] = [:]
        for (group, amount) in planned where amount > 0 { shares[group] = min(1, (done[group] ?? 0) / amount) }
        let offer = week == finishedWeek ? offer(after: week, shares) : nil
        let (title, text) = headline(week, shares, offer)
        return WeekReview(week: week, done: shares, plannedKm: plannedKm(week), km: doneKm(week), offer: offer, title: title, text: text)
    }

    private func headline(_ week: Int, _ shares: [WeekReview.Group: Double], _ offer: Offer?) -> (String, String) {
        let move = targetMove(after: week)
        if let move, move.from == nil { return ("Your finish estimate is ready", "I worked it out from your runs.") }
        if case .rebuild = offer?.suggestion {
            return ((offer?.ran ?? 0) < (offer?.planned ?? 0) ? "Less running than planned" : "More running than planned", "Let us fit the plan to you.")
        }
        if let move, let from = move.from, move.to.goal > from.goal { return ("A little slower for now", move.cause == .heartRate ? "Your heart rate was higher than your pace suggests." : "Your last two runs felt harder than planned.") }
        if shares[.run] == nil { return ("Your plan is under way", "The first runs come this week.") }
        let points = estimates
        let gain = points.count > 1 ? Int(((points[0].middle - points[points.count - 1].middle) / 60).rounded(.down)) : 0
        return (gain >= 1 ? "\(gain) min faster than week \(points[0].week + 1)" : (shares[.run] ?? 0) >= 0.8 ? "Steady as planned" : "A quieter week", summary(shares))
    }

    private func summary(_ shares: [WeekReview.Group: Double]) -> String {
        let run = shares[.run] ?? 0, strength = shares[.strength]
        let percent = "\(Int((run * 100).rounded()))%"
        if run >= 0.8, let strength, strength < 0.7 { return "Running is on track. Strength needs a rethink." }
        if run >= 0.8 { return "Running is on track." }
        if run >= 0.5 { return "You ran \(percent) of what we planned. That still moves you forward." }
        return "It happens, and we carry on from here."
    }

    private func offer(after week: Int, _ shares: [WeekReview.Group: Double]) -> Offer? {
        let next = week + 1, monday = plan.monday(of: next)
        guard next < plan.weekCount - 1 else { return nil }
        let days = (0 ..< 7).map { log.feeling(on: plan.day(week: week, weekday: $0)) }
        let canEase = plan.phase(next) != .taper && !log.easierWeeks.contains(next)
        if canEase, days.filter({ $0 == .pain || $0 == .ache }).count >= 2 {
            return easier(next, because: "You reported pain or an ache on more than one day.")
        }
        if canEase, days.filter({ $0 == .tired }).count >= 3 {
            return easier(next, because: "You were tired on three days or more.")
        }
        // The few days of a week that was cut short say nothing about how much suits someone.
        guard week >= plan.firstWholeWeek else { return nil }
        if let rebuild = rebuild(after: week, isBehind: true) { return rebuild }
        if canEase, let run = shares[.run], run < 0.5 {
            return easier(next, because: "Stepping back in gently is safer than catching up.")
        }
        // One change at a time is enough.
        guard targetMove(after: week) == nil else { return nil }
        if let rebuild = rebuild(after: week, isBehind: false) { return rebuild }

        let strength = settings.mix(on: monday).strength
        func change(to count: Int) -> [Offer.Change] { [.init(name: "Strength per week", from: "\(strength)", to: "\(count)")] }
        if strength > 1, let share = shares[.strength], share < 0.7 {
            let one = strength == 2
            return Offer(suggestion: .strength(strength - 1), title: one ? "One strength session a week?" : "\(strength - 1) strength sessions a week?",
                         text: one ? "One you do every week is worth more than two you skip." : "The ones you do are worth more than the ones you skip.",
                         changes: change(to: strength - 1), accept: one ? "Make it one" : "Make it \(strength - 1)")
        }
        if strength == 0 {
            return Offer(suggestion: .strength(1), title: "Add one strength session a week?", text: "It supports your running more than extra distance would.",
                         changes: change(to: 1), accept: "Add one")
        }
        return nil
    }

    private func easier(_ week: Int, because reason: String) -> Offer {
        var changed = log
        changed.easierWeeks.insert(week)
        return Offer(suggestion: .easierWeek, title: "Make this week easier?", text: reason,
                     changes: changes(in: week, to: Trainer(settings, log: changed, today: today).plan), accept: "Make it easier")
    }

    /// What another plan changes about a week's running.
    private func changes(in week: Int, to other: TrainingPlan) -> [Offer.Change] {
        func km(_ km: Double) -> String { format.distance(km, whole: true) }
        return [("This week", plan.km(week), other.km(week)), ("Long run", plan.longKm(week), other.longKm(week))]
            .map { Offer.Change(name: $0.0, from: km($0.1), to: km($0.2)) }.filter { $0.from != $0.to }
    }

    /// An offer to go on from what was really run, once two weeks in a row were far from the plan, or the long runs of
    /// the last four weeks were. One bad week can be chance, and an easier week is enough after it.
    /// - Parameter isBehind: whether to look for less than planned, or for more.
    private func rebuild(after week: Int, isBehind: Bool) -> Offer? {
        let next = week + 1, since = plan.rebuilds.keys.max() ?? plan.firstWholeWeek
        guard week - 1 >= since, plan.phase(next) != .taper else { return nil }
        let weeks = [week - 1, week], end = plan.monday(of: next) - 1
        let aim = weeks.map(plannedKm).reduce(0, +), ran = weeks.map(doneKm).reduce(0, +)
        let shares = weeks.map { doneKm($0) / max(1, plannedKm($0)) }
        let longAim = weeks.map(plan.longKm).max() ?? 0, longest = log.longestKm(from: end - 27, through: end)
        guard aim > 0, longAim > 0 else { return nil }
        let share = ran / aim, isLess = shares.allSatisfy { $0 < 0.8 }, isMore = shares.allSatisfy { $0 > 1.25 }
        let isShort = longest < longAim * 0.8

        var base = Rebuild(weeklyKm: plan.fullVolume(week), longKm: plan.fullLongKm(week))
        if isBehind {
            guard isLess || isShort && shares[1] >= 0.5 else { return nil }
            // Two weeks off cost some fitness, but not all of it.
            if isLess { base.weeklyKm = (base.weeklyKm * max(0.5, share)).rounded() }
            base.longKm = min(base.longKm, max(base.longKm * 0.5, longest))
        } else {
            guard !isShort, isMore || longest > longAim * 1.25 else { return nil }
            // More is only a good sign when it didn't hurt.
            guard !(0 ..< 14).contains(where: { [.pain, .ache].contains(log.feeling(on: end - $0)) }) else { return nil }
            if isMore { base.weeklyKm = (base.weeklyKm * min(1.5, share)).rounded() }
            base.longKm = max(base.longKm, longest)
        }

        // Whole km, because a rebuild goes to iCloud with the plan and a recorded run's exact distance must not.
        base.longKm = base.longKm.rounded()

        var changed = log
        changed.rebuilds[next] = base
        let made = Trainer(settings, log: changed, today: today)
        let ahead = next ..< plan.weekCount - 1
        // Close to the plan's highest distances there can be nothing left to change.
        guard ahead.contains(where: { abs(made.plan.km($0) - plan.km($0)) >= 2 || abs(made.plan.longKm($0) - plan.longKm($0)) >= 2 }) else { return nil }

        var changes = changes(in: next, to: made.plan)
        if made.plan.peakLong != plan.peakLong {
            changes.append(.init(name: "Longest run", from: format.distance(plan.peakLong, whole: true), to: format.distance(made.plan.peakLong, whole: true)))
        }
        return Offer(suggestion: .rebuild(base), title: "Rebuild the weeks ahead?", ran: ran, planned: aim, changes: changes,
                     caution: made.plan.isAmbitious ? "Still a steep build-up, so tell me if something hurts." : nil, accept: "Rebuild it")
    }

    /// The finish estimate at the start, then after every finished week. The range around it narrows in a straight
    /// line, and on race day only the target is left.
    public var estimates: [EstimatePoint] {
        let weeks = plan.weekCount, last = today >= plan.raceDay ? weeks : (finishedWeek ?? -1) + 1
        return (0 ... last).compactMap { week in
            guard let finish = plan.pace(on: min(plan.monday(of: week), plan.raceDay))?.finish else { return nil }
            let width = 1 - Double(week) / Double(weeks)
            return EstimatePoint(week: week, low: finish[1] - (finish[1] - finish[0]) * width, middle: finish[1], high: finish[1] + (finish[2] - finish[1]) * width)
        }
    }
}
