import Foundation

/// Writes the sessions of one day.
struct SessionMaker {
    let plan: TrainingPlan
    let week: Int
    let day: Day
    /// Only for the race and for how long a run takes. `nil` until a beginner's runs have shown it.
    private let pace: Pace?
    private let phase: Phase

    init(plan: TrainingPlan, week: Int, day: Day) {
        self.plan = plan
        self.week = week
        self.day = day
        pace = plan.pace(on: day)
        phase = plan.phase(week)
    }

    private var settings: PlanSettings { plan.settings }
    private var format: Formatter { plan.format }
    private var walks: Bool { settings.plan == .runWalk }
    private var raceZone: Zone { .race(settings.distance) }
    /// "Zone 2, 132–145 bpm", or how it feels while the heart rates aren't known.
    private func text(_ zone: Zone, feel: String) -> String { zone.name + ", " + (plan.zones?.text(zone) ?? feel) }
    private var easy: String { text(.easy, feel: "chatty effort") }
    private var raceEffort: String { text(raceZone, feel: "controlled effort") }
    private var soft: String { walks ? "Run 4 min in zone 2, walk 1 min" : easy }
    /// Before and after the main part. The heart rate is on its way up or down then, so only the upper end counts.
    private static let gentle = "Easy, no higher than zone 2"

    func session(_ role: Role) -> Session? {
        switch role {
        case .long: longRun()
        case .quality: quality()
        case .goalPace: steadyRun()
        case .easy, .recovery: easyRun(role, km: max(3, (rest * share(role)).rounded()))
        case .strength: other(role, "Strength", .strength)
        case .core: other(role, "Core", .core)
        case .yoga: yoga()
        case .gentle: nil
        }
    }

    func yoga() -> Session { other(.yoga, "Yoga", .yoga) }

    // MARK: Distances

    private var longKm: Double { plan.longKm(week) }

    /// What's left for the other runs.
    private var rest: Double { max(9, plan.volume(week) - longKm) }

    private func share(_ role: Role) -> Double {
        switch (settings.plan.runsPerWeek, role) {
        case (3, .quality): 0.55
        case (3, _): 0.45
        case (4, .quality): 0.36
        case (4, .easy): 0.29
        case (4, _): 0.35
        case (_, .quality): 0.28
        case (_, .easy): 0.22
        case (_, .goalPace): 0.3
        default: 0.2
        }
    }

    private func minutes(_ km: Double, at pace: Double) -> Int { max(5, Int((km * pace / 300).rounded()) * 5) }

    private func run(_ role: Role, _ title: String, _ badge: Badge, km: Double, zone: Zone?, target: String, goal: String, steps: [Step], shape: [Stretch], guide: Guide, watch: WatchWorkout) -> Session {
        // Without a pace, an ordinary easy one says how long it takes.
        Session(id: id(role), day: day, plannedDay: day, role: role, activity: .run, title: title, badge: badge, km: km,
                minutes: minutes(km, at: pace?.easyAverage ?? 450), zone: zone, target: target, goal: goal, steps: steps, shape: shape, guide: guide, watch: watch)
    }

    private func other(_ role: Role, _ title: String, _ badge: Badge) -> Session {
        Session(id: id(role), day: day, plannedDay: day, role: role, activity: role.activity, title: title, badge: badge)
    }

    private func id(_ role: Role) -> String { "\(week)-\(day.weekday)-\(role.rawValue)" }

    // MARK: Runs

    func easyRun(_ role: Role, km: Double, title: String = "Easy run", goal: String = "Build endurance and stay relaxed") -> Session {
        run(role, title, .easy, km: km, zone: .easy, target: soft, goal: goal,
            steps: [Step(format.distance(km), soft)], shape: [Stretch(1, 0.4)], guide: .easy, watch: easyWatch(km))
    }

    private func longRun() -> Session {
        let km = longKm
        // A long run that grows very fast is hard enough at an easy pace.
        let quick = (phase == .build || phase == .peak) && (week - plan.steadyWeeks) % 2 == 1 && !walks && !plan.isAmbitious(week) && km > 14
        let fast = quick ? (km / 3).rounded() : 0
        let steps = quick
            ? [Step(format.distance(km - fast), soft), Step(format.distance(fast), raceEffort)]
            : [Step(format.distance(km), soft)]
        return run(.long, quick ? "Long run, quick finish" : "Long run", .long, km: km, zone: .easy, target: soft,
                   goal: quick ? "Finish strong on tired legs" : "Go further, not faster",
                   steps: steps, shape: quick ? [Stretch(2, 0.4), Stretch(1, 0.68)] : [Stretch(1, 0.4)], guide: .long,
                   watch: easyWatch(km, fast: fast))
    }

