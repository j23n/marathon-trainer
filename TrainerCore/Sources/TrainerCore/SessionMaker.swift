import Foundation

/// Writes the sessions of one day.
struct SessionMaker {
    let plan: TrainingPlan
    let week: Int
    let day: Day
    private let pace: Pace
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
    private var full: Bool { settings.distance == .full }
    private var walks: Bool { settings.plan == .runWalk }
    private var easyPace: String { format.pace(pace.easy) }
    private var soft: String {
        walks ? "Run 4 min, walk 1 min, \(easyPace) while running" : "\(easyPace), chatty effort"
    }

    func session(_ role: Role) -> Session? {
        switch role {
        case .long: longRun()
        case .quality: quality()
        case .goalPace: goalPace()
        case .easy, .recovery: easyRun(role, km: max(3, (rest * share(role)).rounded()))
        case .strength: strength()
        case .core: core()
        case .yoga:
            // The day after the long run is a reset, the day before it is a tune-up.
            switch (day.weekday - settings.longRunDay + 7) % 7 {
            case 1: yoga(0)
            case 6: yoga(1)
            default: yoga(2)
            }
        case .gentle: gentle()
        }
    }

    // MARK: Distances

    private var longKm: Double {
        let share = switch settings.plan.runsPerWeek {
        case 3: full ? 0.56 : 0.5
        case 4: full ? 0.46 : 0.4
        default: full ? 0.38 : 0.34
        }
        return max(3, min(full ? 32 : 20, plan.volume(week) * share).rounded())
    }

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

    private func run(_ role: Role, _ title: String, km: Double, target: String, why: String, steps: [Step], shape: [Stretch], guide: Guide, watch: WatchWorkout) -> Session {
        Session(id: "\(week)-\(day.weekday)-\(role.rawValue)", day: day, plannedDay: day, role: role, activity: .run, title: title, km: km,
                minutes: minutes(km, at: pace.easyAverage), target: target, why: why, steps: steps, shape: shape, guide: guide, watch: watch)
    }

    private func other(_ role: Role, _ title: String, minutes: Int, why: String, steps: [Step] = [], exercises: [Exercise] = [], guide: Guide) -> Session {
        Session(id: "\(week)-\(day.weekday)-\(role.rawValue)", day: day, plannedDay: day, role: role, activity: role.activity, title: title,
                minutes: minutes, why: why, steps: steps, exercises: exercises, guide: guide)
    }

    // MARK: Runs

    func easyRun(_ role: Role, km: Double, title: String = "Easy run") -> Session {
        run(role, title, km: km, target: soft,
            why: "Easy running builds endurance without needing days to recover. It is most of your plan for that reason.",
            steps: [Step(format.distance(km), soft)], shape: [Stretch(1, 0.4)], guide: .easy, watch: easyWatch(km, gels: false))
    }

    private func longRun() -> Session {
        let km = longKm
        let quick = (phase == .build || phase == .peak) && week % 2 == 1 && !walks && km > 14
        let fast = quick ? (km / 3).rounded() : 0
        var steps = quick
            ? [Step(format.distance(km - fast), soft), Step(format.distance(fast), "Goal pace, " + format.pace(pace.goal))]
            : [Step(format.distance(km), soft)]
        if km > 14 { steps.append(Step("Every 30 min", "Take a gel")) }
        return run(.long, quick ? "Long run, quick finish" : "Long run", km: km, target: soft,
                   why: quick
                       ? "The last third at goal pace teaches your legs to hold it when they are tired, as they will be late in the race."
                       : "The longest run of the week builds the endurance the race needs. Time on your feet matters more than pace.",
                   steps: steps, shape: quick ? [Stretch(2, 0.4), Stretch(1, 0.68)] : [Stretch(1, 0.4)], guide: .long,
                   watch: easyWatch(km, gels: km > 14, fast: fast))
    }

    private func quality() -> Session {
        let km = max(6, (rest * share(.quality)).rounded())
        if walks { return easyRun(.quality, km: km, title: "Steady run-walk") }
        if phase == .base { return hills(km) }

        let long = phase == .peak
        let rep = long ? 2.0 : 1.0, jog = 0.4
        let count = max(1, min(long ? 4 : 7, Int((km - 3) / (rep + jog))))
        let speed = long ? pace.threshold : pace.interval
        let target = format.pace(speed), jogMinutes = long ? 3 : 2
        let shape = [Stretch(3, 0.34)] + (0 ..< count).flatMap { _ in [Stretch(long ? 3 : 2, long ? 0.78 : 0.94), Stretch(1, 0.2)] } + [Stretch(2, 0.34)]
        return run(.quality, "\(count) × \(Int(rep)) km " + (long ? "at threshold" : "intervals"), km: km,
                   target: "\(target), then \(jogMinutes) min easy jog",
                   why: long
                       ? "Longer repeats at the pace you could hold for an hour. This is the session closest to marathon fitness."
                       : "Repeats at this pace raise your ceiling, so goal pace takes less out of you.",
                   steps: [Step("Warm-up " + format.distance(2), easyPace), Step("\(count) × \(Int(rep)) km", target),
                           Step("Jog between reps", "\(jogMinutes) min, very easy"), Step("Easy to finish", easyPace)],
                   shape: shape, guide: .hard,
                   watch: WatchWorkout(
                       warmup: .init(name: "Warm-up", goal: .km(2), pace: pace.easy),
                       blocks: [.init(times: count, parts: [
                           .init(name: long ? "Threshold" : "Fast", goal: .km(rep), pace: around(speed)),
                           .init(name: "Easy jog", goal: .seconds(Double(jogMinutes) * 60), isRecovery: true),
                       ])],
                       cooldown: .init(name: "Easy to finish", goal: .km(max(0.5, km - 2 - Double(count) * (rep + jog))), pace: pace.easy)))
    }

