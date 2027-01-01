import Foundation
import Testing
@testable import TrainerCore

private let start = Day(year: 2026, month: 12, day: 28)

/// In week 1 Tuesday is hills, Wednesday easy, Friday goal pace and Sunday the long run.
private func trainer(day: Int, _ log: TrainingLog = TrainingLog()) -> Trainer { Trainer(settings(), log: log, today: start + day) }

private extension Trainer {
    func roles(_ day: Int) -> [Role] { sessions(on: start + day).map(\.role) }
    func run(_ day: Int) -> Session { sessions(on: start + day).first { $0.activity == .run }! }
    func offer(_ day: Int) -> TodayOffer? { offerToday(run(day)) }
    mutating func bring(_ day: Int) {
        let session = run(day)
        log.move(session.id, offerToday(session)!.move)
    }
    mutating func finish(_ session: Session) { log.completions[session.id] = Completion(session) }
    func later(_ day: Int) -> Trainer { trainer(day: day, log) }
    /// The runs of the first two weeks, wherever they are.
    var ids: [String] { (-3 ..< 14).flatMap { sessions(on: start + $0) }.filter { $0.activity == .run }.map(\.id).sorted() }
}

struct MoveTests {
    @Test func tomorrowsRunBeforeThePlanStarts() throws {
        var coach = trainer(day: -1)
        coach.bring(1)
        let run = try #require(coach.sessions(on: start - 1).first)
        #expect(run.id == "0-1-q")
        #expect(run.day == start - 1)
        #expect(coach.session(id: run.id) == run)
        #expect(!coach.roles(1).contains(.quality))
        #expect(coach.verdict(on: start - 1) == "This is a key session. Take your time.")
        #expect(coach.reminders(days: 1, minutes: 0).map(\.day) == [start - 1, start - 1])

        // A recording from before the start ticks it off, and the first week isn't short of it later.
        let workout = RecordedWorkout(id: UUID(), activity: .run, day: start - 1, seconds: 2400, km: 6)
        #expect(coach.take([workout]) == [run.id])
        #expect(coach.log.completions[run.id]?.day == start - 1)
        var after = coach.later(7)
        #expect(after.plannedKm(0) == after.plan.km(0) - 6)
        for session in (0 ..< 7).flatMap({ after.sessions(on: start + $0) }) { after.finish(session) }
        #expect(after.review(0).done[.run] == 1)
        #expect(after.review(0).offer == nil)
    }

    @Test func runsInAWeekChangePlaces() {
        var coach = trainer(day: 2)
        let km = coach.plannedKm(0), ids = coach.ids
        let offer = coach.offer(4)
        #expect(offer?.move.swapped == ["0-2-e"])
        #expect(offer?.text.hasPrefix("Easy run moves to Friday in its place.") == true)
        #expect(offer?.caution == nil)
        #expect(coach.roles(2).contains(.easy), "nothing changes until it's accepted")
        coach.bring(4)
        #expect(coach.run(2).role == .goalPace)
        #expect(coach.run(4).role == .easy)
        #expect(coach.plannedKm(0) == km)
        #expect(coach.ids == ids)
    }

    @Test func whatIsNotDoneGoesBack() {
        var coach = trainer(day: 2)
        coach.bring(4)
        #expect(coach.later(3).run(4).role == .goalPace)
        #expect(coach.later(3).run(2).role == .easy)

        // Done, it stays, and what it swapped with too.
        coach.finish(coach.run(2))
        #expect(coach.later(3).run(2).role == .goalPace)
        #expect(coach.later(3).run(4).role == .easy)
        #expect(coach.later(3).isDone(coach.run(2)))
    }

    @Test func aSessionThatWentBackCanBeDoneThere() {
        var coach = trainer(day: 2)
        coach.bring(4)
        coach = coach.later(4)
        coach.finish(coach.run(4))
        #expect(coach.run(4).role == .goalPace)
        #expect(coach.run(2).role == .easy)
    }

    @Test func puttingItBackRestoresTheWeek() {
        var coach = trainer(day: 2)
        let before = (0 ..< 14).map { coach.sessions(on: start + $0) }
        coach.bring(6)
        coach.bring(4)
        #expect(coach.ids.count == before.joined().filter { $0.activity == .run }.count)
        for id in Array(coach.log.moves.keys) { coach.log.putBack(id) }
        #expect((0 ..< 14).map { coach.sessions(on: start + $0) } == before)
    }

    /// Choosing again on the same day never loses a session or doubles one.
    @Test func manyMovesKeepEverySession() {
        for first in 3 ..< 14 { for second in 3 ..< 14 { for third in 3 ..< 14 {
            var coach = trainer(day: 2)
            let ids = coach.ids
            for day in [first, second, third] where coach.sessions(on: start + day).contains(where: { $0.activity == .run }) { coach.bring(day) }
            #expect(coach.ids == ids, "\(first) \(second) \(third)")
        } } }
    }