    private func quality() -> Session {
        let km = max(6, (rest * share(.quality)).rounded())
        if walks { return easyRun(.quality, km: km, title: "Steady run-walk") }
        if phase == .base { return hills(km) }

        let long = phase == .peak
        let rep = long ? 2.0 : 1.0, jog = 0.4
        let count = max(1, min(long ? 4 : 7, Int((km - 3) / (rep + jog))))
        // A kilometer is almost over before the heart rate has caught up, so short repeats go by effort.
        let zone = long ? Zone.threshold : nil, jogMinutes = long ? 3 : 2
        let effort = "Effort \(Guide.hard.effort) of 10"
        let shape = [Stretch(3, 0.34)] + (0 ..< count).flatMap { _ in [Stretch(long ? 3 : 2, long ? 0.78 : 0.94), Stretch(1, 0.2)] } + [Stretch(2, 0.34)]
        return run(.quality, "\(count) × \(Int(rep)) km " + (long ? "at threshold" : "intervals"), long ? .threshold : .intervals, km: km, zone: zone,
                   target: "\(zone?.name ?? effort), then \(jogMinutes) min easy jog",
                   goal: long ? "Hold a strong pace for longer" : "Get faster and stay in control",
                   steps: [Step("Warm-up " + format.distance(2), Self.gentle), Step("\(count) × \(Int(rep)) km", zone.map { text($0, feel: "strong but controlled") } ?? effort + ", fast but even"),
                           Step("Jog between reps", "\(jogMinutes) min, very easy"), Step("Easy to finish", Self.gentle)],
                   shape: shape, guide: .hard,
                   watch: WatchWorkout(
                       warmup: .init(name: "Warm-up", goal: .km(2)),
                       blocks: [.init(times: count, parts: [
                           .init(name: long ? "Threshold" : "Fast", goal: .km(rep), zone: zone),
                           .init(name: "Easy jog", goal: .seconds(Double(jogMinutes) * 60), isRecovery: true),
                       ])],
                       cooldown: .init(name: "Easy to finish", goal: .km(max(0.5, km - 2 - Double(count) * (rep + jog))))))
    }

    private func hills(_ km: Double) -> Session {
        // Eight climbs and the way back down are about 2.4 km.
        let warmup = km <= 6 ? 2.0 : 3.0
        return run(.quality, "Hills", .hills, km: km, zone: nil, target: "8 × 45 s uphill, strong but smooth",
                   goal: "Build strong legs",
                   steps: [Step("Warm-up " + format.distance(warmup), Self.gentle), Step("8 × 45 s uphill", "Hard effort, walk back down"), Step("Easy to finish", Self.gentle)],
                   shape: [Stretch(4, 0.34)] + (0 ..< 8).flatMap { _ in [Stretch(1, 0.92), Stretch(1, 0.2)] } + [Stretch(3, 0.34)],
                   guide: .hard,
                   watch: WatchWorkout(
                       warmup: .init(name: "Warm-up", goal: .km(warmup)),
                       blocks: [.init(times: 8, parts: [
                           .init(name: "Uphill", goal: .seconds(45)),
                           .init(name: "Walk back down", goal: .seconds(90), isRecovery: true),
                       ])],
                       cooldown: .init(name: "Easy to finish", goal: .km(max(0.5, km - warmup - 2.4)))))
    }

    private func steadyRun() -> Session {
        let km = max(5, (rest * share(.goalPace)).rounded()), fast = km - 3
        return run(.goalPace, "Steady run", .goal, km: km, zone: raceZone,
                   target: format.distance(fast) + " in z" + raceEffort.dropFirst(),
                   goal: "Get to know your race effort",
                   steps: [Step("Warm-up " + format.distance(2), Self.gentle), Step(format.distance(fast), raceEffort),
                           Step("Cool-down " + format.distance(1), Self.gentle)],
                   shape: [Stretch(2, 0.34), Stretch(max(2, fast), 0.62), Stretch(1, 0.34)], guide: .goal,
                   watch: WatchWorkout(
                       warmup: .init(name: "Warm-up", goal: .km(2)),
                       blocks: [.init(times: 1, parts: [.init(name: "Race effort", goal: .km(fast), zone: raceZone)])],
                       cooldown: .init(name: "Cool-down", goal: .km(1))))
    }

    func race() -> Session {
        let km = settings.distance.km, race = RacePlan(plan: plan, on: day)
        let steps = race?.splits.map { Step($0.name, $0.paceText) }
            ?? [Step("The first half", "Easier than feels right"), Step("The second half", "As strong as you still are")]
        let parts = race?.splits.map { WatchWorkout.Part(name: $0.name, goal: .km($0.to - $0.from), pace: around($0.pace)) }
            ?? [.init(name: settings.distance.name, goal: .km(km))]
        var session = run(.long, settings.distance.name, .race, km: km, zone: nil, target: race.map { "Goal pace " + format.pace($0.pace) } ?? "By feel, and slowly at first",
                          goal: "Start slowly, finish proud", steps: steps, shape: [Stretch(1, 0.7)], guide: .race,
                          watch: WatchWorkout(blocks: [.init(times: 1, parts: parts)]))
        session.isRace = true
        if let race { session.minutes = minutes(km, at: race.pace) }
        return session
    }

    /// Five seconds either way.
    private func around(_ pace: Double) -> ClosedRange<Double> { pace - 5 ... pace + 5 }

    private func easyWatch(_ km: Double, fast: Double = 0) -> WatchWorkout {
        if walks {
            let rounds = max(1, Int((km * (pace?.easyAverage ?? 450) / 300).rounded()))
            return WatchWorkout(blocks: [.init(times: rounds, parts: [
                .init(name: "Run", goal: .seconds(240), zone: .easy),
                .init(name: "Walk", goal: .seconds(60), isRecovery: true),
            ])])
        }
        var parts = [WatchWorkout.Part(name: "Easy", goal: .km(km - fast), zone: .easy)]
        if fast > 0 { parts.append(.init(name: "Race effort", goal: .km(fast), zone: raceZone)) }
        return WatchWorkout(blocks: [.init(times: 1, parts: parts)])
    }
}
