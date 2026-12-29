import Foundation
import Testing
@testable import TrainerCore

struct BackupTests {
    private let start = Day(year: 2026, month: 12, day: 28)
    private var settings: PlanSettings {
        var made = PlanSettings(raceDay: Day(year: 2027, month: 4, day: 25), today: start)
        made.name = "Alex"
        return made
    }

    @Test func nothingAboutTheBodyIsInIt() throws {
        var log = TrainingLog()
        log.feelings[start.number] = .pain
        let run = RecordedWorkout(id: UUID(), activity: .run, day: start, seconds: 1801, km: 5.25, averagePulse: 143, peakPulse: 171, calories: 417, elevation: 63, effort: 9, steady: [SteadyPart(beats: 141, seconds: 180, km: 0.5)])
        log.workouts[run.id] = run
        log.zones = HeartZones(starts: [131, 145, 158, 171])
        let data = try JSONEncoder().encode(Backup(of: UUID(), settings, log: log, saved: .now))
        let text = String(decoding: data, as: UTF8.self)
        for secret in ["Alex", "pain", "effort", "averagePulse", "peakPulse", "calories", "elevation", "5.25", "zones", "131", "steady", "beats"] { #expect(!text.contains(secret), "\(secret)") }
    }

    @Test func aRebuiltPlanComesBackRebuilt() {
        var log = TrainingLog()
        log.rebuilds[2] = Rebuild(weeklyKm: 18, longKm: 7)
        let made = Backup(of: UUID(), settings, log: log, saved: .now)
        let restored = Trainer(made.settings(name: "Alex"), log: made.log, today: start + 14)
        let before = Trainer(settings, log: log, today: start + 14)
        #expect((0 ..< before.plan.weekCount).allSatisfy { restored.plan.week($0) == before.plan.week($0) })
        #expect(restored.plan.km(2) != TrainingPlan(settings).km(2))
    }

    @Test func thePlanAndWhatWasDoneComeBack() throws {
        var trainer = Trainer(settings, log: TrainingLog(), today: start + 1)
        let run = try #require(trainer.sessions(on: start + 1).first)
        let recording = RecordedWorkout(id: UUID(), activity: .run, day: start + 1, seconds: 2400, km: run.km.map { $0 + 0.2 })
        #expect(trainer.take([recording]) == [run.id])
        trainer.log.completions[run.id]?.effort = 7
        let made = Backup(of: UUID(), trainer.settings, log: trainer.log, saved: .now)
        let backup = try JSONDecoder().decode(Backup.self, from: JSONEncoder().encode(made))

        var back = Trainer(backup.settings(name: "Alex"), log: backup.log, today: start + 1)
        #expect(back.settings == trainer.settings)
        #expect(back.log.completions == trainer.log.completions)
        // Until Apple Health is read again, the run counts as planned.
        #expect(back.log.km(from: start, through: start + 1) == run.km)
        #expect(back.take([recording]).isEmpty)
        #expect(back.log == trainer.log)
    }

    /// iCloud's key-value store holds 1 MB for each app, and an unreadable backup can take up a second copy's room.
    @Test func aLongPlanFits() throws {
        var made = PlanSettings(raceDay: start + 7 * 40 - 1, today: start)
        made.plan = .time
        made.setMix(Mix.limits, from: nil)
        var trainer = Trainer(made, log: TrainingLog(), today: start + 7 * 40)
        for day in 0 ..< 7 * 40 {
            for session in trainer.sessions(on: start + day) {
                trainer.log.completions[session.id] = Completion(session, workoutID: UUID())
                trainer.log.watchRuns[UUID()] = session.id
                trainer.log.sent.insert(session.id)
            }
        }
        let size = try JSONEncoder().encode(Backup(of: UUID(), made, log: trainer.log, saved: .now)).count
        #expect(size < 500_000)
    }
}