    private func hills(_ km: Double) -> Session {
        // Eight climbs and the way back down are about 2.4 km.
        let warmup = km <= 6 ? 2.0 : 3.0
        return run(.quality, "Hills", km: km, target: "8 × 45 s uphill, strong but smooth",
                   why: "Hills build leg strength with less impact than flat speed work, which is what you need this early in the plan.",
                   steps: [Step("Warm-up " + format.distance(warmup), easyPace), Step("8 × 45 s uphill", "Hard effort, walk back down"), Step("Easy to finish", easyPace)],
                   shape: [Stretch(4, 0.34)] + (0 ..< 8).flatMap { _ in [Stretch(1, 0.92), Stretch(1, 0.2)] } + [Stretch(3, 0.34)],
                   guide: .hard,
                   watch: WatchWorkout(
                       warmup: .init(name: "Warm-up", goal: .km(warmup), pace: pace.easy),
                       blocks: [.init(times: 8, parts: [
                           .init(name: "Uphill", goal: .seconds(45)),
                           .init(name: "Walk back down", goal: .seconds(90), isRecovery: true),
                       ])],
                       cooldown: .init(name: "Easy to finish", goal: .km(max(0.5, km - warmup - 2.4)), pace: pace.easy)))
    }

    private func goalPace() -> Session {
        let km = max(5, (rest * share(.goalPace)).rounded()), fast = km - 3
        return run(.goalPace, "Goal-pace run", km: km, target: format.distance(fast) + " at " + format.pace(pace.goal),
                   why: "Practicing race pace now means you will recognize it on the day and not start too fast.",
                   steps: [Step("Warm-up " + format.distance(2), easyPace), Step(format.distance(fast), "Goal pace, " + format.pace(pace.goal)),
                           Step("Cool-down " + format.distance(1), easyPace)],
                   shape: [Stretch(2, 0.34), Stretch(max(2, fast), 0.62), Stretch(1, 0.34)], guide: .goal,
                   watch: WatchWorkout(
                       warmup: .init(name: "Warm-up", goal: .km(2), pace: pace.easy),
                       blocks: [.init(times: 1, parts: [.init(name: "Goal pace", goal: .km(fast), pace: around(pace.goal))])],
                       cooldown: .init(name: "Cool-down", goal: .km(1), pace: pace.easy)))
    }

    func race() -> Session {
        let km = settings.distance.km, race = RacePlan(plan: plan, target: settings.target, on: day)
        var session = run(.long, settings.distance.name, km: km, target: "Goal pace " + format.pace(race.pace),
                          why: "You have done the work. Start slower than feels right.",
                          steps: race.splits.map { Step($0.name, $0.paceText) }, shape: [Stretch(1, 0.7)], guide: .race,
                          watch: WatchWorkout(blocks: [.init(times: 1, parts: race.splits.map {
                              .init(name: $0.name, goal: .km($0.to - $0.from), pace: around($0.pace))
                          })]))
        session.isRace = true
        session.minutes = minutes(km, at: race.pace)
        return session
    }

    /// Five seconds either way.
    private func around(_ pace: Double) -> ClosedRange<Double> { pace - 5 ... pace + 5 }

    private func easyWatch(_ km: Double, gels: Bool, fast: Double = 0) -> WatchWorkout {
        if walks {
            let rounds = max(1, Int((km * pace.easyAverage / 300).rounded()))
            // Every sixth round is half an hour, the time for a gel.
            let run = WatchWorkout.Part(name: "Run", goal: .seconds(240), pace: pace.easy)
            let walk = WatchWorkout.Part(name: "Walk", goal: .seconds(60), isRecovery: true)
            guard gels, rounds > 6 else { return WatchWorkout(blocks: [.init(times: rounds, parts: [run, walk])]) }
            var gelWalk = walk
            gelWalk.name = "Walk, take a gel"
            var blocks: [WatchWorkout.Block] = []
            var left = rounds
            while left > 6 {
                blocks += [.init(times: 5, parts: [run, walk]), .init(times: 1, parts: [run, gelWalk])]
                left -= 6
            }
            blocks.append(.init(times: left, parts: [run, walk]))
            return WatchWorkout(blocks: blocks)
        }

        var parts: [WatchWorkout.Part] = []
        var stretches = [("Easy", km - fast, pace.easy, pace.easyAverage)]
        if fast > 0 { stretches.append(("Goal pace", fast, around(pace.goal), pace.goal)) }
        var untilGel = gels ? 1800.0 : .infinity
        let gelKm = 0.2
        for (name, length, range, speed) in stretches {
            var left = length
            while left * speed > untilGel + 300 {
                let part = (untilGel / speed * 10).rounded() / 10
                parts.append(.init(name: name, goal: .km(part), pace: range))
                parts.append(.init(name: "Take a gel", goal: .km(gelKm), isRecovery: true))
                left -= part + gelKm
                untilGel = 1800
            }
            parts.append(.init(name: name, goal: .km((left * 10).rounded() / 10), pace: range))
            untilGel -= left * speed
            untilGel = max(untilGel, 300)
        }
        return WatchWorkout(blocks: [.init(times: 1, parts: parts)])
    }

