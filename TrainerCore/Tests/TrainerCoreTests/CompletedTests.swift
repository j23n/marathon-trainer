import Foundation
import Testing
@testable import TrainerCore

private let start = Day(year: 2026, month: 12, day: 28)
private let km = TrainerCore.Formatter(.km)

private func workout(_ activity: Activity, day: Int, seconds: Double, km: Double? = nil, calories: Double? = nil, elevation: Double? = nil) -> RecordedWorkout {
    RecordedWorkout(id: UUID(), activity: activity, day: start + day, seconds: seconds, km: km, calories: calories, elevation: elevation)
}

struct CompletedTests {
    private func coach(day: Int, _ workouts: [RecordedWorkout]) -> Trainer {
        var made = Trainer(settings(), log: TrainingLog(), today: start + day)
        _ = made.take(workouts)
        return made
    }

    @Test func theNewestComesFirst() throws {
        // The second week's Tuesday run, the first week's run and core, and a run that belongs to no session.
        var made = coach(day: 8, [workout(.run, day: 1, seconds: 2400, km: 6.1, calories: 429, elevation: 32), workout(.run, day: 3, seconds: 1200, km: 3), workout(.run, day: 8, seconds: 2700, km: 7)])
        let core = try #require(made.sessions(on: start + 1).first { $0.activity == .core })
        made.log.completions[core.id] = Completion(core)
        let weeks = made.completedWeeks
        #expect(weeks.map(\.week) == [1, 0])
        #expect(weeks.map(\.km) == [7, 6.1])
        #expect(weeks[1].sessions.map(\.badge) == [.core, .hills])
        #expect(weeks[1].sessions.map { $0.text(km) } == ["Ticked off by hand", "6.1\u{A0}km · 40:00 · 429\u{A0}kcal · 32\u{A0}m"])
    }

    @Test func withoutARecordingARunCountsAsPlanned() throws {
        var made = coach(day: 1, [workout(.run, day: 1, seconds: 2400, km: 6.1)])
        // As after a backup, until Apple Health is read again.
        made.log.workouts = [:]
        let week = try #require(made.completedWeeks.first)
        #expect(week.km == 6)
        #expect(week.sessions.first?.text(km) == "Recorded in Apple Health")
    }

    @Test func aSessionBeforeTheStartIsInTheFirstWeek() throws {
        var made = Trainer(settings(), log: TrainingLog(), today: start - 1)
        let run = try #require(made.sessions(on: start + 1).first)
        let offer = try #require(made.bringForward(run))
        made.log.move(run.id, offer.move)
        let moved = try #require(made.session(id: run.id))
        made.log.completions[run.id] = Completion(moved)
        #expect(made.completedWeeks.map(\.week) == [0])
        #expect(made.completedWeeks[0].sessions.first?.completion.day == start - 1)
    }

    /// Changing the plan later leaves the pictures of finished sessions alone.
    @Test func aBadgeStays() throws {
        var made = coach(day: 1, [])
        let run = try #require(made.sessions(on: start + 1).first), eased = made.plan.adjusted([run], for: .tired)[0]
        made.log.completions[run.id] = Completion(eased)
        #expect(made.completedWeeks[0].sessions[0].badge == .easy)
        made.log.completions[run.id]?.badge = nil
        #expect(made.completedWeeks[0].sessions[0].badge == .hills)
    }

    /// Files from before badges were kept.
    @Test func anOlderLogStillOpens() throws {
        let made = coach(day: 1, [workout(.run, day: 1, seconds: 2400, km: 6.1)])
        let text = String(decoding: try JSONEncoder().encode(made.log), as: UTF8.self).replacingOccurrences(of: "\"badge\"", with: "\"unknown\"")
        let log = try JSONDecoder().decode(TrainingLog.self, from: Data(text.utf8))
        #expect(log.completions["0-1-q"]?.km == 6)
        #expect(log.completions["0-1-q"]?.badge == nil)
    }
}
