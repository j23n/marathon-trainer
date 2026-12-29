import Foundation
import Testing
@testable import TrainerCore

private let start = Day(year: 2026, month: 12, day: 28)

private func trainer(day: Int = 0, _ change: (inout PlanSettings) -> Void = { _ in }, log: (inout TrainingLog) -> Void = { _ in }) -> Trainer {
    var made = TrainingLog()
    log(&made)
    return Trainer(settings(change), log: made, today: start + day)
}

private func run(_ day: Int, km: Double, pace: Double = 380, effort: Int? = nil, id: String? = nil) -> RecordedWorkout {
    RecordedWorkout(id: UUID(), activity: .run, day: start + day, seconds: km * pace, km: km, effort: effort, sessionID: id)
}

struct CheckInTests {
    @Test func nothingChangesUntilAccepted() {
        let coach = trainer(day: 1)
        let planned = coach.sessions(on: start + 1)
        let proposal = coach.proposal(for: .tired, on: start + 1)
        #expect(planned.first?.title == "Hills")
        #expect(proposal?.instead == [Line(badge: .easy, text: "Easy run, 4 km"), Line(badge: .core, text: "Core, kept light")])
        #expect(proposal?.short == "Easy run, 4 km, instead of Hills.")
        #expect(coach.sessions(on: start + 1) == planned)
    }

