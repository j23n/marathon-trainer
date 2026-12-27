import Foundation
import Testing
import TrainerCore
@testable import MarathonTrainer

private let start = Day(year: 2026, month: 12, day: 28)

/// A folder and defaults of its own, so a test never touches a real plan.
private struct Place {
    let storage = Storage(folder: URL.temporaryDirectory.appending(path: "Tests-\(UUID().uuidString)"))
    let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: "tests-\(UUID().uuidString)")) }

    func model(on day: Day = start + 1) -> AppModel {
        AppModel(storage: storage, defaults: defaults, isConnected: false, clock: { day.date(minutes: 480) })
    }
}

private func settings() -> PlanSettings { PlanSettings(raceDay: Day(year: 2027, month: 4, day: 25), today: start) }

struct AppModelTests {
    @Test func aPlanIsThereAfterARestart() throws {
        let place = try Place()
        let model = place.model()
        #expect(model.trainer == nil)
        model.begin(settings())
        let run = try #require(model.trainer?.sessions(on: start + 1).first)
        model.finish(run)
        model.rate(run.id, effort: 7)

        let again = place.model()
        #expect(again.trainer?.settings == model.trainer?.settings)
        #expect(again.trainer?.log.completions[run.id]?.effort == 7)
    }

    @Test func aReopenedSessionIsOpenAgain() throws {
        let model = try Place().model()
        model.begin(settings())
        let run = try #require(model.trainer?.sessions(on: start + 1).first)
        model.finish(run)
        model.reopen(run)
        #expect(model.trainer?.isDone(run) == false)
    }

    @Test func aLaterRunIsDoneToday() throws {
        let place = try Place()
        // The day before the plan starts.
        let model = place.model(on: start - 1)
        model.begin(settings())
        #expect(model.shownDay == start)
        let run = try #require(model.trainer?.sessions(on: start + 1).first)
        model.doToday(run)
        #expect(model.shownDay == start - 1)
        #expect(model.trainer?.sessions(on: start - 1).map(\.id) == [run.id])

        let again = place.model(on: start - 1)
        #expect(again.shownDay == start - 1)
        let moved = try #require(again.trainer?.session(id: run.id))
        again.putBack(moved)
        #expect(again.trainer?.sessions(on: start + 1).first == run)
    }

    @Test func aNewPlanKeepsTheOldFile() throws {
        let place = try Place()
        let model = place.model()
        model.begin(settings())
        model.begin(settings())
        let files = try FileManager.default.contentsOfDirectory(atPath: place.storage.folder.path)
        #expect(files.contains("trainer.json"))
        #expect(files.contains { $0.hasPrefix("earlier-plan-") })
    }
}

struct HealthAccessTests {
    private struct Failure: Error {}

    /// iOS can finish a request without an error and without having shown anything.
    @Test func aRequestWithoutAPromptIsNoAnswer() async {
        #expect(await Health.ask({}, isAnswered: { false }) == false)
    }

    @Test func aFailedRequestIsNoAnswer() async {
        #expect(await Health.ask({ throw Failure() }, isAnswered: { false }) == false)
    }

    @Test func anAnswerCounts() async {
        #expect(await Health.ask({}, isAnswered: { true }))
    }
}

struct StorageTests {
    @Test func anUnreadableFileIsSetAside() throws {
        let storage = try Place().storage
        try FileManager.default.createDirectory(at: storage.folder, withIntermediateDirectories: true)
        try Data("not a plan".utf8).write(to: storage.folder.appending(path: "trainer.json"))
        #expect(storage.load() == nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: storage.folder.path)
        #expect(files.count == 1)
        #expect(files.first?.hasPrefix("unreadable-") == true)
    }
}

struct WatchRunTests {
    /// An update replaces only the runs that changed.
    @Test func aRunKeepsItsIDUntilItChanges() throws {
        let trainer = Trainer(settings(), log: TrainingLog(), today: start)
        var run = try #require(trainer.sessions(on: start + 1).first)
        let steps = try #require(run.watch)
        let id = WatchRuns.plan(run, steps).id
        #expect(WatchRuns.plan(run, steps).id == id)
        run.title += ", changed"
        #expect(WatchRuns.plan(run, steps).id != id)
    }
}
