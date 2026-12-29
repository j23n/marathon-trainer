import Foundation
import Testing
@testable import TrainerCore

private let start = Day(year: 2026, month: 12, day: 28)
private let zones = HeartZones(starts: [132, 146, 159, 172])!

/// A run with a steady part every three minutes.
private func run(_ day: Int, minutes: Int = 45, beats: Double = 139, pace: Double) -> RecordedWorkout {
    let parts = [SteadyPart](repeating: SteadyPart(beats: beats, seconds: 180, km: 180 / pace), count: minutes / 3)
    return RecordedWorkout(id: UUID(), activity: .run, day: start + day, seconds: Double(minutes) * 60, km: Double(minutes) * 60 / pace, steady: parts)
}

private func trainer(day: Int, _ runs: [RecordedWorkout], zones used: HeartZones? = zones, _ change: (inout PlanSettings) -> Void = { _ in }, log: (inout TrainingLog) -> Void = { _ in }) -> Trainer {
    var made = TrainingLog()
    made.zones = used
    for run in runs { made.workouts[run.id] = run }
    log(&made)
    return Trainer(settings(change), log: made, today: start + day)
}

struct HeartZoneTests {
    @Test func beatsBelongToOneZone() {
        #expect([90, 131.9, 132, 145.9, 146, 160, 172, 200].map(zones.zone) == [.one, .one, .two, .two, .three, .four, .five, .five])
        #expect(Zone.allCases.map(zones.text) == ["Below 132 bpm", "132–145 bpm", "146–158 bpm", "159–171 bpm", "172 bpm and up"])
        // Apple's own zones can begin between two beats. What is shown has to agree with where a beat belongs.
        let uneven = HeartZones(starts: [131.4, 145.6, 158, 171.2])!
        #expect(uneven.text(.two) == "132–145 bpm" && uneven.zone(of: 132) == .two && uneven.zone(of: 145) == .two && uneven.zone(of: 146) == .three)
    }

    @Test func onlyFiveRisingZonesCount() {
        #expect(HeartZones(starts: [132, 146, 159]) == nil)
        #expect(HeartZones(starts: [132, 146, 146, 172]) == nil)
        #expect(HeartZones(starts: []) == nil)
    }

    @Test func trainingGoesByZonesAndOnlyTheRaceByPace() throws {
        for distance in RaceDistance.allCases { for kind in PlanKind.allCases { for known in [nil, zones] {
            let coach = trainer(day: 0, [], zones: known) { $0.distance = distance; $0.plan = kind }
            for session in (0 ..< coach.plan.weekCount).flatMap({ coach.plan.week($0).joined() }) where session.activity == .run {
                let words = [session.target ?? ""] + session.steps.map(\.detail), parts = session.watch?.blocks.flatMap(\.parts) ?? []
                #expect(words.contains { $0.contains("/km") } == session.isRace && !words.contains(""), "\(session.title): \(words)")
                #expect(parts.allSatisfy { ($0.pace != nil) == session.isRace })
                #expect(!session.isRace || parts.allSatisfy { $0.zone == nil })
                // Short repeats are over before the heart rate shows them.
                let isShort = [.hills, .intervals].contains(session.badge)
                #expect(session.isRace || (session.zone == nil) == isShort, "\(session.title)")
                #expect(session.isRace || parts.contains { $0.zone != nil } != isShort)
                if known != nil, session.badge == .easy, kind != .runWalk { #expect(session.target == "Zone 2, 132–145 bpm") }
            }
        } } }
    }

    @Test func thePlanIsTheSameWithoutZones() {
        let with = trainer(day: 0, []).plan, without = trainer(day: 0, [], zones: nil).plan
        for week in 0 ..< with.weekCount { #expect(with.week(week).map { $0.map(\.watch) } == without.week(week).map { $0.map(\.watch) }) }
    }

    @Test func aFileFromBeforeStillOpens() throws {
        var log = TrainingLog()
        let recorded = run(1, pace: 400)
        log.workouts[recorded.id] = recorded
        log.zones = zones
        let data = try JSONEncoder().encode(log)
        #expect(try JSONDecoder().decode(TrainingLog.self, from: data) == log)
        let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"zones\"", with: "\"other\"").replacingOccurrences(of: "\"steady\"", with: "\"another\"")
        let read = try JSONDecoder().decode(TrainingLog.self, from: Data(old.utf8))
        #expect(read.zones == nil && read.workouts[recorded.id]?.steady == nil && read.workouts.count == 1)
    }
}

struct SteadyPartTests {
    /// An hour at 6:00 a km and 140 beats, measured every five seconds.
    private let pulse = pulse(minutes: 60)
    private let distance = distance(minutes: 60)