    @Test func painStopsEverything() {
        let coach = trainer(day: 1, log: { $0.feelings[start.number + 1] = .pain })
        #expect(coach.sessions(on: start + 1).isEmpty)
        #expect(trainer(day: 1).proposal(for: .pain, on: start + 1)?.instead == [.rest])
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

    /// People can share only the last 30 days, and take back single kinds of data.
    @Test func whatHealthHoldsBackStays() {
        var early = run(1, km: 6), later = run(40, km: 9), gone = run(42, km: 5)
        early.calories = 420
        later.calories = 630
        gone.calories = 350
        var log = TrainingLog()
        log.workouts = [early.id: early, later.id: later, gone.id: gone]
        var seen = later
        seen.calories = nil
        seen.effort = 4
        log.replaceWorkouts(with: [seen, run(44, km: 7)])
        #expect(log.workouts.count == 3)
        #expect(log.workouts[early.id] == early)
        #expect(log.workouts[later.id]?.calories == 630)
        #expect(log.workouts[later.id]?.effort == 4)
        // Deleted in Health.
        #expect(log.workouts[gone.id] == nil)
        log.replaceWorkouts(with: [])
        #expect(log.workouts.count == 3)
    }

    @Test func strengthCountsFromFiveMinutes() {
        var coach = trainer(day: 2)
        let workout = { RecordedWorkout(id: UUID(), activity: .strength, day: start + 2, seconds: $0) }
        #expect(coach.take([workout(200)]).isEmpty)
        #expect(coach.take([workout(400)]) == ["0-2-s"])
    }

    @Test func aRatingFromTheWatchWins() throws {
        var coach = trainer(day: 1)
        let workout = run(1, km: 6, effort: 10)
        _ = coach.take([workout])
        coach.log.completions["0-1-q"]?.effort = 5
        let done = try #require(coach.log.completions["0-1-q"])
        #expect(coach.log.effort(of: done) == 10)
        #expect(coach.log.gap(of: done) == 2)
        #expect(coach.response(to: done)?.title == "Harder than I intended")
        #expect(coach.finished(done).body == "Effort 10 of 10, harder than I intended.")
        coach.log.workouts[workout.id]?.effort = nil
        #expect(coach.log.effort(of: done) == 5)
    }

    @Test func whatTheLastWeeksSay() throws {
        let runs = [run(0, km: 10, pace: 330), run(-3, km: 6, pace: 400), run(-9, km: 5, pace: 410), run(-60, km: 30)]
        let baseline = try #require(Baseline(runs, today: start))
        #expect(baseline.weeks == [0, 0, 0, 0, 0, 0, 5, 16])
        #expect(baseline.longestKm == 10)
        #expect(baseline.easyPace(for: .full) == 400)
        #expect(baseline.weeklyKm == 10.5)
        #expect(Baseline([run(-60, km: 30)], today: start) == nil)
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
    private func finish(_ log: inout TrainingLog, week: Int, _ include: (Session) -> Bool = { _ in true }) {
        for session in TrainingPlan(settings()).week(week).joined() where include(session) { log.completions[session.id] = Completion(session) }
    }

    @Test func skippedStrengthGetsFewer() {
        let review = trainer(day: 7, log: { finish(&$0, week: 0) { $0.activity == .run } }).review(0)
        #expect(review.done[.run] == 1)
        #expect(review.done[.strength] == 0)
        #expect(review.offer?.suggestion == .strength(1))
        #expect(review.offer?.changes == [.init(name: "Strength per week", from: "2", to: "1")])
    }

    @Test func otherTrainingCountsInSessions() {
        // Two of the three strength and core sessions, however long they are.
        let review = trainer(day: 7, log: { finish(&$0, week: 0) { $0.activity != .core } }).review(0)
        #expect(abs((review.done[.strength] ?? 0) - 2.0 / 3) < 0.001)
    }

    @Test func aLostWeekStepsBackInGently() {
        let offer = trainer(day: 7).review(0).offer
        #expect(offer?.suggestion == .easierWeek)
        #expect(offer?.changes.map(\.name) == ["This week", "Long run"])
    }

    @Test func aGoodWeekNeedsNothing() {
        let review = trainer(day: 7, log: { finish(&$0, week: 0) }).review(0)
        #expect(review.offer == nil)
        #expect(review.title == "Steady as planned")
    }

    @Test func theRangeClosesOnRaceDay() {
        let days = TrainingPlan(settings()).raceDay - start
        for day in [0, 7, 50, days, days + 5] {
            let points = trainer(day: day).estimates
            let widths = points.map { $0.high - $0.low }
            #expect(zip(widths, widths.dropFirst()).allSatisfy { $0 > $1 })
            #expect(points.allSatisfy { $0.middle == points[0].middle })
            #expect(points.last?.week == (day < days ? day / 7 : 17))
            #expect((widths.last == 0) == (day >= days))
        }
        // It narrows by the same amount every week.
        let widths = trainer(day: days).estimates.map { $0.high - $0.low }
        #expect(abs(widths[0] - widths[1] - (widths[9] - widths[10])) < 0.001)
    }
}

struct TargetPaceTests {
    /// Runs on some days, each with a pace, and an effort above or below what was planned.
    private func coach(day: Int, gaps: [Int] = [], runs: [RecordedWorkout] = [], _ change: (inout PlanSettings) -> Void = { _ in }, log: (inout TrainingLog) -> Void = { _ in }) -> Trainer {
        trainer(day: day, change) { made in
            let sessions = (0 ..< 4).flatMap { TrainingPlan(settings()).week($0).joined() }.filter { $0.activity == .run }
            for (session, gap) in zip(sessions, gaps) {
                var done = Completion(session)
                done.effort = (done.aim ?? 0) + gap
                made.completions[session.id] = done
            }
            for run in runs { made.workouts[run.id] = run }
            log(&made)
        }
    }

    private func goals(_ coach: Trainer) -> [Double] { coach.estimates.map { ($0.middle / 42.195).rounded() } }

    @Test func twoHardRunsSlowItDown() throws {
        let made = coach(day: 7, gaps: [0, 0, 2, 2])
        let move = try #require(made.targetMove(after: 0))
        #expect(move.to.goal > (move.from?.goal ?? 0))
        #expect(made.review(0).title == "A little slower for now")
        #expect(made.pace?.goal == move.to.goal)
        #expect(made.plan.pace(on: start + 6)?.goal == move.from?.goal)
        #expect(coach(day: 7, gaps: [2, 2, 0, 2]).targetMoves.isEmpty)
        // The same two runs count once.
        #expect(coach(day: 21, gaps: [0, 0, 2, 2]).targetMoves.count == 1)
    }

    @Test func threeEasyRunsRaiseIt() {
        #expect(goals(coach(day: 7, gaps: [0, -2, -2, -3])) == [360, 353])
        #expect(goals(coach(day: 7, gaps: [-2, 0, -2, -3])) == [360, 360])
    }

    @Test func aFastRunRaisesItByAFewPercentAWeek() throws {
        let made = coach(day: 28, runs: [run(4, km: 7.1, pace: 250)])
        let moves = made.targetMoves
        #expect(moves.count > 2)
        #expect(moves[0].reason == "Friday’s 7.1 km was quicker than I expected.")
        #expect(moves[1].reason == "Your 7.1 km on 1 Jan was quicker than I expected.")
        for move in moves { #expect(move.to.goal >= (move.from?.goal ?? 0) * 0.94) }
        // The easy runs in between change nothing.
        #expect(coach(day: 28, runs: [run(1, km: 8, pace: 400), run(8, km: 8, pace: 390)]).targetMoves.isEmpty)
    }

    @Test func aWeekThatHurtRaisesNothing() {
        let fast = [run(4, km: 7.1, pace: 280)]
        let sore: (inout TrainingLog) -> Void = { $0.feelings = [start.number + 2: .ache, start.number + 5: .pain] }
        #expect(coach(day: 7, runs: fast, log: sore).targetMoves.isEmpty)
        #expect(coach(day: 14, runs: fast, log: sore).targetMoves.map(\.week) == [2])
    }

    @Test func keepingItKeepsIt() {
        let fast = [run(4, km: 7.1, pace: 280)]
        let kept = coach(day: 21, runs: fast, log: { $0.keptPaces = [1] })
        #expect(kept.targetMoves.isEmpty)
        #expect(kept.pace?.goal == coach(day: 0).pace?.goal)
        // A new fast run counts again.
        #expect(coach(day: 21, runs: fast + [run(16, km: 6, pace: 280)], log: { $0.keptPaces = [1] }).targetMoves.map(\.week) == [3])
    }

    @Test func aNewChoiceStartsAfresh() {
        let made = coach(day: 21, runs: [run(4, km: 7.1, pace: 280)]) { $0.setPace(PaceChoice(easy: 420, target: 380), from: start + 9) }
        #expect(made.targetMoves.map(\.week) == [1])
        #expect(goals(made)[3] == 380)
    }

    @Test func nothingMovesInRaceWeek() {
        let last = TrainingPlan(settings()).weekCount - 1
        #expect(coach(day: last * 7, runs: [run(last * 7 - 2, km: 7.1, pace: 250)]).targetMoves.isEmpty)
    }

    /// The long run is on Sunday, so the days before it can't add up to a whole week.
    @Test func theFirstWeekIsMeasuredByWhatWasDue() {
        let plan = coach(day: 5).plan
        let runs = (0 ..< 5).flatMap { day in plan.sessions(on: plan.start + day).compactMap { session in session.km.map { (day: day, km: $0) } } }
        #expect(runs.count == 3)
        let made = runs.map { RecordedWorkout(id: UUID(), activity: .run, day: plan.start + $0.day, seconds: $0.km * 400, km: $0.km) }
        #expect(coach(day: 5, runs: made).load.text == "A good amount")
        #expect(coach(day: 5, runs: [made[0]]).load.text == "Less than planned")
    }

    @Test func aBeginnerGetsPacesAfterTwoWeeks() throws {
        let beginner: (inout PlanSettings) -> Void = { $0.setPace(PaceChoice(easy: 450, target: 410, isBeginner: true), from: nil) }
        let runs = [run(1, km: 4, pace: 480), run(3, km: 5, pace: 460), run(8, km: 4, pace: 470)]
        #expect(coach(day: 13, runs: runs, beginner).pace == nil)
        #expect(coach(day: 13, runs: runs, beginner).estimates.isEmpty)
        let made = coach(day: 14, runs: runs, beginner)
        let pace = try #require(made.pace)
        #expect(abs(pace.easyAverage - 469.2) < 0.1)
        #expect(made.review(1).title == "Your finish estimate is ready")
        #expect(made.targetMove(after: 1)?.from == nil)
        #expect(made.estimates.map(\.week) == [2])
        // One run says too little, and without a recording it stays by feel.
        #expect(coach(day: 28, runs: [runs[0]], beginner).pace == nil)
    }

    @Test func aFileFromBeforeStillOpens() throws {
        var log = TrainingLog()
        log.keptPaces = [4]
        let run = TrainingPlan(settings()).week(0).joined().first { $0.activity == .run }!
        log.completions[run.id] = Completion(run)
        let data = try JSONEncoder().encode(log)
        #expect(try JSONDecoder().decode(TrainingLog.self, from: data) == log)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["keptPaces"] = nil
        old["sets"] = ["0-1-s/0/1"]
        var done = try #require(old["completions"] as? [String: [String: Any]])
        done[run.id]?["savedID"] = UUID().uuidString
        old["completions"] = done
        let read = try JSONDecoder().decode(TrainingLog.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.keptPaces.isEmpty && read.completions == log.completions)
    }
}

struct RaceTests {
    @Test func theResultIsNextToThePlan() throws {
        let days = TrainingPlan(settings()).raceDay - start
        var coach = trainer(day: days)
        #expect(coach.load.text == "Fresh for today")
        #expect(coach.raceResult == nil)
        _ = coach.take([run(days, km: 42.3, pace: 355)])
        let result = try #require(coach.raceResult)
        #expect(result.comparison == "3 minutes faster than we planned")
        #expect(coach.totals.weeks == 17)
        #expect(coach.totals.sessions == 1)
    }

    @Test func comparisons() {
        let text = { RaceResult(seconds: 14000, pace: 330, difference: $0).comparison }
        #expect(text(-20) == "just as we planned")
        #expect(text(-61) == "a minute faster than we planned")
        #expect(text(400) == "7 minutes slower than we planned")
        #expect(text(nil) == nil)
    }
}

/// A plan made on a Friday, with its long run on Sunday.
struct CutWeekTests {
    private let friday = start + 4
    private func coach(day: Int, longRunDay: Int = 6, log: TrainingLog = TrainingLog()) -> Trainer {
        var made = PlanSettings(raceDay: start + 118, today: friday)
        made.longRunDay = longRunDay
        return Trainer(made, log: log, today: friday + day)
    }

    @Test func daysBeforeItAreEmpty() {
        let made = coach(day: 0)
        #expect(made.week == 0 && made.stage == .training)
        #expect((0 ..< 4).allSatisfy { made.sessions(on: start + $0).isEmpty })
        #expect(made.verdict(on: start) == "Your plan started on Friday 1 January.")
        #expect(!made.sessions(on: friday).isEmpty)
    }

    /// Runs from before the plan was made aren't part of it.
    @Test func onlyItsOwnDaysCount() {
        var log = TrainingLog()
        for workout in [run(1, km: 9), run(5, km: 3)] { log.workouts[workout.id] = workout }
        #expect(coach(day: 3, log: log).doneKm(0) == 3)
    }

    @Test func missingItChangesNothing() {
        let review = coach(day: 3).review(0)
        #expect(review.plannedKm > 0 && review.offer == nil)
        // Two whole weeks have to be over before the plan is rebuilt.
        #expect(coach(day: 10).review(1).offer?.suggestion == .easierWeek)
        guard case .rebuild = coach(day: 17).review(2).offer?.suggestion else { Issue.record("no rebuild after two lost weeks"); return }
    }

    @Test func aWeekWithoutRunsIsNoQuietOne() {
        var made = PlanSettings(raceDay: start + 118, today: start + 6)
        made.longRunDay = 5
        let review = Trainer(made, log: TrainingLog(), today: start + 7).review(0)
        #expect(review.plannedKm == 0 && review.offer == nil)
        #expect(review.title == "Your plan is under way")
    }

    @Test func theLoadIsMeasuredByWhatWasDue() {
        var log = TrainingLog()
        let plan = coach(day: 0).plan
        for day in 0 ..< 4 {
            for km in plan.sessions(on: friday + day).compactMap(\.km) {
                let workout = run(4 + day, km: km)
                log.workouts[workout.id] = workout
            }
        }
        #expect(coach(day: 4, log: log).load.text == "A good amount")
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
        guard case let .rebuild(base) = coach.review(1).offer?.suggestion else { return nil }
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
        let review = coach(share: 0.6).review(1)
        #expect(review.title == "Less running than planned")
        #expect(review.offer?.changes.contains(.init(name: "Long run", from: "12 km", to: "9 km")) == true)
        #expect(review.offer?.caution != nil)
        #expect((review.offer?.ran ?? 0) < (review.offer?.planned ?? 0) * 0.8)
    }

    @Test func runningAsPlannedChangesNothing() {
        for share in [0.9, 1, 1.15] {
            if case .rebuild = coach(share: share).review(1).offer?.suggestion { Issue.record("offered at \(share)") }
        }
    }

    @Test func oneWeekIsNotEnough() {
        if case .rebuild = coach(weeks: 1, share: 0.6).review(0).offer?.suggestion { Issue.record("offered after one week") }
    }

    /// The offer is stored and backed up, so it mustn't hold what Apple Health recorded to the meter.
    @Test func anOfferHoldsWholeKilometers() throws {
        for share in [0.63, 1.37] {
            guard case let .rebuild(base) = coach(share: share).review(1).offer?.suggestion else { Issue.record("no offer at \(share)"); continue }
            #expect(base.weeklyKm == base.weeklyKm.rounded() && base.longKm == base.longKm.rounded())
        }
    }

    @Test func aLostWeekAfterAGoodOneOnlyMakesTheNextEasier() {
        var ill = coach(weeks: 1, share: 1)
        ill = Trainer(ill.settings, log: ill.log, today: start + 14)
        #expect(ill.review(1).offer?.suggestion == .easierWeek)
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
        if case .rebuild = after.review(2).offer?.suggestion { Issue.record("offered a week after a rebuild") }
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
        #expect(all.first?.title == "Hills, 6 km")
        #expect(all.first?.body == "Then Core.")
        #expect(all.first?.canAnswer == true)
        #expect(all[1].title == "Still open: Hills and Core")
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
        let all = trainer(day: 1) { $0.reminders.daily = false; $0.reminders.evening = false }
        #expect(all.reminders(days: 14, minutes: 0).isEmpty)
    }

    @Test func mondayLooksBack() throws {
        let coach = trainer(day: 5, log: { log in
            let fast = run(4, km: 7.1, pace: 280)
            log.workouts[fast.id] = fast
        })
        let reviews = coach.reminders(days: 14, minutes: 0).filter { $0.kind == .review }
        #expect(reviews.map(\.day) == [start + 7])
        let review = try #require(reviews.first)
        #expect(review.title.hasPrefix("Week 1: 7 of "))
        #expect(review.body.hasPrefix("Your target moved to 5:4"))
        // On the morning itself it's this Monday's, and afterwards the next one's.
        #expect(trainer(day: 7).reminders(days: 14, minutes: 0).first { $0.kind == .review }?.day == start + 7)
        #expect(trainer(day: 7).reminders(days: 14, minutes: 600).first { $0.kind == .review }?.day == start + 14)
    }

    @Test func raceMorning() {
        let days = TrainingPlan(settings()).raceDay - start
        let coach = trainer(day: days) { $0.name = "Alex" }
        #expect(coach.morning(coach.today).title == "Today is your day, Alex")
        #expect(coach.reminders(days: 7, minutes: 0).count == 1)
    }
}
