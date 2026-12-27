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

struct RebuildTests {
    /// Eight weeks to a half marathon from 15 km a week, after some weeks that were run at a share of the plan.
    private func coach(weeks: Int = 2, share: Double, change: (inout PlanSettings) -> Void = { _ in }, log: (inout TrainingLog) -> Void = { _ in }) -> Trainer {
        var coach = trainer(day: weeks * 7, { $0.distance = .half; $0.weeklyKm = 15; $0.raceDay = start + 55; change(&$0) }, log: log)
        for week in 0 ..< weeks {
            for session in coach.plan.week(week).joined() {
                guard let km = session.km else { coach.log.completions[session.id] = Completion(session); continue }
                guard share > 0 else { continue }
                let workout = run(session.day - start, km: km * share, pace: 420)
                coach.log.workouts[workout.id] = workout
                coach.log.completions[session.id] = Completion(session, workoutID: workout.id)
            }
        }
        return coach
    }

    private func accepted(_ coach: Trainer) -> Trainer? {
        guard case let .rebuild(base, _) = coach.review(1).suggestion else { return nil }
        var log = coach.log
        log.rebuilds[2] = base
        return Trainer(coach.settings, log: log, today: coach.today)
    }

    @Test func runningLessGoesOnFromThere() throws {
        let before = coach(share: 0.6), after = try #require(accepted(before))
        #expect(before.plan.longKm(2) == 12)
        // The longest run was 60% of 9 km, and the next is one step of at most 4 km past it.
        #expect(after.plan.longKm(2) == 9)
        #expect(after.plan.volume(2) < before.plan.volume(2))
        #expect(after.plan.peakLong >= 16)
        // What's behind stays as it was.
        for week in 0 ..< 2 { #expect(after.plan.week(week) == before.plan.week(week)) }
        #expect(after.plan.sessions(on: after.plan.raceDay).first?.isRace == true)
    }

    @Test func runningMoreStartsHigher() throws {
        let before = coach(share: 1.4), after = try #require(accepted(before))
        #expect(after.plan.longKm(2) > before.plan.longKm(2))
        #expect(after.plan.volume(2) > before.plan.volume(2))
        #expect(after.plan.peakLong == before.plan.peakLong)
    }

    @Test func theOfferSaysWhatChanges() {
        let text = coach(share: 0.6).review(1).suggestion?.text ?? ""
        #expect(text.contains("a long run of 9 km instead of 12 km"))
        #expect(text.contains("raises your risk of injury"))
    }

    @Test func runningAsPlannedChangesNothing() {
        for share in [0.9, 1, 1.15] {
            if case .rebuild = coach(share: share).review(1).suggestion { Issue.record("offered at \(share)") }
        }
    }

    @Test func oneWeekIsNotEnough() {
        if case .rebuild = coach(weeks: 1, share: 0.6).review(0).suggestion { Issue.record("offered after one week") }
    }

    /// The offer is stored and backed up, so it mustn't hold what Apple Health recorded to the meter.
    @Test func anOfferHoldsWholeKilometers() throws {
        for share in [0.63, 1.37] {
            guard case let .rebuild(base, _) = coach(share: share).review(1).suggestion else { Issue.record("no offer at \(share)"); continue }
            #expect(base.weeklyKm == base.weeklyKm.rounded() && base.longKm == base.longKm.rounded())
        }
    }

    @Test func aLostWeekAfterAGoodOneOnlyMakesTheNextEasier() {
        var ill = coach(weeks: 1, share: 1)
        ill = Trainer(ill.settings, log: ill.log, today: start + 14)
        guard case .easierNextWeek = ill.review(1).suggestion else { Issue.record("\(String(describing: ill.review(1).suggestion))"); return }
    }

    @Test func moreIsNoGoodSignWhenItHurts() {
        #expect(accepted(coach(share: 1.4, log: { $0.feelings[start.number + 9] = .ache })) == nil)
    }

    @Test func missedLongRunsAloneCount() throws {
        var before = coach(share: 1)
        for week in 0 ..< 2 {
            let long = try #require(before.plan.week(week).joined().first { $0.role == .long })
            let id = try #require(before.log.completions[long.id]?.workoutID)
            before.log.workouts[id] = nil
            before.log.completions[long.id] = nil
            // The distance was made up in short runs.
            for day in [0, 5] {
                let extra = run(week * 7 + day, km: 5)
                before.log.workouts[extra.id] = extra
            }
        }
        let after = try #require(accepted(before))
        #expect(after.plan.longKm(2) < before.plan.longKm(2))
        #expect(abs(after.plan.volume(2) - before.plan.volume(2)) < 0.01)
    }

    @Test func twoWeeksOffStepBackByHalfAtMost() throws {
        let before = coach(share: 0), after = try #require(accepted(before))
        // It goes on from whole km.
        #expect(after.plan.volume(2) >= before.plan.volume(2) * 0.5 - 1)
        #expect(after.plan.longKm(2) <= 9)
    }

    @Test func itIsNotOfferedAgainRightAway() throws {
        var after = try #require(accepted(coach(share: 0.6)))
        after = Trainer(after.settings, log: after.log, today: start + 21)
        if case .rebuild = after.review(2).suggestion { Issue.record("offered a week after a rebuild") }
    }

    /// Whatever was run, a rebuilt plan grows in sensible steps and ends as before.
    @Test func everyRebuildStaysInBounds() {
        for distance in RaceDistance.allCases { for kind in PlanKind.allCases { for weekly in [10.0, 25, 60] { for week in 1 ..< 11 { for share in [0.3, 0.5, 1.5] {
            let chosen = settings { $0.distance = distance; $0.plan = kind; $0.weeklyKm = weekly; $0.raceDay = start + 14 * 7 - 1 }
            let old = TrainingPlan(chosen)
            let base = Rebuild(weeklyKm: old.fullVolume(week - 1) * share, longKm: old.fullLongKm(week - 1) * share)
            let plan = TrainingPlan(chosen, rebuilds: [week: base])
            #expect(plan.longStep >= 0 && plan.longStep <= 4)
            var longest = min(distance == .full ? 32 : 20, max(3, base.longKm))
            for next in week ..< plan.weekCount - 1 {
                #expect(plan.longKm(next) <= longest + plan.longStep + 1, "\(distance) \(kind) \(weekly) week \(week) \(share)")
                longest = max(longest, plan.longKm(next))
            }
            #expect(longest <= (distance == .full ? 32 : 20))
            #expect((0 ..< week).allSatisfy { plan.week($0) == old.week($0) })
        } } } } }
    }

    @Test func filesFromBeforeStillOpen() throws {
        var log = TrainingLog()
        log.easierWeeks = [3]
        log.rebuilds = [2: Rebuild(weeklyKm: 12, longKm: 7)]
        let data = try JSONEncoder().encode(log)
        #expect(try JSONDecoder().decode(TrainingLog.self, from: data) == log)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["rebuilds"] = nil
        let read = try JSONDecoder().decode(TrainingLog.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.rebuilds.isEmpty && read.easierWeeks == [3])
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
