import Foundation
import Testing
@testable import TrainerCore

/// A Saturday.
let today = Day(year: 2026, month: 12, day: 26)

/// A plan that starts on the Monday after, so that its first week is whole.
func settings(_ change: (inout PlanSettings) -> Void = { _ in }) -> PlanSettings {
    var made = PlanSettings(raceDay: Day(year: 2027, month: 4, day: 25), today: today + 2)
    made.setPace(PaceChoice(easy: 400, target: 360), from: nil)
    change(&made)
    return made
}

struct DayTests {
    @Test func longTimesAreInHours() {
        #expect([55, 119, 120, 230].map(Formatter.duration) == ["55 min", "119 min", "2 h", "3 h 50 min"])
    }

    @Test func calendar() {
        #expect(today.weekday == 5)
        #expect((today + 1).monday == today - 5)
        #expect(today.text(.full) == "Saturday 26 December")
        #expect(Day(today.date(minutes: 30)) == today)
    }
}

struct PaceTests {
    @Test func finishFromTenK() {
        let pace = Pace(Fitness(running: 3120, km: 10), for: .full)
        #expect(Formatter.hours(pace.finish[0]) == "4:05")
        #expect(Formatter.hours(pace.finish[2]) == "4:22")
        #expect(Formatter.hours(pace.finish[1]) == "4:13")
        #expect(Formatter(.km).pace(pace.goal) == "6:00 /km")
    }

    @Test func paceAndFitnessAgree() {
        for distance in RaceDistance.allCases {
            for goal in stride(from: 240.0, through: 480, by: 15) {
                let pace = Pace(Fitness(goal: goal, for: distance), for: distance)
                #expect(abs(pace.goal - goal) < 0.001)
                #expect(abs(Pace(Fitness(easy: pace.easyAverage, for: distance), for: distance).goal - goal) < 0.001)
                #expect(pace.threshold < pace.steady && pace.threshold < pace.goal && pace.steady < pace.easy.lowerBound && pace.goal < pace.easy.lowerBound)
            }
        }
    }

    @Test func aTargetThatIsTooFastDoesNotSetThePace() {
        let fast = TrainingPlan(settings { $0.setPace(PaceChoice(easy: 400, target: 320), from: nil) })
        #expect(PaceChoice(easy: 400, target: 320).isTooFast(for: .full))
        #expect(abs((fast.pace(on: fast.start)?.goal ?? 0) - 357.5) < 0.1)
        // A slower one than today's is fine.
        let slow = TrainingPlan(settings { $0.setPace(PaceChoice(easy: 400, target: 390), from: nil) })
        #expect(!PaceChoice(easy: 400, target: 390).isTooFast(for: .full))
        #expect(abs((slow.pace(on: slow.start)?.goal ?? 0) - 390) < 0.1)
    }

    @Test func stepsOfFiveSeconds() {
        #expect(Formatter(.km).stepped(357.5, by: 1) == 365)
        #expect(Formatter(.km).stepped(360, by: -1) == 355)
        #expect(Formatter(.mi).pace(Formatter(.mi).stepped(360, by: 1)) == "9:45 /mi")
    }

    @Test func units() {
        #expect(Formatter(.km).distance(21.0975) == "21.1 km")
        #expect(Formatter(.mi).distance(10) == "6 mi")
        #expect(Formatter(.km).pace(365) == "6:05 /km")
    }
}

struct PlanTests {
    @Test func seventeenWeeks() {
        let plan = TrainingPlan(settings())
        #expect(plan.weekCount == 17)
        #expect(plan.start == Day(year: 2026, month: 12, day: 28))
        #expect(plan.sessions(on: plan.raceDay).first?.isRace == true)
        #expect(plan.phaseLengths.reduce(0) { $0 + $1.weeks } == 17)
    }

