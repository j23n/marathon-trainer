import Foundation
import Testing
@testable import TrainerCore

private let start = Day(year: 2026, month: 12, day: 28)

private func trainer(day: Int = 0, _ change: (inout PlanSettings) -> Void = { _ in }, log: (inout TrainingLog) -> Void = { _ in }) -> Trainer {
    var made = TrainingLog()
    log(&made)
    return Trainer(settings(change), log: made, today: start + day)
}

private func run(_ day: Int, km: Double, pace: Double = 380, id: String? = nil) -> RecordedWorkout {
    RecordedWorkout(id: UUID(), activity: .run, day: start + day, seconds: km * pace, km: km, sessionID: id)
}

struct CheckInTests {
    @Test func nothingChangesUntilAccepted() {
        let coach = trainer(day: 1)
        let planned = coach.sessions(on: start + 1)
        let proposal = coach.proposal(for: .tired, on: start + 1)
        #expect(planned.first?.title == "Hills")
        #expect(proposal?.instead.first?.hasPrefix("Easy run, 4 km") == true)
        #expect(coach.sessions(on: start + 1) == planned)
    }

    @Test func painStopsRunning() {
        let coach = trainer(day: 1, log: { $0.feelings[start.number + 1] = .pain })
        #expect(coach.sessions(on: start + 1).allSatisfy { $0.activity == .yoga })
        #expect(coach.mood(on: start + 1) == .ache)
    }

    @Test func painComesUpAgainTheNextDay() {
        #expect(trainer(day: 2, log: { $0.feelings[start.number + 1] = .pain }).openComplaint != nil)
        #expect(trainer(day: 2, log: { $0.feelings = [start.number + 1: .pain, start.number + 2: .good] }).openComplaint == nil)
    }

    @Test func whatIsDoneStays() {
        var coach = trainer(day: 1)
        let hills = coach.sessions(on: start + 1)[0]
        coach.log.completions[hills.id] = Completion(hills)
        coach.log.feelings[start.number + 1] = .pain
        #expect(coach.sessions(on: start + 1).first == hills)
    }
}

struct HealthTests {
    @Test func aRunTicksItsSessionOff() {
        var coach = trainer(day: 1)
        #expect(coach.take([run(1, km: 6.1)]) == ["0-1-q"])
        #expect(coach.log.completions["0-1-q"]?.km == 6)
        #expect(coach.doneKm(0) == 6.1)
    }

    @Test func aShortOneDoesNot() {
        var coach = trainer(day: 1)
        #expect(coach.take([run(1, km: 1)]).isEmpty)
    }

    @Test func twiceIsOnce() {
        var coach = trainer(day: 1)
        let workout = run(1, km: 6)
        _ = coach.take([workout])
        #expect(coach.take([workout]).isEmpty)
        #expect(coach.doneKm(0) == 6)
    }

    @Test func anUntickedRunStaysOpen() {
        var coach = trainer(day: 1)
        let workout = run(1, km: 6)
        coach.log.ignored.insert(workout.id)
        #expect(coach.take([workout]).isEmpty)
    }

    @Test func handTickedRunsGetTheirRecording() {
        var coach = trainer(day: 1)
        let hills = coach.sessions(on: start + 1)[0]
        coach.log.completions[hills.id] = Completion(hills)
        #expect(coach.doneKm(0) == 6)
        #expect(coach.take([run(1, km: 6.2)]).isEmpty)
        coach.attach()
        #expect(coach.log.completions[hills.id]?.workoutID != nil)
        #expect(coach.doneKm(0) == 6.2)
    }

    @Test func oneRecordingBelongsToOneSession() {
        // An ache turns strength and core into yoga, so one day can hold several sessions of the same kind.
        var coach = trainer(day: 1)
        let yoga = coach.plan.week(0).joined().first { $0.activity == .yoga }!
        coach.log.completions = ["0-1-s": Completion(yoga), "0-1-c": Completion(yoga)]
        let workout = RecordedWorkout(id: UUID(), activity: .yoga, day: yoga.day, seconds: 1200)
        coach.log.workouts = [workout.id: workout]
        coach.attach()
        #expect(coach.log.completions.values.compactMap(\.workoutID) == [workout.id])
    }

