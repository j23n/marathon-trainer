import Foundation
import Observation
import os
import SwiftUI
import TrainerCore

/// Holds the plan and what happened so far, and keeps reminders, the Watch and Apple Health in step with it.
@Observable
final class AppModel {
    /// `nil` until someone has set up a plan.
    private(set) var trainer: Trainer?
    private(set) var body: BodyReport?
    private(set) var watchAccess: WatchRuns.Access?
    private(set) var remindersDeclined = false
    /// A plan in iCloud that isn't the one on this iPhone. It waits for the person's answer.
    private(set) var foundBackup: Backup?
    /// Whether the person has answered what this app may read and save in Apple Health.
    private(set) var hasAnsweredHealth: Bool
    /// Whether Apple Health lets this app save workouts. It can change in Settings at any time, so `refresh()` looks again.
    private(set) var canSaveToHealth = true
    /// The day on screen in Today.
    var shownDay: Day
    var tab = Tab.today

    enum Tab: Hashable { case today, plan, progress, race }

    private let storage: Storage
    private let defaults: UserDefaults
    private let clock: () -> Date
    /// `nil` in demos and tests, unless they bring their own.
    private let cloud: CloudBackup?
    /// The id of the plan on this iPhone.
    private var planID = UUID()
    /// Off in demos, so that they never touch the person's Health, Watch or reminders.
    private let isConnected: Bool
    private let health = Health()
    private let watch = WatchRuns()
    private let notifications = Notifications()
    private var isListening = false
    private var syncing: Task<Void, Never>?
    private let log = Logger(subsystem: "MarathonTrainer", category: "Model")

    init(storage: Storage = .standard(), defaults: UserDefaults = .standard, isConnected: Bool = true, cloud: (any CloudStore)? = nil, clock: @escaping () -> Date = { .now }) {
        self.storage = storage
        self.defaults = defaults
        self.isConnected = isConnected
        self.clock = clock
        self.cloud = cloud.map { CloudBackup(store: $0) }
        hasAnsweredHealth = defaults.bool(forKey: Self.healthKey)
        shownDay = Day(clock())
        if let saved = storage.load() { open(saved) }
        shownDay = firstShownDay
        checkBackup()
        self.cloud?.watch { [weak self] in self?.checkBackup() }
    }

    /// Today, or the plan's first day while nothing is planned before it.
    private var firstShownDay: Day {
        guard let trainer, today < trainer.plan.start, trainer.sessions(on: today).isEmpty else { return today }
        return trainer.plan.start
    }

    private func open(_ saved: Storage.Contents) {
        trainer = Trainer(saved.settings, log: saved.log, today: today)
        planID = saved.plan ?? planID
        if saved.plan == nil { saveFile() }
    }

    #if DEBUG
    func show(_ body: BodyReport) { self.body = body }
    #endif

    var now: Date { clock() }
    var today: Day { Day(clock()) }

    // MARK: Changing things

    /// Every change goes through here: it's saved at once, and everything outside the app follows.
    private func change(_ edit: (inout PlanSettings, inout TrainingLog) -> Void) {
        guard let old = trainer else { return }
        var settings = old.settings, record = old.log
        edit(&settings, &record)
        set(settings, record)
    }

    private func set(_ settings: PlanSettings, _ record: TrainingLog) {
        trainer = Trainer(settings, log: record, today: today)
        save()
        sync()
    }

    private func save() {
        saveFile()
        backUp()
    }

    private func saveFile() {
        guard let trainer else { return }
        do {
            try storage.save(.init(plan: planID, settings: trainer.settings, log: trainer.log))
        } catch {
            log.error("Saving failed: \(error)")
        }
    }

    func begin(_ settings: PlanSettings) {
        // Whoever sets up a new plan has passed the one in iCloud by.
        forgetFoundBackup()
        replace(with: settings, TrainingLog(), id: UUID())
        Task { await askForAccess() }
    }

    private func replace(with settings: PlanSettings, _ record: TrainingLog, id: UUID) {
        storage.setAside("earlier-plan")
        planID = id
        set(settings, record)
        shownDay = firstShownDay
        tab = .today
    }

    /// Asks for what the plan's settings need, then catches up.
    private func askForAccess() async {
        guard let settings = trainer?.settings else { return }
        if isConnected, !settings.reminders.isOff { remindersDeclined = await !notifications.ask() }
        if settings.sendRunsToWatch { await askForWatch() }
        await refresh()
    }

    func update(_ edit: (inout PlanSettings) -> Void) { change { settings, _ in edit(&settings) } }

    /// The new mix starts today and leaves earlier days as they were.
    func setMix(_ mix: Mix) { change { settings, _ in settings.setMix(mix, from: self.today) } }