    /// Whatever day it's made on, the plan starts then, and its whole weeks are those of a plan made the next Monday.
    @Test(arguments: 1 ... 6)
    func aPlanStartsTheDayItIsMade(weekday: Int) {
        for longDay in 0 ... 6 { for race in [55, 118] {
            func plan(from day: Day) -> TrainingPlan {
                var made = PlanSettings(raceDay: today + 2 + race, today: day)
                made.longRunDay = longDay
                return TrainingPlan(made)
            }
            let first = today - 5 + weekday, cut = plan(from: first), whole = plan(from: today + 2)
            #expect(cut.start == first && cut.week(of: first) == 0)
            #expect(cut.weekCount == whole.weekCount + 1)
            #expect(cut.sessions(on: first - 1).isEmpty)
            // The rest of the week is what a whole one like the first has on those days.
            #expect((weekday ..< 7).allSatisfy { cut.week(0)[$0].map(\.title) == whole.week(0)[$0].map(\.title) && cut.week(0)[$0].map(\.km) == whole.week(0)[$0].map(\.km) })
            for week in 0 ..< whole.weekCount {
                #expect(cut.week(week + 1).joined().map(\.title) == whole.week(week).joined().map(\.title))
                #expect(cut.week(week + 1).joined().map(\.km) == whole.week(week).joined().map(\.km))
                #expect(cut.week(week + 1).joined().map(\.day) == whole.week(week).joined().map(\.day))
                #expect(cut.phase(week + 1) == whole.phase(week))
            }
            #expect(cut.phaseLengths.reduce(0) { $0 + $1.weeks } == cut.weekCount)
            #expect(cut.warning == whole.warning && cut.reasons == whole.reasons)
        } }
    }

    @Test func theLongRunCanBeOnTheFirstDay() {
        // The day after is a Sunday, the usual day for it.
        let plan = TrainingPlan(PlanSettings(raceDay: today + 121, today: today + 1))
        #expect(plan.sessions(on: plan.start).map(\.role) == [.long])
        #expect(Trainer(plan.settings, log: TrainingLog(), today: today + 1).stage == .training)
    }