    private static func pulse(minutes: Int) -> [(time: Double, beats: Double)] {
        (0 ..< minutes * 12).map { (step: Int) -> (time: Double, beats: Double) in
            let time = Double(step * 5), beats = Double(140 + step % 3)
            return (time, beats)
        }
    }

    private static func distance(minutes: Int) -> [(from: Double, to: Double, km: Double)] {
        (0 ..< minutes * 12).map { (step: Int) -> (from: Double, to: Double, km: Double) in
            let from = Double(step * 5)
            return (from, from + 5, 5 / 360)
        }
    }

    @Test func anEvenRunIsSteadyAfterTheStart() {
        let parts = SteadyPart.find(pulse: pulse, distance: distance)
        // From minute 5 on, in parts of three minutes.
        #expect(parts.count == 18)
        #expect(parts.allSatisfy { abs($0.beats - 141) < 0.2 && $0.km == 0.5 && $0.seconds == 180 })
    }

    @Test func aPauseAndAChangeOfEffortDoNotCount() {
        // A break of two minutes from minute 20.
        let paused = SteadyPart.find(pulse: pulse, distance: distance.filter { $0.from < 1200 || $0.from >= 1320 })
        #expect(paused.count == 17)
        // A hard minute every four.
        let uneven = pulse.map { point in (time: point.time, beats: Int(point.time) % 240 < 60 ? point.beats + 20 : point.beats) }
        #expect(SteadyPart.find(pulse: uneven, distance: distance).count < 6)
        #expect(SteadyPart.find(pulse: [], distance: distance).isEmpty && SteadyPart.find(pulse: pulse, distance: []).isEmpty)
        // The iPhone and the Watch both measured it.
        #expect(SteadyPart.find(pulse: pulse, distance: distance + distance).isEmpty)
    }

    @Test func aLongRunCountsOnlyForItsFirstPart() {
        let long = SteadyPart.find(pulse: Self.pulse(minutes: 180), distance: Self.distance(minutes: 180))
        #expect(long.count == 20)
    }
}

struct CalibrationTests {
    @Test func theModelsOwnPacesGiveItsFitnessBack() throws {
        for distance in RaceDistance.allCases { for seconds in [2400.0, 3120, 4200] {
            let pace = Pace(Fitness(seconds: seconds), for: distance)
            for (beats, held) in [(139.0, pace.easyAverage), (152.5, pace.steady), (165.5, pace.threshold)] {
                let found = try #require(ZoneCalibration([run(0, beats: beats, pace: held)], zones: zones).fitness(for: distance))
                #expect(abs(found.seconds - seconds) < 5, "\(beats) bpm")
            }
        } }
        #expect(ZoneCalibration([run(0, minutes: 27, pace: 400)], zones: zones).fitness(for: .full) == nil)
        // Neither jogging in zone 1 nor sprinting in zone 5 says anything.
        #expect(ZoneCalibration([run(0, beats: 120, pace: 500), run(1, beats: 180, pace: 280)], zones: zones).fitness(for: .full) == nil)
    }

    @Test func fasterAtTheSameHeartRateMovesTheTarget() throws {
        let move = try #require(trainer(day: 7, [run(1, pace: 385), run(3, pace: 385)]).targetMove(after: 0))
        #expect(move.cause == .heartRate && move.to.goal < 360)
        // The same pace at a higher heart rate is the opposite.
        let slower = trainer(day: 7, [run(1, beats: 150, pace: 400), run(3, beats: 150, pace: 400)])
        let down = try #require(slower.targetMove(after: 0))
        #expect(down.cause == .heartRate && down.to.goal > 360 && down.to.goal < 360 * 1.021)
        #expect(slower.review(0).text == "Your heart rate was higher than your pace suggests.")
        // What was planned changes nothing, and neither do runs without zones.
        #expect(trainer(day: 7, [run(1, pace: 402), run(3, pace: 402)]).targetMoves.isEmpty)
        #expect(trainer(day: 7, [run(1, beats: 150, pace: 400), run(3, beats: 150, pace: 400)], zones: nil).targetMoves.isEmpty)
    }