    func setFeeling(_ feeling: Feeling, on day: Day) { change { _, log in log.feelings[day.number] = feeling } }

    /// Brings a later session forward to today, and shows today.
    func doToday(_ session: Session) {
        guard let offer = trainer?.bringForward(session) else { return }
        change { _, log in log.move(session.id, offer.move) }
        shownDay = today
    }

    func putBack(_ session: Session) { change { _, log in log.putBack(session.id) } }

    func toggleEasier(_ week: Int) {
        change { _, log in
            if log.easierWeeks.remove(week) == nil { log.easierWeeks.insert(week) }
        }
    }

    func toggleSet(_ key: String) {
        change { _, log in
            if log.sets.remove(key) == nil { log.sets.insert(key) }
        }
    }

    func rate(_ id: String, effort: Int) { change { _, log in log.completions[id]?.effort = effort } }

    func finish(_ session: Session) {
        change { _, log in log.completions[session.id] = Completion(session) }
        guard isConnected, let trainer, trainer.settings.saveToHealth, hasAnsweredHealth, session.day == today, session.activity != .run else { return }
        Task {
            guard let saved = await health.save(session, end: now) else { return }
            if self.trainer?.log.completions[session.id] != nil {
                change { _, log in log.completions[session.id]?.savedID = saved }
            } else {
                await health.delete(saved)
            }
        }
    }

    func reopen(_ session: Session) {
        guard let completion = trainer?.log.completions[session.id] else { return }
        change { _, log in
            log.completions[session.id] = nil
            if let workout = completion.workoutID { log.ignored.insert(workout) }
        }
        if let saved = completion.savedID, isConnected { Task { await health.delete(saved) } }
    }

    func answer(_ review: WeekReview, accept: Bool) {
        guard let suggestion = review.suggestion, let trainer else { return }
        let next = trainer.plan.monday(of: review.week + 1)
        // The week after the reviewed one has begun by now, so what changes starts today.
        let from = max(next, today)
        change { settings, log in
            log.answers[review.week] = accept
            guard accept else { return }
            switch suggestion {
            case .easierNextWeek: log.easierWeeks.insert(review.week + 1)
            case let .rebuild(base, _): log.rebuilds[review.week + 1] = base
            case let .slowerPaces(effort), let .fasterPaces(effort), let .newBest(effort, _): settings.setEffort(effort, from: from)
            case let .strength(count, _):
                var mix = settings.mix(on: from)
                mix.strength = count
                settings.setMix(mix, from: from)
            }
        }
    }

    // MARK: The backup in iCloud

    private static let declinedKey = "declinedBackups"

    /// Looks for a plan in iCloud that this iPhone doesn't have.
    private func checkBackup() {
        guard let backup = cloud?.load() else { return foundBackup = nil }
        let isDeclined = (defaults.stringArray(forKey: Self.declinedKey) ?? []).contains(backup.plan.uuidString)
        foundBackup = trainer == nil || (backup.plan != planID && !isDeclined) ? backup : nil
    }

    /// Saves this iPhone's plan to iCloud, unless another one there still waits for an answer.
    private func backUp() {
        guard let cloud, let trainer, foundBackup == nil else { return }
        do {
            try cloud.save(Backup(of: planID, trainer.settings, log: trainer.log, saved: now))
        } catch {
            log.error("Saving to iCloud failed: \(error)")
        }
    }

    /// Goes on with a plan from iCloud. A plan that's already here is set aside.
    func restore(_ backup: Backup, injury: Injury) {
        foundBackup = nil
        replace(with: backup.settings(name: trainer?.settings.name ?? "", injury: injury), backup.log, id: backup.plan)
        Task {
            // iOS forgets what was allowed when the app is deleted.
            if isConnected, !hasAnsweredHealth { _ = await connectHealth() }
            await askForAccess()
        }
    }

    /// Keeps the plan on this iPhone, which then takes the other one's place in iCloud.
    func declineBackup() {
        forgetFoundBackup()
        backUp()
    }

    private func forgetFoundBackup() {
        guard let backup = foundBackup else { return }
        defaults.set((defaults.stringArray(forKey: Self.declinedKey) ?? []) + [backup.plan.uuidString], forKey: Self.declinedKey)
        foundBackup = nil
    }

    // MARK: Apple Health

    enum HealthAnswer: Equatable {
        /// iOS never showed its page, so nobody could answer.
        case noPrompt
        /// Where the person's running stands. It is empty without runs and without permission alike.
        case answered(Baseline?)
    }

    private static let healthKey = "askedHealth"