    /// The weeks a far race leaves over come first and stay where the person is now.
    @Test func aFarRaceStartsSteady() {
        for distance in RaceDistance.allCases {
            let growing = distance == .full ? 20 : 14
            let plan = TrainingPlan(settings { $0.distance = distance; $0.raceDay = $0.firstDay + 40 * 7 - 1 })
            #expect(plan.start == today + 2)
            #expect(plan.weekCount == 40 && plan.steadyWeeks == 40 - growing)
            #expect(Set((0 ... plan.steadyWeeks).map(plan.longKm)).count == 1)
            #expect(Set((0 ... plan.steadyWeeks).map(plan.volume)) == [25])
            #expect(plan.longKm(plan.steadyWeeks + 2) > plan.longKm(0))
            #expect(plan.reasons[1].text == "a week after week \(40 - growing), with every fourth easier")
            let near = TrainingPlan(settings { $0.distance = distance; $0.raceDay = $0.firstDay + growing * 7 - 1 })
            for week in 0 ..< growing { #expect(plan.longKm(plan.steadyWeeks + week) == near.longKm(week)) }
            #expect(plan.sessions(on: plan.raceDay).first?.isRace == true)
        }
    }

    /// Every plan, race weekday, long-run day and mix keeps the promises the app makes.
    @Test func promises() {
        for kind in PlanKind.allCases {
            for longDay in 0 ... 6 {
                for strength in 0 ... 3 { for core in 0 ... 5 { for yoga in 0 ... 7 {
                    let mix = Mix(strength: strength, core: core, yoga: yoga)
                    let slots = TrainingPlan(settings { $0.plan = kind; $0.longRunDay = longDay }).slots(mix)
                    let all = slots.joined()
                    #expect(all.filter { $0 == .strength }.count == strength)
                    #expect(all.filter { $0 == .core }.count == core)
                    #expect(all.filter { $0 == .yoga }.count == yoga)
                    #expect(all.filter { $0.activity == .run }.count == kind.runsPerWeek)
                    #expect(slots[longDay].contains(.long))
                    for day in 0 ..< 7 where slots[day].contains(.strength) {
                        #expect(!slots[(day + 1) % 7].contains { $0.isKey }, "\(kind) \(longDay) \(mix) \(day)")
                    }
                } } }
            }
        }
    }

    @Test(arguments: PlanKind.allCases, [0, 1, 2, 3, 4, 5, 6])
    func theDaysBeforeTheRaceAreLight(kind: PlanKind, weekday: Int) {
        for distance in RaceDistance.allCases { for longDay in 0 ... 6 {
            let race = Day(year: 2027, month: 4, day: 19) + weekday
            let plan = TrainingPlan(settings { $0.plan = kind; $0.longRunDay = longDay; $0.raceDay = race; $0.distance = distance; $0.setMix(Mix(strength: 3, core: 2, yoga: 2), from: nil) })
            for left in 1 ... 6 {
                for session in plan.sessions(on: race - left) {
                    #expect((session.km ?? 0) <= 8)
                    #expect(session.role != .strength)
                }
            }
            #expect(plan.sessions(on: race).map(\.isRace) == [true])
        } }
    }

    @Test func distanceGrowsGently() {
        for kind in PlanKind.allCases {
            let weekly = max(20, kind.suggestedMinimum)
            let plan = TrainingPlan(settings { $0.plan = kind; $0.weeklyKm = weekly })
            #expect(plan.km(0) <= weekly * 1.25, "\(kind) starts at \(plan.km(0))")
            var most = weekly
            for week in 0 ..< plan.weekCount - 1 {
                let km = plan.km(week)
                #expect(km <= most * 1.2 + 1, "\(kind) week \(week): \(km) after \(most)")
                #expect(km <= kind.ceiling(.full) * 1.05)
                most = max(most, km)
            }
        }
    }

    private func longRuns(_ plan: TrainingPlan) -> [Double] {
        (0 ..< plan.weekCount - 1).compactMap { plan.week($0).joined().first { $0.role == .long }?.km }
    }

    /// Eight weeks to a half marathon.
    private func shortHalf(_ change: (inout PlanSettings) -> Void) -> TrainingPlan {
        TrainingPlan(settings { $0.distance = .half; $0.raceDay = $0.firstDay + 55; change(&$0) })
    }

    @Test func aShortHalfStillReachesALongRunThatPreparesForIt() {
        #expect(longRuns(shortHalf { $0.weeklyKm = 15 }) == [6, 9, 12, 9, 15, 18, 11])
        for kind in PlanKind.allCases {
            for weekly in stride(from: 10.0, through: 90, by: 5) {
                let plan = shortHalf { $0.plan = kind; $0.weeklyKm = weekly }
                let runs = longRuns(plan)
                #expect(plan.weekCount == 8)
                #expect(16 ... 20 ~= (runs.max() ?? 0), "\(kind) from \(weekly): \(runs)")
            }
        }
    }

    @Test func noLongRunLeapsPastTheLongestSoFar() {
        for distance in RaceDistance.allCases { for kind in PlanKind.allCases { for weeks in 4 ... 20 { for weekly in [10.0, 15, 25, 40, 90] {
            let plan = TrainingPlan(settings { $0.distance = distance; $0.plan = kind; $0.weeklyKm = weekly; $0.raceDay = $0.firstDay + weeks * 7 - 1 })
            var longest = longRuns(plan)[0]
            for km in longRuns(plan) {
                // Rounding both runs to whole km can add one.
                #expect(km <= longest + plan.longStep + 1, "\(distance) \(kind) \(weeks) weeks from \(weekly): \(longRuns(plan))")
                longest = max(longest, km)
            }
            #expect(plan.longStep <= 4)
        } } } }
    }

    @Test func onlyAFastBuildUpWarns() {
        let low = shortHalf { $0.weeklyKm = 15 }
        #expect(low.warning?.text.contains("by about 3 km at a time") == true)
        #expect(low.warning?.longest == longRuns(low))
        #expect(shortHalf { $0.weeklyKm = 30 }.warning == nil)
        #expect(TrainingPlan(settings { $0.distance = .half; $0.weeklyKm = 15 }).warning == nil)
    }

    @Test func aPlanOfAFewWeeksSaysThatItFallsShort() {
        for distance in RaceDistance.allCases {
            let plan = shortHalf { $0.distance = distance; $0.weeklyKm = 10; $0.raceDay = $0.firstDay + 27 }
            #expect(plan.warning?.title == "There are too few weeks")
        }
    }

    @Test func anEasierWeekShortensItsLongRun() {
        let chosen = settings { $0.distance = .half }
        #expect(TrainingPlan(chosen, easierWeeks: [4]).longKm(4) < TrainingPlan(chosen).longKm(4))
    }

    @Test func idsAreUnique() {
        let plan = TrainingPlan(settings { $0.setMix(Mix(strength: 3, core: 5, yoga: 7), from: nil) })
        let ids = (0 ..< plan.weekCount).flatMap { plan.week($0).joined().map(\.id) }
        #expect(Set(ids).count == ids.count)
    }

    @Test func aNewMixLeavesThePastAlone() {
        var chosen = settings()
        let before = TrainingPlan(chosen)
        let wednesday = before.day(week: 2, weekday: 2)
        chosen.setMix(Mix(strength: 0, core: 0, yoga: 0), from: wednesday)
        let after = TrainingPlan(chosen)
        for offset in 0 ..< 16 { #expect(before.sessions(on: before.start + offset) == after.sessions(on: before.start + offset)) }
        for day in wednesday.number ..< wednesday.number + 14 {
            #expect(after.sessions(on: Day(number: day)).allSatisfy { $0.activity == .run })
        }
        // Setting it again the same day replaces the change.
        chosen.setMix(Mix(), from: wednesday)
        #expect(chosen.mixes.count == 2)
    }

    @Test func watchRunsAddUp() {
        for kind in [PlanKind.finish, .allRound, .time] {
            let plan = TrainingPlan(settings { $0.plan = kind; $0.weeklyKm = 40 })
            for week in 0 ..< plan.weekCount {
                for run in plan.week(week).joined() where run.activity == .run {
                    guard let km = run.km, let watch = run.watch else { Issue.record("\(run.title) has no watch steps"); continue }
                    // Jogs and hills are timed, so those runs can only be close.
                    let slack = run.role == .quality ? 3.5 : 0.11
                    #expect(abs(watch.km - km) <= slack, "\(run.title) \(km) km, watch \(watch.km)")
                    let parts = [watch.warmup, watch.cooldown].compactMap(\.self) + watch.blocks.flatMap(\.parts)
                    for part in parts {
                        switch part.goal {
                        case let .km(km): #expect(km > 0)
                        case let .seconds(seconds): #expect(seconds > 0)
                        }
                    }
                }
            }
        }
    }

    @Test func onlyRunsHaveDetails() {
        let plan = TrainingPlan(settings())
        for session in (0 ..< plan.weekCount).flatMap({ plan.week($0).joined() }) {
            let isRun = session.activity == .run
            #expect((session.km != nil) == isRun && (session.goal != nil) == isRun && (session.guide != nil) == isRun)
            #expect((session.minutes != nil) == isRun && session.steps.isEmpty != isRun)
        }
    }

    @Test func beginnersHaveNoEstimate() {
        for distance in RaceDistance.allCases { for kind in PlanKind.allCases {
            let plan = TrainingPlan(settings { $0.distance = distance; $0.plan = kind; $0.setPace(PaceChoice(easy: 450, target: 410, isBeginner: true), from: nil) })
            #expect(plan.pace(on: plan.raceDay) == nil)
            #expect(RacePlan(plan: plan, on: plan.raceDay) == nil)
            for run in (0 ..< plan.weekCount).flatMap({ plan.week($0).joined() }) where run.activity == .run {
                #expect(run.watch?.blocks.flatMap(\.parts).allSatisfy { $0.pace == nil } == true)
            }
        } }
    }

    /// A half marathon on the run-walk plan, from 10 km a week.
    private func runWalk(_ change: (inout PlanSettings) -> Void = { _ in }) -> TrainingPlan {
        TrainingPlan(settings { $0.distance = .half; $0.plan = .runWalk; $0.weeklyKm = 10; change(&$0) })
    }

    private func run(_ role: Role, in week: Int, of plan: TrainingPlan) -> Session? { plan.week(week).joined().first { $0.role == role } }

    /// Whether a run has planned walk breaks. Walking back down a hill isn't one.
    private func hasWalkBreaks(_ run: Session) -> Bool {
        run.steps.contains { $0.detail.contains("walk 1 min") || $0.name.contains("Walk") } || run.watch?.blocks.flatMap(\.parts).contains { $0.name == "Walk" } == true
    }

    @Test func runWalkRunsDifferWithinAWeek() {
        let plan = runWalk()
        for week in 0 ..< plan.weekCount - 1 {
            guard let quality = run(.quality, in: week, of: plan), let easy = run(.easy, in: week, of: plan) else {
                Issue.record("Week \(week) lacks a run"); continue
            }
            #expect(quality.steps.count > 1 && easy.steps.count == 1)
            #expect(quality.watch?.blocks != easy.watch?.blocks)
        }
    }

    @Test func walkBreaksGetFurtherApartUntilTheyAreGone() {
        let plan = runWalk()
        for (role, weeks) in [(Role.easy, 8), (.long, 12)] {
            var minutes: [Double] = []
            for week in 0 ..< plan.weekCount - 1 {
                guard let run = run(role, in: week, of: plan) else { Issue.record("Week \(week) lacks a run"); continue }
                #expect(hasWalkBreaks(run) == (week < weeks), "\(role) week \(week)")
                if week < weeks, case let .seconds(time) = run.watch?.blocks.first?.parts.first?.goal { minutes.append(time / 60) }
            }
            #expect(minutes.count == weeks && minutes.first == 4 && minutes.last == 20, "\(minutes)")
            #expect(minutes == minutes.sorted())
        }
    }

    /// The run-walk plan trains by heart rate zones like the others, and only the race has a pace.
    @Test func runWalkGoesByZones() {
        let plan = runWalk()
        for run in (0 ..< plan.weekCount).flatMap({ plan.week($0).joined() }) where run.activity == .run && !run.isRace {
            let parts = run.watch?.blocks.flatMap(\.parts) ?? []
            #expect(parts.allSatisfy { $0.pace == nil } && run.steps.allSatisfy { !$0.detail.contains("/km") }, "\(run.title)")
            if run.role == .easy { #expect(run.zone == .easy && parts.allSatisfy { $0.zone == .easy || $0.isRecovery }) }
        }
    }

    /// Run-walk is where someone starts. By the taper it's the same as the other plan with three runs.
    @Test func noPlanWalksInTheTaperOrTheRace() {
        for distance in RaceDistance.allCases { for weeks in 4 ... 40 { for isBeginner in [false, true] {
            func plan(_ kind: PlanKind) -> TrainingPlan {
                runWalk { $0.distance = distance; $0.plan = kind; $0.raceDay = $0.firstDay + weeks * 7 - 1; $0.setPace(PaceChoice(easy: 430, target: 365, isBeginner: isBeginner), from: nil) }
            }
            let walking = plan(.runWalk), running = plan(.finish)
            for week in walking.buildUp ..< walking.weekCount {
                let runs = walking.week(week).joined().filter { $0.activity == .run }
                #expect(!runs.contains(where: hasWalkBreaks), "\(distance) \(weeks) weeks, week \(week)")
                #expect(Set(runs.map(\.badge)) == Set(running.week(week).joined().filter { $0.activity == .run }.map(\.badge)))
            }
        } } }
    }

    @Test func runWalkWorkoutsCoverTheirDistance() {
        for distance in RaceDistance.allCases { for weekly in [10.0, 25, 40] {
            let plan = runWalk { $0.distance = distance; $0.weeklyKm = weekly }
            for run in (0 ..< plan.weekCount - 1).flatMap({ plan.week($0).joined() }) where run.activity == .run && hasWalkBreaks(run) {
                var km = 0.0, seconds = 0.0
                for block in run.watch?.blocks ?? [] { for part in block.parts {
                    guard case let .seconds(time) = part.goal else { Issue.record("\(run.title) has a part without a time"); continue }
                    // Uphill it's about 7:30 per km, and on foot about 10:30.
                    let paces = plan.pace(on: run.day)
                    let running = part.name == "Run" ? paces?.easyAverage : part.name == "Race effort" ? paces?.goal : nil
                    let pace = part.isRecovery ? 630 : running ?? 450
                    km += Double(block.times) * time / pace
                    seconds += Double(block.times) * time
                } }
                #expect(abs(km - (run.km ?? 0)) <= 0.5, "\(run.title): \(run.km ?? 0) km, watch \(km)")
                #expect(abs(seconds / 60 - Double(run.minutes ?? 0)) <= 2.5, "\(run.title)")
            }
        } }
    }

    @Test func whoeverRunsSteadilyIsNotSentToWalkBreaks() {
        func pick(_ km: Double, easy: Double, isBeginner: Bool = false) -> PlanKind {
            settings { $0.weeklyKm = km; $0.setPace(PaceChoice(easy: easy, target: 365, isBeginner: isBeginner), from: nil) }.suggestedPlan
        }
        #expect(pick(10, easy: 430) == .finish)
        #expect(pick(10, easy: 480) == .runWalk)
        #expect(pick(10, easy: 430, isBeginner: true) == .runWalk)
        #expect(pick(15, easy: 480) == .finish)
        #expect(pick(25, easy: 480) == .allRound)
    }

    @Test func racePlanAddsUp() throws {
        for distance in RaceDistance.allCases {
            let race = try #require(RacePlan(plan: TrainingPlan(settings { $0.distance = distance }), on: today))
            #expect(race.splits.last?.clock == Formatter.clock(race.time))
        }
    }

    /// Files from before the target pace hold a race or a hard effort, and fields that are gone.
    @Test func olderSettingsStillOpen() throws {
        let new = settings()
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(new)) as? [String: Any])
        old["paces"] = nil
        old["efforts"] = [["from": today.number + 2, "value": ["reference": "10K", "seconds": 3120.0]], ["from": today.number + 30, "value": ["reference": "Half", "seconds": 6600.0]]]
        old["injury"] = "knee"
        old["kit"] = "gym"
        old["carbs"] = 60
        old["target"] = 1
        old["saveToHealth"] = true
        old["reminders"] = ["daily": true, "evening": false, "beforeLongRun": true, "withReason": true, "morning": 400]
        let read = try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.reminders.morning == 400 && !read.reminders.evening)
        #expect(read.paces.count == 2 && read.raceDay == new.raceDay)
        let plan = TrainingPlan(read)
        #expect(abs((plan.pace(on: plan.start)?.goal ?? 0) - Pace(Fitness(running: 3120, km: 10), for: .full).goal) < 0.001)
        #expect(abs((plan.pace(on: plan.raceDay)?.goal ?? 0) - Pace(Fitness(running: 6600, km: 21.0975), for: .full).goal) < 0.001)
        #expect(try JSONDecoder().decode(PlanSettings.self, from: JSONEncoder().encode(read)) == read)
    }

    /// The log refers to a week by its number, so a plan from before keeps its first Monday.
    @Test func olderPlansKeepTheirWeeks() throws {
        for (weeks, distance, first) in [(17, RaceDistance.full, 0), (40, .full, 20), (40, .half, 26)] {
            let new = settings { $0.distance = distance; $0.raceDay = $0.firstDay + weeks * 7 - 1 }
            var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(new)) as? [String: Any])
            old["firstMonday"] = old["firstDay"]
            old["firstDay"] = nil
            let read = try JSONDecoder().decode(PlanSettings.self, from: JSONSerialization.data(withJSONObject: old))
            let plan = TrainingPlan(read)
            #expect(plan.start == new.firstDay + first * 7)
            #expect(plan.weekCount == weeks - first && plan.steadyWeeks == 0)
            #expect(try JSONDecoder().decode(PlanSettings.self, from: JSONEncoder().encode(read)) == read)
        }
    }
}
