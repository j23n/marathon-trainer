import Foundation
import Testing
@testable import TrainerCore

private let start = Day(year: 2026, month: 12, day: 28)
private let km = TrainerCore.Formatter(.km)

private func workout(_ activity: Activity, day: Int, seconds: Double, km: Double? = nil, pulse: Double? = nil, calories: Double? = nil, elevation: Double? = nil) -> RecordedWorkout {
    RecordedWorkout(id: UUID(), activity: activity, day: start + day, seconds: seconds, km: km, averagePulse: pulse, calories: calories, elevation: elevation)
}

struct FigureTests {
    @Test func aRunHasItsOwnNumbers() {
        let run = workout(.run, day: 1, seconds: 3348, km: 9.1, pulse: 152, calories: 640.4, elevation: 48.2)
        #expect(run.figures(km).map(\.value) == ["9.1 km", "55:48", "6:08 /km", "640 kcal", "48 m"])
        #expect(run.figures(km).map(\.name) == ["Distance", "Time", "Pace", "Calories", "Elevation"])
        #expect(run.figures(TrainerCore.Formatter(.mi)).last?.value == "158 ft")
    }

    @Test func otherTrainingHasTimeCaloriesAndPulse() {
        #expect(workout(.yoga, day: 0, seconds: 1512, pulse: 81, calories: 78).figures(km).map(\.value) == ["25:12", "78 kcal", "81"])
    }

    @Test func whatWasNotMeasuredStaysAway() {
        #expect(workout(.run, day: 1, seconds: 2400, km: 6, elevation: 0).figures(km).map(\.kind) == [.distance, .time, .pace])
        #expect(workout(.core, day: 1, seconds: 754, calories: 0).figures(km).map(\.kind) == [.time])
    }

    @Test func aSessionShowsItsWorkoutAndEffort() throws {
        var coach = Trainer(settings(), log: TrainingLog(), today: start + 1)
        let hills = try #require(coach.sessions(on: start + 1).first)
        coach.log.completions[hills.id] = Completion(hills)
        coach.log.completions[hills.id]?.effort = 8
        #expect(coach.workout(for: hills) == nil)
        #expect(coach.figures(for: hills).isEmpty)
        let run = workout(.run, day: 1, seconds: 2400, km: 6.1)
        coach.log.workouts[run.id] = run
        coach.attach()
        #expect(coach.workout(for: hills) == run)
        #expect(coach.figures(for: hills).last == Figure(.effort, "8 of 10"))
    }

    /// Files from before calories and elevation were read.
    @Test func anOlderWorkoutStillOpens() throws {
        let run = workout(.run, day: 1, seconds: 2400, km: 6.1, calories: 429, elevation: 32)
        let text = String(decoding: try JSONEncoder().encode(run), as: UTF8.self)
            .replacingOccurrences(of: "calories", with: "unknown1").replacingOccurrences(of: "elevation", with: "unknown2")
        let old = try JSONDecoder().decode(RecordedWorkout.self, from: Data(text.utf8))
        #expect(old.km == 6.1)
        #expect(old.calories == nil && old.elevation == nil)
    }
}