    private func rememberHealthAnswer() {
        canSaveToHealth = health.canSave
        hasAnsweredHealth = true
        defaults.set(true, forKey: Self.healthKey)
        start()
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Puts a run into Health for checks in the simulator.
    func addSampleRun() async { await health.addSampleRun(end: now) }
    #endif

    /// Asks for access and reads where the person's running stands.
    func connectHealth() async -> HealthAnswer {
        guard Health.isAvailable, await health.ask() else { return .noPrompt }
        rememberHealthAnswer()
        let baseline = Baseline(await health.workouts(from: today - 56) ?? [], today: today)
        await refresh()
        return .answered(baseline)
    }

    func pulse(during workout: UUID) async -> [(minute: Double, beats: Double)] {
        #if DEBUG
        if !isConnected { return Demo.pulse }
        #endif
        return await health.pulse(during: workout)
    }

    /// Listens for new workouts, also while the app is closed.
    func start() {
        guard isConnected, Health.isAvailable, hasAnsweredHealth, !isListening else { return }
        isListening = true
        health.watch { [weak self] in await self?.refresh() }
    }

    /// Catches up with the clock and Apple Health.
    func refresh() async {
        // The file can't be read when iOS starts the app before the iPhone was first unlocked.
        if trainer == nil, let saved = storage.load() {
            open(saved)
            checkBackup()
        }
        if cloud?.isEmpty == true { backUp() }
        guard let current = trainer else { return }
        if current.today != today {
            if shownDay == current.today { shownDay = today }
            trainer = Trainer(current.settings, log: current.log, today: today)
        }
        guard isConnected else { return }
        // Access can also be given in Settings, without the button in this app.
        if !hasAnsweredHealth, Health.isAvailable, await health.isAnswered() { rememberHealthAnswer() }
        if hasAnsweredHealth { canSaveToHealth = health.canSave }
        if hasAnsweredHealth, let first = trainer?.firstDay {
            let from = min(first, today - 7)
            let found = await health.workouts(from: from, sessions: trainer?.log.watchRuns ?? [:])
            // An empty answer can also mean that access was taken away, which is no reason to forget anything.
            if let found, !found.isEmpty, var next = trainer {
                next.log.workouts = [:]
                _ = next.take(found)
                next.attach()
                if next.log != trainer?.log { set(next.settings, next.log) }
            }
            let report = await health.body(today: today)
            body = report.isEmpty ? nil : report
        }
        remindersDeclined = await notifications.isDeclined()
        sync()
        await syncing?.value
    }

    // MARK: The Watch and reminders

    func askForWatch() async {
        guard isConnected else { return watchAccess = .ready }
        watchAccess = await watch.access()
        if watchAccess == .ready { sync() }
    }

    /// Sends one run, asking for access the first time.
    func send(_ session: Session) async {
        await askForWatch()
        guard watchAccess == .ready else { return }
        change { _, log in log.sent.insert(session.id) }
    }

    func setSendsRuns(_ on: Bool) async {
        if on {
            await askForWatch()
            guard watchAccess == .ready else { return }
        }
        update { $0.sendRunsToWatch = on }
    }

    /// The Watch shows a week ahead, so runs further out wait.
    func canSend(_ session: Session) -> Bool { session.day >= today && session.day <= today + 6 }

    func isOnWatch(_ session: Session) -> Bool {
        guard let trainer else { return false }
        return canSend(session) && (trainer.settings.sendRunsToWatch || trainer.log.sent.contains(session.id))
    }

    /// Rewrites reminders and Watch runs. Calls in quick succession end in one update with the latest plan.
    private func sync() {
        guard isConnected else { return }
        let earlier = syncing
        earlier?.cancel()
        syncing = Task {
            await earlier?.value
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let trainer else { return }
            let time = Calendar.current.dateComponents([.hour, .minute], from: now)
            await notifications.replace(with: trainer.reminders(days: Notifications.days, minutes: (time.hour ?? 0) * 60 + (time.minute ?? 0)))
            let runs = (0 ... 6).flatMap { trainer.sessions(on: today + $0) }.filter { $0.activity == .run && isOnWatch($0) && !trainer.isDone($0) }
            let sent = await watch.update(runs, minutes: trainer.settings.reminders.morning)
            // Remembered for when the run comes back from Apple Health.
            if var next = self.trainer, !sent.isEmpty, sent.contains(where: { next.log.watchRuns[$0.key] != $0.value }) {
                next.log.watchRuns.merge(sent) { $1 }
                self.trainer = next
                save()
            }
        }
    }
}

extension ReminderSettings {
    var isOff: Bool { !daily && !evening && !beforeLongRun }
}
