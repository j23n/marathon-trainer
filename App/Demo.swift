#if DEBUG
import Foundation
import TrainerCore

/// Made-up plans for pictures and checks. Launch with `-demo 57` to be on the 58th day of a plan, or `-setup`
/// for an empty app, with `-backup` for one that finds a plan in iCloud.
/// `-ran 60` makes every run 60% of its planned distance. Nothing is read from or written to Health, the Watch or reminders.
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
        var settings = PlanSettings(raceDay: Day(year: 2027, month: 4, day: 25), today: start - 2)
        settings.name = "Alex"
        settings.setEffort(Effort(.tenK, seconds: 3120), from: nil)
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
        var trainer = Trainer(settings, log: TrainingLog(), today: start + offset)
        for day in 0 ..< max(0, offset) {
            for (place, session) in trainer.sessions(on: start + day).enumerated() {
                // Skips about a third of the strength and core work.
                if session.activity == .strength || session.activity == .core, (day + place) % 3 == 0 { continue }
                var done = Completion(session)
                done.effort = min(10, max(1, done.aim + [0, 1, 0, -1][day % 4]))
                if let km = session.km.map({ $0 * share }) {
                    let pace = 372.0 - Double(day) * 0.35
                    let run = RecordedWorkout(id: UUID(), activity: .run, day: start + day, seconds: km * (session.role == .goalPace ? pace - 65 : pace), km: km + 0.1, averagePulse: 144, peakPulse: 171)
                    trainer.log.workouts[run.id] = run
                    done.workoutID = run.id
                }
                trainer.log.completions[session.id] = done
            }
        }
        return trainer
    }

    static let pulse: [(minute: Double, beats: Double)] = (0 ..< 90).map { step in
        let minute = Double(step) * 0.45, warm = min(1, minute / 5)
        return (minute, 100 + warm * 35 + (minute > 12 && minute < 32 && step % 10 < 4 ? 28 : 0) + sin(Double(step) * 1.9) * 2)
    }
}
#endif
