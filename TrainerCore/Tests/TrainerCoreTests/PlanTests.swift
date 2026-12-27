import Foundation
import Testing
@testable import TrainerCore

let today = Day(year: 2026, month: 12, day: 26)

func settings(_ change: (inout PlanSettings) -> Void = { _ in }) -> PlanSettings {
    var made = PlanSettings(raceDay: Day(year: 2027, month: 4, day: 25), today: today)
    made.setEffort(Effort(.tenK, seconds: 3120), from: nil)
    change(&made)
    return made
}

struct DayTests {
    @Test func calendar() {
        #expect(today.weekday == 5)
        #expect(PlanSettings.nextMonday(today) == Day(year: 2026, month: 12, day: 28))
        #expect(today.text(.full) == "Saturday 26 December")
        #expect(Day(today.date(minutes: 30)) == today)
    }
}

struct PaceTests {
    @Test func finishFromTenK() {
        let pace = Pace(Effort(.tenK, seconds: 3120), for: .full)
        #expect(Formatter.hours(pace.formula) == "4:03")
        #expect(Formatter.hours(pace.finish[0]) == "4:05")
        #expect(Formatter.hours(pace.finish[2]) == "4:22")
        #expect(Formatter.hours(pace.finish[1]) == "4:13")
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

    @Test func aFarRaceStartsLater() {
        let plan = TrainingPlan(settings { $0.raceDay = Day(year: 2027, month: 10, day: 3) })
        #expect(plan.weekCount == 20)
        #expect(plan.week(of: plan.raceDay) == 19)
        #expect(plan.start > today + 100)
    }

    /// Every plan, race weekday, long-run day and mix keeps the promises the app makes.
    @Test func promises() {
        for kind in PlanKind.allCases {
            for longDay in [5, 6] {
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
        for distance in RaceDistance.allCases {
            let race = Day(year: 2027, month: 4, day: 19) + weekday
            let plan = TrainingPlan(settings { $0.plan = kind; $0.raceDay = race; $0.distance = distance; $0.setMix(Mix(strength: 3, core: 2, yoga: 2), from: nil) })
            for left in 1 ... 6 {
                for session in plan.sessions(on: race - left) {
                    #expect((session.km ?? 0) <= 8)
                    #expect(session.role != .strength)
                }
            }
            #expect(plan.sessions(on: race).map(\.isRace) == [true])
        }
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
        TrainingPlan(settings { $0.distance = .half; $0.raceDay = $0.firstMonday + 55; change(&$0) })
    }

    @Test func aShortHalfStillReachesALongRunThatPreparesForIt() {
        #expect(longRuns(shortHalf { $0.weeklyKm = 15 }) == [6, 9, 12, 9, 15, 18, 11])
        for kind in PlanKind.allCases {
            for injury in Injury.allCases {
                for weekly in stride(from: 10.0, through: 90, by: 5) {
                    let plan = shortHalf { $0.plan = kind; $0.injury = injury; $0.weeklyKm = weekly }
                    let runs = longRuns(plan)
                    #expect(plan.weekCount == 8)
                    #expect(16 ... 20 ~= (runs.max() ?? 0), "\(kind) \(injury) from \(weekly): \(runs)")
                }
            }
        }
    }

    @Test func noLongRunLeapsPastTheLongestSoFar() {
        for distance in RaceDistance.allCases { for kind in PlanKind.allCases { for weeks in 4 ... 20 { for weekly in [10.0, 15, 25, 40, 90] {
            let plan = TrainingPlan(settings { $0.distance = distance; $0.plan = kind; $0.weeklyKm = weekly; $0.raceDay = $0.firstMonday + weeks * 7 - 1 })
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
        #expect(low.warning?.contains("from 6 km to 18 km, about 3 km at a time") == true)
        #expect(low.warning?.contains("history") == false)
        #expect(shortHalf { $0.weeklyKm = 15; $0.injury = .knee }.warning?.contains("knee history") == true)
        #expect(shortHalf { $0.weeklyKm = 30 }.warning == nil)
        #expect(TrainingPlan(settings { $0.distance = .half; $0.weeklyKm = 15 }).warning == nil)
    }

    @Test func aPlanOfAFewWeeksSaysThatItFallsShort() {
        for distance in RaceDistance.allCases {
            let plan = shortHalf { $0.distance = distance; $0.weeklyKm = 10; $0.raceDay = $0.firstMonday + 27 }
            #expect(plan.warning?.contains("too few weeks") == true)
            #expect(plan.warning?.contains("grows from") == false)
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

    @Test func longRunsHaveGels() {
        let plan = TrainingPlan(settings { $0.weeklyKm = 45 })
        let long = (0 ..< plan.weekCount - 1).compactMap { plan.week($0).joined().first { $0.role == .long } }
        for run in long {
            let gels = run.watch?.blocks.flatMap(\.parts).filter { $0.name == "Take a gel" }.count ?? 0
            #expect((run.km ?? 0) > 14 ? gels >= 2 : gels == 0, "\(run.km ?? 0) km has \(gels)")
        }
    }

    @Test func racePlanAddsUp() {
        for distance in RaceDistance.allCases {
            let race = RacePlan(plan: TrainingPlan(settings { $0.distance = distance }), target: 1, on: today)
            #expect(race.splits.last?.clock == Formatter.clock(race.time))
            #expect(race.gels.count == race.gelCount)
        }
    }
}