    @Test func painSendsItBack() {
        var coach = trainer(day: 0)
        coach.bring(1)
        #expect(coach.proposal(for: .pain, on: start)?.planned.contains { $0.text.hasPrefix("Hills") } == true)
        coach.log.feelings[start.number] = .pain
        #expect(!coach.roles(0).contains(.quality))
        #expect(coach.roles(1).contains(.quality))
        #expect(coach.offer(2) == nil)

        var early = trainer(day: -1)
        early.bring(1)
        #expect(early.proposal(for: .pain, on: start - 1)?.instead == [.rest])
    }

    @Test func tiredKeepsItLighter() {
        var coach = trainer(day: 0)
        coach.bring(1)
        coach.log.feelings[start.number] = .tired
        let run = coach.run(0)
        #expect(run.id == "0-1-q")
        #expect(run.km == 4)
        #expect(run.day == start)
    }

    @Test func cautions() throws {
        // The day after hills, a second key run is a lot.
        var coach = trainer(day: 2)
        coach.finish(coach.run(1))
        #expect(coach.offer(4)?.caution?.hasPrefix("You did Hills yesterday.") == true)
        coach.finish(coach.run(2))
        #expect(coach.offer(4)?.caution?.hasPrefix("You have already run today.") == true)
        // Weeks ahead, the long run is too long for now.
        #expect(trainer(day: 0).offer(83)?.caution?.hasPrefix("This is longer than") == true)
        // Next week's run doesn't push today's away.
        let next = try #require(trainer(day: 6).offer(8))
        #expect(next.move.swapped.isEmpty)
        #expect(next.caution?.hasPrefix("That makes two runs today.") == true)
        let sore = trainer(day: 2, { var log = TrainingLog(); log.feelings[start.number + 1] = .ache; return log }())
        #expect(sore.offer(4)?.caution?.contains("ache") == true)
    }

    @Test func aKeyRunThatMovesNextToAnotherIsACaution() {
        // With five runs, Tuesday is hills, Wednesday easy and Thursday goal pace.
        let coach = Trainer(settings { $0.plan = .time; $0.weeklyKm = 40 }, log: TrainingLog(), today: start + 1)
        #expect(coach.offer(2)?.caution == "Hills would then be right next to Steady run. Two key runs in a row are a lot.")
    }

    @Test func notTheRaceAndNothingBehind() {
        let coach = trainer(day: 3)
        #expect(coach.offerToday(coach.run(1)) == nil)
        #expect(coach.offerToday(coach.sessions(on: coach.plan.raceDay)[0]) == nil)
    }

    @Test func theLastDaysBeforeTheRaceStayLight() {
        for weekday in 0 ..< 7 {
            let race = Day(year: 2027, month: 4, day: 19) + weekday
            for left in 7 ... 13 {
                let coach = Trainer(settings { $0.raceDay = race }, log: TrainingLog(), today: race - left)
                for ahead in 1 ..< left {
                    for session in coach.sessions(on: race - left + ahead) {
                        guard let offer = coach.offerToday(session) else { continue }
                        var next = coach
                        next.log.move(session.id, offer.move)
                        for day in 1 ... 6 {
                            #expect(next.sessions(on: race - day).allSatisfy { ($0.km ?? 0) <= 8 && $0.role != .strength })
                        }
                    }
                }
            }
        }
    }

    @Test func aRunStartedOnTheWatchEarlyCountsForItsDay() {
        var coach = trainer(day: 3)
        let workout = RecordedWorkout(id: UUID(), activity: .run, day: start + 3, seconds: 3000, km: 7, sessionID: "0-4-g")
        #expect(coach.take([workout]) == ["0-4-g"])
        #expect(coach.log.completions["0-4-g"]?.day == start + 3)
        #expect(coach.run(3).role == .goalPace)
        #expect(!coach.roles(4).contains(.goalPace))
    }

    @Test func aRecordingThatArrivesADayLateCounts() {
        var coach = trainer(day: 0)
        coach.bring(1)
        coach = coach.later(1)
        #expect(coach.take([RecordedWorkout(id: UUID(), activity: .run, day: start, seconds: 2400, km: 6)]) == ["0-1-q"])
        #expect(coach.roles(0).contains(.quality))
        #expect(!coach.roles(1).contains(.quality))
    }

