#if DEBUG
import Foundation
import TrainerCore

/// Made-up plans for pictures and checks. Launch with `-demo 57` to be on the 58th day of a plan, or `-setup`
/// for an empty app, with `-backup` for one that finds a plan in iCloud.
/// `-finished` shows the race's page on a day after it, and `-settings` opens the settings. `-step 2` starts the setup at its third page.
/// `-beginner` makes it a plan without a target. `-ran 60` makes every run 60% of its planned distance. `-done` finishes the day's sessions too.
/// `-missed` leaves the day before open. `-run` opens the day's run, and `-review` the page after it, which needs `-done`. `-end` shows the end of the settings and the setup's pages.
/// Nothing is read from or written to Health, the Watch or reminders.
enum Demo {
    static func model() -> AppModel? {
        let arguments = ProcessInfo.processInfo.arguments
        let folder = URL.temporaryDirectory.appending(path: "Demo-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "demo") ?? .standard
        defaults.removePersistentDomain(forName: "demo")
        if arguments.contains("-setup") {
            return AppModel(storage: Storage(folder: folder), defaults: defaults, isConnected: false, cloud: arguments.contains("-backup") ? cloud() : nil, clock: { Day(year: 2026, month: 12, day: 26).date(minutes: 480) })
        }
        guard let index = arguments.firstIndex(of: "-demo"), index + 1 < arguments.count, let offset = Int(arguments[index + 1]) else { return nil }
        let start = Day(year: 2026, month: 12, day: 28)
        var settings = PlanSettings(raceDay: Day(year: 2027, month: 4, day: 25), today: start)
        settings.name = "Alex"
        settings.setPace(PaceChoice(easy: 400, target: 360, isBeginner: arguments.contains("-beginner")), from: nil)
        let today = start + offset
        let trainer = trained(settings, start: start, offset: offset)
        let storage = Storage(folder: folder)
        try? storage.save(.init(settings: settings, log: trainer.log))
        let model = AppModel(storage: storage, defaults: defaults, isConnected: false, clock: { today.date(minutes: 480) })
        var nights: [Day: Double] = [:], pulses: [Day: Double] = [:]
        for back in 0 ..< 20 {
            nights[today - back] = back == 0 ? 7.6 : 6.6 + Double(back * 7 % 5) * 0.25
            pulses[today - back] = 52 + Double(back * 3 % 4)
        }
        model.show(BodyReport(nights: nights, pulses: pulses, today: today))
        if let run = trainer.sessions(on: today).first(where: { $0.activity == .run }) {
            if arguments.contains("-run") { model.link = .session(run.id) }
            if arguments.contains("-review") { model.link = .review(run.id) }
        }
        if arguments.contains("-finished") { model.shownDay = settings.raceDay }
        for (name, tab) in [("plan", AppModel.Tab.plan), ("progress", .progress), ("race", .race)] where arguments.contains("-" + name) { model.tab = tab }
        return model
    }

    /// iCloud with a plan that is five weeks in.
    private static func cloud() -> MemoryCloud {
        let start = Day(year: 2026, month: 11, day: 23), today = start + 33
        let settings = PlanSettings(raceDay: Day(year: 2027, month: 4, day: 11), today: start)
        let store = MemoryCloud()
        try? CloudBackup(store: store).save(Backup(of: UUID(), settings, log: trained(settings, start: start, offset: 33).log, saved: (today - 1).date(minutes: 1200)))
        return store
    }

    /// A plan with most of its sessions done.
    private static func trained(_ settings: PlanSettings, start: Day, offset: Int) -> Trainer {
        let arguments = ProcessInfo.processInfo.arguments
        var share = 1.0
        if let index = arguments.firstIndex(of: "-ran"), index + 1 < arguments.count, let percent = Double(arguments[index + 1]) { share = percent / 100 }
        var log = TrainingLog()
        log.zones = HeartZones(starts: [132, 146, 159, 172])
        for day in 0 ..< max(0, arguments.contains("-done") ? offset + 1 : offset) {
            // The plan follows the runs before each day, as it does in real life.
            let trainer = Trainer(settings, log: log, today: start + day)
            for (place, session) in trainer.sessions(on: start + day).enumerated() {
                if day == offset - 1, arguments.contains("-missed") { continue }
                // Skips about a third of the strength and core work.
                if session.activity == .strength || session.activity == .core, (day + place) % 3 == 0 { continue }
                var done = Completion(session)
                if let km = session.km.map({ $0 * share }), let aim = done.aim {
                    // A little faster every week, and much faster on the hard days.
                    let easy = 400 - Double(day) * 0.35, isFast = [.threshold, .race].contains(session.badge)
                    let effort = min(10, max(1, aim + [0, 1, 0, -1][day % 4]))
                    let pace = session.isRace ? 326 : isFast ? easy - 82 : easy, beats = isFast ? 166.0 : 139
                    let parts = [SteadyPart](repeating: SteadyPart(beats: beats, seconds: 180, km: 180 / pace), count: min(20, Int(km * pace / 180)))
                    let run = RecordedWorkout(id: UUID(), activity: .run, day: start + day, seconds: km * pace, km: km + 0.1,
                                              averagePulse: isFast ? 158 : 141, peakPulse: 171, calories: km * 70, elevation: km * 5.3, effort: effort, steady: parts)
                    log.workouts[run.id] = run
                    done.workoutID = run.id
                } else if day % 9 != 4 {
                    // The rest was ticked off by hand.
                    let (minutes, burn, pulse): (Double, Double, Double) = switch session.activity {
                    case .strength: (41, 6.1, 112)
                    case .core: (13, 5.2, 104)
                    default: (25, 3.1, 81)
                    }
                    let seconds = minutes * 60 + Double(day * 37 % 190)
                    let workout = RecordedWorkout(id: UUID(), activity: session.activity, day: start + day, seconds: seconds, averagePulse: pulse, calories: seconds / 60 * burn)
                    log.workouts[workout.id] = workout
                    done.workoutID = workout.id
                }
                log.completions[session.id] = done
            }
        }
        return Trainer(settings, log: log, today: start + offset)
    }

    static var opensSettings: Bool { ProcessInfo.processInfo.arguments.contains("-settings") }
    static var showsEnd: Bool { ProcessInfo.processInfo.arguments.contains("-end") }

    /// The setup's page to start with.
    static var step: Int {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-step").flatMap { $0 + 1 < arguments.count ? Int(arguments[$0 + 1]) : nil } ?? 0
    }

    static let pulse: [(minute: Double, beats: Double)] = (0 ..< 90).map { step in
        let minute = Double(step) * 0.45, warm = min(1, minute / 5)
        return (minute, 100 + warm * 35 + (minute > 12 && minute < 32 && step % 10 < 4 ? 28 : 0) + sin(Double(step) * 1.9) * 2)
    }
}
#endif