    @Test func bodyReport() {
        var nights = [Day: Double](), pulses = [Day: Double]()
        for back in 1 ... 10 { nights[start - back] = 7; pulses[start - back] = 52 }
        nights[start] = 8
        pulses[start] = 60
        let report = BodyReport(nights: nights, pulses: pulses, today: start)
        #expect(report.sleep?.verdict == .more)
        #expect(report.pulse?.text == "Higher than usual")
        #expect(BodyReport(nights: [:], pulses: [:], today: start).isEmpty)
    }
}

struct ReviewTests {
    private func finish(_ coach: inout Trainer, week: Int, _ include: (Session) -> Bool, effort: Int? = nil) {
        for session in coach.plan.week(week).joined() where include(session) {
            var completion = Completion(session)
            completion.effort = effort
            coach.log.completions[session.id] = completion
        }
    }

    @Test func skippedStrengthGetsFewer() {
        var coach = trainer(day: 7)
        finish(&coach, week: 0) { $0.activity == .run }
        let review = coach.review(0)
        #expect(review.done[.run] == 1)
        #expect(review.done[.strength] == 0)
        #expect(review.suggestion == .strength(1, from: 2))
    }

    @Test func aLostWeekStepsBackInGently() {
        let suggestion = trainer(day: 7).review(0).suggestion
        guard case .easierNextWeek = suggestion else { Issue.record("\(String(describing: suggestion))"); return }
    }

    @Test func hardRunsSlowThePaces() {
        var coach = trainer(day: 7)
        finish(&coach, week: 0, { _ in true }, effort: 10)
        guard case let .slowerPaces(effort) = coach.review(0).suggestion else { Issue.record("no suggestion"); return }
        #expect(effort.seconds > 3120)
    }

    @Test func aFasterRunMovesTheEstimate() {
        var coach = trainer(day: 7)
        finish(&coach, week: 0) { _ in true }
        #expect(coach.estimates.count == 2)
        #expect(coach.estimates[0].middle == coach.estimates[1].middle)
        coach.log.workouts = [:]
        _ = coach.take([run(6, km: 10, pace: 290)])
        #expect(coach.estimates[1].middle < coach.estimates[0].middle)
        guard case .newBest = coach.review(0).suggestion else { Issue.record("no new best"); return }
    }

    @Test func aGoodWeekNeedsNothing() {
        var coach = trainer(day: 7)
        finish(&coach, week: 0) { _ in true }
        #expect(coach.review(0).suggestion == nil)
    }
}

struct ReminderTests {
    @Test func aDayAhead() {
        let all = trainer(day: 1).reminders(days: 14, minutes: 6 * 60)
        #expect(all.first?.title == "Hills, 6 km, about 40 min")
        #expect(all.first?.body.hasPrefix("Hills build leg strength") == true)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.count <= 60)
    }

    @Test func theFirstMorningIsPlannedBeforeTheStart() {
        let all = Trainer(settings(), log: TrainingLog(), today: today).reminders(days: 14, minutes: 21 * 60)
        #expect(all.first?.day == start)
    }

    @Test func nothingInThePast() {
        let all = trainer(day: 1).reminders(days: 1, minutes: 12 * 60)
        #expect(all.map(\.id) == ["evening-\(start.number + 1)"])
    }

    @Test func doneMeansQuiet() {
        var coach = trainer(day: 1)
        for session in coach.sessions(on: start + 1) { coach.log.completions[session.id] = Completion(session) }
        #expect(coach.reminders(days: 1, minutes: 0).isEmpty)
    }

    @Test func offMeansOff() {
        let all = trainer(day: 1) { $0.reminders.daily = false; $0.reminders.evening = false; $0.reminders.beforeLongRun = false }
        #expect(all.reminders(days: 14, minutes: 0).isEmpty)
    }
}