    @Test func anOlderLogStillReads() throws {
        var log = TrainingLog()
        log.sent = ["0-1-q"]
        log.feelings[3] = .tired
        var file = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as? [String: Any])
        file["moves"] = nil
        #expect(try JSONDecoder().decode(TrainingLog.self, from: JSONSerialization.data(withJSONObject: file)) == log)
        log.move("0-1-q", Move(from: start + 1, to: start))
        #expect(try JSONDecoder().decode(TrainingLog.self, from: JSONEncoder().encode(log)) == log)
    }
}

/// Tuesday's hills and Wednesday's strength, left open and done late.
struct LateTests {
    private func recorded(_ day: Int, _ activity: Activity = .run, km: Double? = nil, id: String? = nil) -> RecordedWorkout {
        RecordedWorkout(id: UUID(), activity: activity, day: start + day, seconds: 2400, km: km, sessionID: id)
    }

    @Test func yesterdaysRunIsDoneToday() throws {
        var coach = trainer(day: 2)
        let hills = coach.run(1), ids = coach.ids, todays = coach.run(2)
        #expect(coach.missed.contains(hills))
        let offer = try #require(coach.offerToday(hills))
        #expect(offer.move == Move(from: start + 1, to: start + 2))
        #expect(offer.text.hasPrefix("A little late is fine."))
        #expect(offer.caution == "That makes two runs today. I would do only one of them.")
        coach.bring(1)
        let moved = try #require(coach.session(id: hills.id))
        #expect(moved.day == start + 2 && moved.movedText == "Planned for Tuesday")
        #expect(coach.sessions(on: start + 2).contains(todays), "today's run stays")
        #expect(!coach.isMissed(moved))
        #expect(coach.movedFrom(moved) == start + 1)
        #expect(coach.ids == ids)
        #expect(coach.later(3).run(1).id == hills.id, "not done, it goes back")

        coach.finish(moved)
        let after = coach.later(3)
        #expect(after.log.completions[hills.id]?.day == start + 2)
        #expect(after.roles(2).contains(.quality) && !after.roles(1).contains(.quality))
    }

    @Test func aMissedRunStartedOnTheWatchCountsForToday() {
        var coach = trainer(day: 2)
        #expect(coach.take([recorded(2, km: 6, id: "0-1-q")]) == ["0-1-q"])
        #expect(coach.log.completions["0-1-q"]?.day == start + 2)
        #expect(coach.roles(2).contains(.quality) && !coach.roles(1).contains(.quality))
        #expect(coach.roles(2).contains(.easy) && coach.log.completions["0-2-e"] == nil, "today's own run is still open")
        // The iPhone can also hear of it days later.
        var later = trainer(day: 5)
        #expect(later.take([recorded(2, km: 6, id: "0-1-q")]) == ["0-1-q"])
        #expect(later.log.completions["0-1-q"]?.day == start + 2)
    }

    @Test func aRunOnADayWithoutOneIsTheMissedOne() {
        // Friday's steady run, on Saturday.
        var coach = trainer(day: 5)
        #expect(coach.take([recorded(5, km: 7)]) == ["0-4-g"])
        #expect(coach.log.completions["0-4-g"]?.day == start + 5)
        #expect(coach.restText(on: start + 4) == "Steady run moved to Saturday.")
        // A short one isn't, and neither is one after a day where nothing was missed. Tuesday's hills are too long ago then.
        var short = trainer(day: 5), other = trainer(day: 3)
        #expect(short.take([recorded(5, km: 1)]).isEmpty)
        other.finish(other.run(2))
        #expect(other.take([recorded(3, km: 6)]).isEmpty)
    }

    @Test func todaysRunComesFirst() {
        var coach = trainer(day: 2)
        #expect(coach.take([recorded(2, km: 6)]) == [coach.run(2).id])
        // Too short for today's run, it isn't yesterday's either.
        var short = trainer(day: 2)
        #expect(short.take([recorded(2, km: 1)]).isEmpty)
        // Ticked off by hand before its recording arrived.
        var ticked = trainer(day: 2)
        ticked.finish(ticked.run(2))
        #expect(ticked.take([recorded(2, km: 6)]).isEmpty)
        ticked.attach()
        #expect(ticked.log.completions["0-2-e"]?.workoutID != nil)
    }

    @Test func strengthIsDoneLateFromTheWatch() throws {
        let day = try #require((0 ..< 6).first { trainer(day: $0).roles($0).contains(.strength) })
        var coach = trainer(day: day + 1)
        let session = try #require(coach.missed.first { $0.activity == .strength })
        #expect(coach.take([recorded(day + 1, .strength)]) == [session.id])
        #expect(coach.log.completions[session.id]?.day == start + day + 1)
    }

    @Test func noSecondStrengthCoreOrYoga() {
        for day in 1 ..< 40 {
            let coach = trainer(day: day), todays = coach.sessions(on: start + day).map(\.activity)
            #expect(coach.missed.allSatisfy { $0.day < coach.today && ($0.activity == .run || !todays.contains($0.activity)) })
        }
    }