    // MARK: Strength, core and yoga

    private func strength() -> Session {
        let gym = settings.kit == .gym, heavy = phase == .build || phase == .peak
        let (title, minutes, sets, why) = switch phase {
        case .base: ("Strength: foundation", 40, 3, "Learn the moves and build tolerance before any heavy work.")
        case .build: ("Strength: heavy", 45, 4, "Fewer reps, more load. This is the kind of strength work linked to better running economy.")
        case .peak: ("Strength: keep it", 30, 2, "Just enough to hold on to your strength while running peaks.")
        case .taper: ("Strength: light primer", 20, 2, "Short and easy, so you arrive fresh.")
        }
        let cue = gym
            ? (heavy ? "Heavy: stop with 2 good reps left" : "Moderate: stop with 3 good reps left")
            : (heavy ? "Add load and lower for 3 seconds" : "Slow and steady, own the balance")
        let names = gym
            ? ["Back squat", "Romanian deadlift", "Standing calf raise", "Dumbbell row", "Step-up"]
            : ["Split squat, rear foot up", "Single-leg deadlift", "Single-leg calf raise", "Backpack row", "Step-up"]
        var exercises = names.map { Exercise(name: $0, cue: cue, sets: sets, amount: heavy ? "5 reps" : "10 reps") }
        let extra: (String, String)? = switch settings.injury {
        case .none: nil
        case .calf: ("Bent-knee calf raise", "Slow up, slower down. For your calf and shin history")
        case .knee: ("Wall sit", "Hold still, no pain. For your knee history")
        case .hip: ("Side-lying leg raise", "Slow, hips stacked. For your hip history")
        }
        if let extra {
            exercises.append(Exercise(name: extra.0, cue: extra.1, sets: 2, amount: settings.injury == .knee ? "30 s" : "12 reps"))
        }
        return other(.strength, title, minutes: minutes, why: why, exercises: exercises, guide: .strength)
    }

    private func core() -> Session {
        other(.core, "Core", minutes: 15, why: "Holds your form together late in a long run.", exercises: [
            Exercise(name: "Dead bug", cue: "Lower back stays on the floor", sets: 2, amount: "10 reps"),
            Exercise(name: "Side plank", cue: "Each side", sets: 2, amount: "30 s"),
            Exercise(name: "Glute bridge march", cue: "Hips stay level", sets: 2, amount: "12 reps"),
            Exercise(name: "Bird dog", cue: "Slow, no twisting", sets: 2, amount: "8 reps"),
        ], guide: .core)
    }

    func yoga(_ kind: Int) -> Session {
        switch kind {
        case 0:
            other(.yoga, "Yoga: long-run reset", minutes: 25, why: "Loosens what the long run tightened. Nothing should feel like work.", steps: [
                Step("Child’s pose", "2 min"), Step("Low lunge, each side", "2 min"), Step("Pigeon, each side", "3 min"),
                Step("Seated forward fold", "3 min"), Step("Supine twist, each side", "2 min"), Step("Legs up the wall", "5 min"),
            ], guide: .yoga)
        case 1:
            other(.yoga, "Mobility: hips and ankles", minutes: 15, why: week == plan.weekCount - 1 || plan.raceDay - day == 1 ? "A light tune-up before the race." : "A light tune-up before the long run.", steps: [
                Step("Ankle rocks, each side", "1 min"), Step("Hip circles, each side", "1 min"), Step("World’s greatest stretch", "3 min"),
                Step("Deep squat hold", "2 min"), Step("Calf stretch, each side", "2 min"),
            ], guide: .yoga)
        default:
            other(.yoga, "Yoga: wind-down", minutes: 20, why: "Slow breathing and long holds for an evening at home.", steps: [
                Step("Cat-cow", "2 min"), Step("Lizard, each side", "2 min"), Step("Half split, each side", "2 min"),
                Step("Reclined butterfly", "4 min"), Step("Rest", "4 min"),
            ], guide: .yoga)
        }
    }

    func gentle() -> Session {
        other(.gentle, "Gentle mobility only", minutes: 10, why: "Only what is pain-free. Skip it if it is not.",
              steps: [Step("Easy breathing", "2 min"), Step("Pain-free movement", "8 min")], guide: .gentle)
    }
}