    @Test func itSettlesWhereTheRunsAre() {
        let runs = (0 ..< 10).flatMap { [run($0 * 7 + 1, pace: 430), run($0 * 7 + 4, pace: 430)] }
        let made = trainer(day: 70, runs), aim = Pace(Fitness(easy: 430, for: .full), for: .full).goal
        #expect(abs((made.pace?.goal ?? 0) / aim - 1) < 0.021)
        // It moves in one direction and then stays.
        let goals = made.targetMoves.map(\.to.goal)
        #expect(goals == goals.sorted() && made.targetMoves.count < 8)
    }

    @Test func aFastRunAndTheHeartRateDoNotTakeTurns() {
        // A race early on says faster, and the heart rate says slower ever since.
        let race = RecordedWorkout(id: UUID(), activity: .run, day: start + 6, seconds: 10 * 290, km: 10)
        let runs = [race] + (0 ..< 14).flatMap { [run($0 * 7 + 1, pace: 425), run($0 * 7 + 4, pace: 425)] }
        let goals = [360] + trainer(day: 98, runs).targetMoves.map(\.to.goal)
        let isSlower = zip(goals, goals.dropFirst()).map { $0.0 < $0.1 }
        let turns = zip(isSlower, isSlower.dropFirst()).count { $0.0 != $0.1 }
        #expect(turns <= 1, "\(goals)")
    }

    @Test func aWeekThatHurtChangesNothing() {
        let sick: (inout TrainingLog) -> Void = { log in for day in 2 ... 4 { log.feelings[start.number + day] = .tired } }
        #expect(trainer(day: 7, [run(1, beats: 150, pace: 400), run(3, beats: 150, pace: 400)], log: sick).targetMoves.isEmpty)
    }

    @Test func theFirstEstimateOfABeginnerFollowsTheHeartRate() throws {
        let beginner: (inout PlanSettings) -> Void = { $0.setPace(PaceChoice(easy: 450, target: 410, isBeginner: true), from: nil) }
        // Too fast for easy runs, which their pace alone wouldn't show.
        let runs = [run(1, beats: 152.5, pace: 440), run(8, beats: 152.5, pace: 440)]
        let guided = try #require(trainer(day: 14, runs, beginner).pace), plain = try #require(trainer(day: 14, runs, zones: nil, beginner).pace)
        #expect(abs(guided.steady - 440) < 1 && guided.easyAverage > 470 && abs(plain.easyAverage - 440) < 1)
    }

    @Test func theStartComesFromTheHeartRateToo() throws {
        let runs = [run(-3, beats: 152.5, pace: 380), run(-9, beats: 152.5, pace: 380)]
        let easy = try #require(Baseline(runs, zones: zones, today: start)?.easyPace(for: .full))
        #expect(easy > 405)
        #expect(Baseline(runs, today: start)?.easyPace(for: .full) == 380)
    }

    @Test func aZoneShowsThePaceThatWasRun() {
        let lines = trainer(day: 7, [run(1, pace: 402), run(3, pace: 402), run(5, minutes: 9, beats: 165, pace: 310)]).zoneLines
        #expect(lines.map(\.isMeasured) == [false, true, false, false, false])
        #expect(lines[1].pace.map { abs($0 - 402) < 1 } == true && lines[1].beats == "132–145 bpm")
        #expect(lines[2].pace != nil && lines[3].pace != nil && lines[0].pace == nil && lines[4].pace == nil)
        // Zones that Apple Health doesn't give are still there by name.
        #expect(trainer(day: 7, [], zones: nil).zoneLines.allSatisfy { $0.beats == nil && !$0.isMeasured })
    }
}