    @Test func itIsOfferedThroughTheDayOfTheNextRun() {
        // Runs are on Tuesday, Wednesday, Friday and Sunday.
        func days(_ run: Int) -> [Int] { (run + 1 ... run + 6).filter { trainer(day: $0).offer(run) != nil } }
        #expect(days(1) == [2])
        #expect(days(2) == [3, 4])
        #expect(days(4) == [5, 6])
        #expect(days(6) == [7, 8])
        // From the Watch too, and by a recording on a day without a run.
        var sunday = trainer(day: 6), thursday = trainer(day: 3)
        #expect(sunday.take([recorded(6, km: 7, id: "0-4-g")]) == ["0-4-g"])
        #expect(sunday.log.completions["0-4-g"]?.day == start + 6)
        #expect(thursday.take([recorded(3, km: 6)]) == ["0-2-e"])
        // Moved to Saturday and not done there either, it's still offered on Sunday.
        var saturday = trainer(day: 5)
        saturday.bring(4)
        #expect(saturday.later(6).offer(4) != nil)
        #expect(saturday.later(7).offer(4) == nil)

        var done = trainer(day: 2)
        done.finish(done.run(1))
        #expect(!done.missed.contains { $0.activity == .run })
    }

    @Test func doingOneLateBringsNoOlderOneBack() {
        // Tuesday's and Wednesday's runs were missed.
        var coach = trainer(day: 3)
        coach.bring(2)
        #expect(!coach.missed.contains { $0.activity == .run })
        coach.finish(coach.run(3))
        #expect(!coach.missed.contains { $0.activity == .run })
    }

    @Test func aLaterRunDoesNotPushALateOneAhead() throws {
        var coach = trainer(day: 2)
        coach.bring(1)
        let friday = coach.run(4), offer = try #require(coach.offerToday(friday))
        #expect(offer.move.swapped == ["0-2-e"])
        coach.log.move(friday.id, offer.move)
        #expect(coach.day(of: "0-1-q") == start + 2)
    }

    @Test func anExtraRunOnADayWithItsOwnIsNotTheMissedOne() {
        for first in [3.2, 9] {
            var coach = trainer(day: 2)
            _ = coach.take([recorded(2, km: first)])
            _ = coach.take(Array(coach.log.workouts.values) + [recorded(2, km: 12.2 - first)])
            #expect(coach.log.completions.keys.sorted() == ["0-2-e"])
        }
    }

    @Test func aRunTickedByHandTakesItsOwnRecording() {
        var coach = trainer(day: 2)
        coach.finish(coach.run(1))
        coach.log.completions["0-1-q"]?.effort = 7
        let run = recorded(2, km: 6, id: "0-1-q")
        _ = coach.take([run])
        #expect(coach.log.completions.keys.sorted() == ["0-1-q"])
        let done = coach.log.completions["0-1-q"]
        #expect(done?.workoutID == run.id && done?.day == start + 2 && done?.effort == 7)
        #expect(coach.roles(2).contains(.quality) && !coach.roles(1).contains(.quality))
    }

    @Test func whatIsListedIsWhatTodayGets() throws {
        for feeling in [Feeling.tired, .ache, .short] {
            for day in 0 ..< 14 {
                var coach = trainer(day: day + 1)
                coach.log.feelings[start.number + day] = feeling
                for session in coach.missed {
                    let offer = try #require(coach.offerToday(session))
                    #expect(offer.today.contains(session.line(coach.format)))
                    #expect(session.activity == session.role.activity)
                }
            }
        }
        // A day with pain asked for rest, so nothing was missed.
        var sore = trainer(day: 2)
        sore.log.feelings = [start.number + 1: .pain]
        #expect(sore.missed.isEmpty)
    }

    @Test func notWithPainNorRightBeforeTheRace() {
        var sore = trainer(day: 2)
        sore.log.feelings[start.number + 2] = .pain
        #expect(sore.missed.isEmpty)
        let race = trainer(day: 0).plan.raceDay - start
        for left in 0 ... 6 { #expect(trainer(day: race - left).missed.isEmpty) }
        #expect(!trainer(day: race - 7).missed.isEmpty)
    }

    @Test func anEasyRunWaitsBehindAKeyRun() {
        // With five runs, Wednesday is easy and Thursday goal pace.
        let coach = Trainer(settings { $0.plan = .time; $0.weeklyKm = 40 }, log: TrainingLog(), today: start + 3)
        #expect(coach.offer(2)?.caution == "Steady run is today too, and it matters more. I would do only that one.")
    }
}
