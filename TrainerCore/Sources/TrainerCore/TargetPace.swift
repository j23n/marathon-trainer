import Foundation

/// The target pace on its way from what the person chose to what their runs show.
///
/// It's worked out from the log and never saved, like the rest of the plan. It can change once a week, on Monday.
public struct TargetMove: Hashable, Sendable {
    /// The week that starts with the change.
    public let week: Int
    /// `nil` when a beginner's runs have just shown their first paces.
    public let from: Pace?
    public let to: Pace
    public let cause: Cause
    public let reason: String

    public enum Cause: Sendable { case firstRuns, effort, fastRun, heartRate }
}

/// Works out the paces of every week so far.
struct TargetTracker {
    private(set) var steps: [PaceStep] = []
    private(set) var moves: [TargetMove] = []

    private let distance: RaceDistance
    private let format: Formatter
    private let log: TrainingLog
    /// Runs before this day no longer count for how hard they felt.
    private var ratedSince: Day
    /// Runs before this day no longer count for how fast they were.
    private var fastSince: Day

    /// How much faster or slower the target can get in a week. Runs that show more than that are worth more weeks.
    private static let mostFaster = 0.95, mostSlower = 1.02

    init(_ settings: PlanSettings, log: TrainingLog, plan: TrainingPlan, today: Day) {
        distance = settings.distance
        format = plan.format
        self.log = log
        ratedSince = plan.start
        fastSince = plan.start

        var choices = settings.paces[...]
        // The first choice holds from the start, whatever day it was made for.
        if let first = choices.popFirst() { steps = [PaceStep(from: first.from, fitness: first.value.fitness(for: distance))] }
        for week in 1 ..< max(1, plan.weekCount - 1) where plan.monday(of: week) <= today {
            let monday = plan.monday(of: week)
            while let choice = choices.first, choice.from <= monday { take(choice); choices = choices.dropFirst() }
            if log.keptPaces.contains(week) {
                (ratedSince, fastSince) = (monday, monday)
            } else {
                change(on: monday, week: week)
            }
        }
        for choice in choices { take(choice) }
    }

    /// The person set new paces, so what they ran before no longer counts.
    private mutating func take(_ choice: Dated<PaceChoice>) {
        steps.append(PaceStep(from: choice.from, fitness: choice.value.fitness(for: distance)))
        (ratedSince, fastSince) = (choice.from, choice.from)
    }

    private mutating func change(on monday: Day, week: Int) {
        guard let now = steps.last?.fitness else { return firstPaces(on: monday, week: week) }
        let gaps = log.completions.sorted { ($0.value.day, $0.key) < ($1.value.day, $1.key) }
            .filter { $0.value.day >= ratedSince && $0.value.day < monday }.compactMap { log.gap(of: $0.value) }

        if gaps.count >= 2, gaps.suffix(2).allSatisfy({ $0 >= 2 }) {
            move(to: now.slowed(by: Self.mostSlower), on: monday, week: week, .effort, "A pace you can hold does more for you. It goes back up when your runs do.")
            // A fast run from before would undo this next week.
            fastSince = monday
            return
        }
        // More speed is the wrong answer to a week that hurt, and the heart beats faster in one.
        let days = (1 ... 7).map { log.feeling(on: monday - $0) }
        guard days.filter({ $0 == .ache || $0 == .pain }).count < 2, days.filter({ $0 == .tired }).count < 3 else { return }

        let measured = calibration(before: monday)?.fitness(for: distance)
        // Next to the heart rate, a fast run counts only as long as the heart rate does. Otherwise the two would take turns.
        let since = measured == nil ? fastSince : max(fastSince, monday - ZoneCalibration.days)
        let best = log.workouts.values.filter { $0.day >= since && $0.day < monday }
            .compactMap { run in Fitness(run).map { (run: run, fitness: $0) } }
            .min { ($0.fitness.seconds, $0.run.id.uuidString) < ($1.fitness.seconds, $1.run.id.uuidString) }
        let shown = [best?.fitness.seconds, measured?.seconds].compactMap(\.self).min()
        if let best, best.fitness.seconds == shown, best.fitness.seconds < now.seconds * 0.99 {
            let km = format.distance(best.run.km ?? 0)
            let which = monday - best.run.day <= 7 ? "\(best.run.day.text(.weekday))’s \(km)" : "Your \(km) on \(best.run.day.text(.short))"
            move(to: Fitness(seconds: max(best.fitness.seconds, now.seconds * Self.mostFaster)), on: monday, week: week, .fastRun, "\(which) was quicker than I expected.")
        } else if let measured, measured.seconds == shown, measured.seconds < now.seconds * 0.99 {
            move(to: Fitness(seconds: max(measured.seconds, now.seconds * Self.mostFaster)), on: monday, week: week, .heartRate, "You now run faster at the same heart rate.")
        } else if measured != nil, let shown, shown > now.seconds * Self.mostSlower {
            move(to: now.slowed(by: Self.mostSlower), on: monday, week: week, .heartRate, "Your heart rate says that this fits you better today. It goes back up when your runs do.")
        } else if gaps.count >= 3, gaps.suffix(3).allSatisfy({ $0 <= -2 }) {
            move(to: now.slowed(by: 0.98), on: monday, week: week, .effort, "Your last three runs felt easier than planned.")
        }
    }

    /// What the heart rates of the runs that still count say.
    private func calibration(before monday: Day) -> ZoneCalibration? {
        log.zones.map { ZoneCalibration(log.runs(from: max(fastSince, monday - ZoneCalibration.days), before: monday), zones: $0) }
    }

    /// A beginner's first paces come from their heart rate, or else from their easy runs, once there are two weeks of them.
    private mutating func firstPaces(on monday: Day, week: Int) {
        guard monday - fastSince >= 14 else { return }
        let runs = log.workouts.values.filter { $0.activity == .run && $0.day >= fastSince && $0.day < monday && ($0.km ?? 0) >= 1 && ($0.pace ?? 0) > 150 }
        guard runs.count >= 2 else { return }
        let easy = runs.reduce(0) { $0 + $1.seconds } / runs.reduce(0) { $0 + ($1.km ?? 0) }
        let fitness = calibration(before: monday)?.fitness(for: distance) ?? Fitness(easy: easy, for: distance)
        move(to: fitness, on: monday, week: week, .firstRuns, "It comes from \(runs.count) runs. From now on I adjust it every week.")
        fastSince = monday
    }

    private mutating func move(to fitness: Fitness, on monday: Day, week: Int, _ cause: TargetMove.Cause, _ reason: String) {
        moves.append(TargetMove(week: week, from: steps.last?.fitness.map { Pace($0, for: distance) }, to: Pace(fitness, for: distance), cause: cause, reason: reason))
        steps.append(PaceStep(from: monday, fitness: fitness))
        ratedSince = monday
    }
}

extension Trainer {
    /// How the target pace changed after a week, when it did.
    public func targetMove(after week: Int) -> TargetMove? { targetMoves.first { $0.week == week + 1 } }

    /// Today's paces, or `nil` until a beginner's runs have shown them.
    public var pace: Pace? { plan.pace(on: max(today, plan.start)) }

    /// Today's paces as a choice, to change them from where the training has brought them.
    public var paceChoice: PaceChoice {
        guard let pace else { return settings.latestPace }
        return PaceChoice(easy: format.stepped(pace.easyAverage, by: 0), target: pace.goal)
    }
}
