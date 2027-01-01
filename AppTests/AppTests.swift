import Foundation
import Testing
import TrainerCore
import WorkoutKit
@testable import MarathonTrainer

private let start = Day(year: 2026, month: 12, day: 28)

/// A folder and defaults of its own, so a test never touches a real plan.
private struct Place {
    let storage = Storage(folder: URL.temporaryDirectory.appending(path: "Tests-\(UUID().uuidString)"))
    let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: "tests-\(UUID().uuidString)")) }

    func model(on day: Day = start + 1, cloud: MemoryCloud? = nil) -> AppModel {
        AppModel(storage: storage, defaults: defaults, isConnected: false, cloud: cloud, clock: { day.date(minutes: 480) })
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

    @Test func aNewPlanStartsToday() throws {
        let friday = start + 4, model = try Place().model(on: friday)
        model.begin(PlanSettings(raceDay: start + 118, today: friday))
        #expect(model.shownDay == friday)
        #expect(model.trainer?.stage == .training)
        #expect(model.trainer?.sessions(on: friday).isEmpty == false)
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

    @Test func aMissedRunIsDoneLate() throws {
        let place = try Place()
        var made = settings()
        made.sendRunsToWatch = true
        try place.storage.save(.init(settings: made, log: TrainingLog()))
        let model = place.model(on: start + 2)
        let run = try #require(model.trainer?.sessions(on: start + 1).first)
        #expect(model.isOnWatch(run))
        model.shownDay = start + 1
        model.doToday(run)
        #expect(model.shownDay == start + 2)
        #expect(model.trainer?.session(id: run.id)?.day == start + 2)
        #expect(place.model(on: start + 2).trainer?.session(id: run.id)?.day == start + 2)
        // Wednesday has a run of its own, so on Thursday it's gone from the Watch.
        #expect(!place.model(on: start + 3).isOnWatch(run))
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

struct TargetTests {
    @Test func keepingTheTargetStaysAfterARestart() throws {
        let place = try Place()
        var log = TrainingLog()
        let run = RecordedWorkout(id: UUID(), activity: .run, day: start + 4, seconds: 7.1 * 280, km: 7.1)
        log.workouts[run.id] = run
        try place.storage.save(.init(settings: settings(), log: log))
        let model = place.model(on: start + 7), before = try #require(model.trainer)
        let move = try #require(before.targetMove(after: 0))
        #expect(before.pace?.goal == move.to.goal)
        model.keepTarget(from: move.week)
        #expect(model.trainer?.pace?.goal == move.from?.goal)
        #expect(place.model(on: start + 7).trainer?.targetMoves.isEmpty == true)
    }

    @Test func aNewTargetLeavesThePastAlone() throws {
        let model = try Place().model(on: start + 9)
        model.begin(settings())
        let first = try #require(model.trainer?.plan.start)
        let old = model.trainer?.plan.pace(on: first)?.goal
        model.setPace(PaceChoice(easy: 420, target: 380))
        #expect(model.trainer?.plan.pace(on: first)?.goal == old)
        #expect(abs((model.trainer?.pace?.goal ?? 0) - 380) < 0.01)
    }
}

struct NotificationTests {
    typealias Subject = Notifications.Subject

    private func model(on day: Day = start + 1) throws -> AppModel {
        let place = try Place()
        place.model(on: start).begin(settings())
        return place.model(on: day)
    }

    @Test func anIDSaysWhatItIsAbout() {
        for subject in [Subject.morning(start), .evening(start), .review(start), .finished("0-1-q", start), .howBad(start), .proposal(.ache, start)] {
            #expect(Subject(id: subject.id) == subject)
        }
        #expect(Subject(id: "before-20815") == nil)
        #expect(Subject(id: "morning") == nil)
    }

    @Test func remindersUseTheSameIDs() throws {
        let trainer = try #require(try model().trainer)
        for reminder in trainer.reminders(days: 14, minutes: 0) { #expect(Subject(id: reminder.id)?.id == reminder.id) }
    }

    @Test func tiredAsksBeforeItChangesAnything() async throws {
        let model = try model(), today = start + 1
        let planned = model.trainer?.sessions(on: today)
        let question = await model.respond(to: .morning(today), .tired)
        #expect(question?.subject == .proposal(.tired, today))
        #expect(question?.title == "Shorter and easier today?")
        #expect(model.trainer?.sessions(on: today) == planned)
        #expect(await model.respond(to: .proposal(.tired, today), .keep) == nil)
        #expect(model.trainer?.log.feelings.isEmpty == true)
        _ = await model.respond(to: .proposal(.tired, today), .change)
        #expect(model.trainer?.log.feeling(on: today) == .tired)
    }

    @Test func anAcheAsksHowBadItIs() async throws {
        let model = try model(), today = start + 1
        #expect(await model.respond(to: .morning(today), .ache)?.subject == .howBad(today))
        #expect(await model.respond(to: .howBad(today), .severe)?.subject == .proposal(.pain, today))
        _ = await model.respond(to: .proposal(.pain, today), .change)
        #expect(model.trainer?.sessions(on: today).isEmpty == true)
    }

    @Test func doneTicksOffWhatIsOpen() async throws {
        let model = try model()
        _ = await model.respond(to: .evening(start + 1), .done)
        #expect(model.trainer?.isDone(start + 1) == true)
    }

    @Test func yesterdaysNotificationChangesNothing() async throws {
        let model = try model(on: start + 2)
        #expect(await model.respond(to: .morning(start + 1), .tired) == nil)
        _ = await model.respond(to: .evening(start + 1), .done)
        _ = await model.respond(to: .proposal(.pain, start + 1), .change)
        #expect(model.trainer?.log == TrainingLog())
    }

    @Test func aTapOpensWhatItIsAbout() async throws {
        let model = try model(), run = try #require(model.trainer?.sessions(on: start + 1).first)
        _ = await model.respond(to: .review(start + 7), nil)
        #expect(model.tab == .progress)
        _ = await model.respond(to: .morning(start + 1), .see)
        #expect(model.tab == .today && model.link == .session(run.id))
        _ = await model.respond(to: .finished(run.id, start + 1), nil)
        #expect(model.link == .review(run.id))
    }
}

struct WidgetTests {
    /// The copy for the widgets follows every change, and reading it changes nothing.
    @Test func theCopyFollowsThePlan() throws {
        let place = try Place(), copy = try Place().storage
        let model = AppModel(storage: place.storage, widgets: copy, defaults: place.defaults, isConnected: false, clock: { (start + 1).date(minutes: 480) })
        #expect(copy.peek() == nil)
        model.begin(settings())
        let run = try #require(model.trainer?.sessions(on: start + 1).first)
        model.finish(run)
        #expect(copy.peek()?.log == model.trainer?.log)
        try Data("not a plan".utf8).write(to: copy.folder.appending(path: "trainer.json"))
        #expect(copy.peek() == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: copy.folder.path) == ["trainer.json"])
    }

    @Test func linksComeBack() throws {
        for link in [WidgetLink.today, .progress, .race] { #expect(WidgetLink(try #require(link.url)) == link) }
        #expect(WidgetLink(try #require(URL(string: "https://example.com/today"))) == nil)
    }
}

/// A new `Place` is the app after it was deleted and installed again. The cloud stays.
struct BackupTests {
    private let cloud = MemoryCloud()

    /// A plan with one finished run, made by an app that is gone now. Returns the run.
    private func leavePlan(_ made: PlanSettings = settings()) throws -> Session {
        let model = try Place().model(cloud: cloud)
        model.begin(made)
        let run = try #require(model.trainer?.sessions(on: start + 1).first)
        model.finish(run)
        return run
    }

    @Test func aPlanComesBackAfterTheAppWasDeleted() throws {
        var made = settings()
        made.name = "Alex"
        let run = try leavePlan(made)

        let place = try Place()
        let model = place.model(cloud: cloud)
        #expect(model.trainer == nil)
        let found = try #require(model.foundBackup)
        #expect(found.settings.name.isEmpty)
        model.restore(found)
        #expect(model.foundBackup == nil)
        #expect(model.trainer?.settings == found.settings(name: ""))
        #expect(model.trainer?.isDone(run) == true)

        let again = place.model(cloud: cloud)
        #expect(again.foundBackup == nil)
        #expect(again.trainer?.isDone(run) == true)
    }

    @Test func aNewPlanTakesTheBackupsPlace() throws {
        _ = try leavePlan()
        let model = try Place().model(cloud: cloud)
        #expect(model.foundBackup != nil)
        model.begin(settings())
        #expect(model.foundBackup == nil)
        #expect(CloudBackup(store: cloud).load()?.log.completions.isEmpty == true)
    }

    /// The backup can arrive after a new plan was made.
    @Test func aLateBackupIsKeptUntilThePersonAnswers() throws {
        let place = try Place()
        place.model().begin(settings())
        let run = try leavePlan()

        let model = place.model(cloud: cloud)
        #expect(model.foundBackup != nil)
        model.toggleEasier(2)
        #expect(CloudBackup(store: cloud).load()?.log.completions[run.id] != nil)

        model.declineBackup()
        #expect(model.foundBackup == nil)
        #expect(CloudBackup(store: cloud).load()?.log.easierWeeks == [2])
        #expect(model.trainer?.isDone(run) == false)
    }

    @Test func aDeclinedPlanIsNotOfferedAgain() throws {
        _ = try leavePlan()
        let other = try #require(cloud.data(forKey: "backup"))
        let place = try Place()
        place.model().begin(settings())
        place.model(cloud: cloud).declineBackup()
        // The other iPhone saves its plan again.
        cloud.set(other, forKey: "backup")
        #expect(place.model(cloud: cloud).foundBackup == nil)
    }

    /// The first launch after the update that brought backups.
    @Test func aPlanFromBeforeBackupsIsBackedUp() async throws {
        let place = try Place()
        try place.storage.save(.init(settings: settings(), log: TrainingLog()))
        await place.model(cloud: cloud).refresh()
        let backup = try #require(CloudBackup(store: cloud).load())
        #expect(place.storage.load()?.plan == backup.plan)
        #expect(place.model(cloud: cloud).foundBackup == nil)
    }

    @Test func anUnreadableBackupIsKept() throws {
        let data = Data("not a plan".utf8)
        cloud.set(data, forKey: "backup")
        let model = try Place().model(cloud: cloud)
        #expect(model.foundBackup == nil)
        model.begin(settings())
        #expect(cloud.data(forKey: "unreadable") == data)
        #expect(CloudBackup(store: cloud).load() != nil)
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

    @Test func trainingAlertsByZoneAndTheRaceByPace() throws {
        let trainer = Trainer(settings(), log: TrainingLog(), today: start)
        func alert(_ run: Session) throws -> (any WorkoutAlert)? {
            guard case let .custom(workout) = WatchRuns.plan(run, try #require(run.watch)).workout else { return nil }
            return workout.blocks.first?.steps.first?.step.alert
        }
        let easy = try #require(trainer.sessions(on: start + 2).first { $0.badge == .easy })
        #expect(try (alert(easy) as? HeartRateZoneAlert)?.zone == 2)
        // The heart is too slow for 45 seconds uphill.
        let hills = try #require(trainer.sessions(on: start + 1).first { $0.badge == .hills })
        #expect(try alert(hills) == nil)
        #expect(try alert(try #require(trainer.race)) is SpeedRangeAlert)
    }
}
