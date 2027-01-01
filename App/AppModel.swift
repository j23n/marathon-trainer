import Foundation
import Observation
import os
import SwiftUI
import TrainerCore
import WidgetKit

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
    /// Whether the person has answered what this app may read in Apple Health.
    private(set) var hasAnsweredHealth: Bool
    /// The zones Apple Health had while the first plan was being set up.
    private var foundZones: HeartZones?
    /// The day on screen in Today.
    var shownDay: Day
    var tab = Tab.today
    /// What a notification asked to open in Today, until it's open.
    var link: Link?

    enum Tab: Hashable { case today, plan, progress, race }
    /// A session's page, or the review after it.
    enum Link: Hashable { case session(String), review(String) }

    private let storage: Storage
    /// The copy the widgets read. `nil` in demos and tests, and without the app group.
    private let widgets: Storage?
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

    init(storage: Storage = .standard(), widgets: Storage? = nil, defaults: UserDefaults = .standard, isConnected: Bool = true, cloud: (any CloudStore)? = nil, clock: @escaping () -> Date = { .now }) {
        self.storage = storage
        self.widgets = widgets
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
        if saved.plan == nil { saveFile() } else { updateWidgets() }
    }

    #if DEBUG
    func show(_ body: BodyReport) { self.body = body }
    #endif

    var now: Date { clock() }
    var today: Day { Day(clock()) }
    /// The heart rate zones from Apple Health. `nil` until they could be read.
    var zones: HeartZones? { trainer?.log.zones ?? foundZones }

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
        updateWidgets()
    }

    private func updateWidgets() {
        guard let widgets, let trainer else { return }
        do {
            try widgets.save(.init(plan: planID, settings: trainer.settings, log: trainer.log))
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            log.error("Updating the widgets failed: \(error)")
        }
    }

    func begin(_ settings: PlanSettings) {
        // Whoever sets up a new plan has passed the one in iCloud by.
        forgetFoundBackup()
        var log = TrainingLog()
        log.zones = zones
        replace(with: settings, log, id: UUID())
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

    /// New paces hold from today, or from the start of a plan that is still ahead.
    func setPace(_ choice: PaceChoice) { change { settings, _ in settings.setPace(choice, from: max(self.today, self.trainer?.plan.start ?? self.today)) } }

    /// Undoes the change of the target pace at the start of a week.
    func keepTarget(from week: Int) { change { _, log in log.keptPaces.insert(week) } }

    func setFeeling(_ feeling: Feeling, on day: Day) { change { _, log in log.feelings[day.number] = feeling } }

    /// Moves a later session, or a missed one, to today, and shows today.
    func doToday(_ session: Session) {
        guard let offer = trainer?.offerToday(session) else { return }
        change { _, log in log.move(session.id, offer.move) }
        shownDay = today
    }

    func putBack(_ session: Session) { change { _, log in log.putBack(session.id) } }

    func toggleEasier(_ week: Int) {
        change { _, log in
            if log.easierWeeks.remove(week) == nil { log.easierWeeks.insert(week) }
        }
    }

    func rate(_ id: String, effort: Int) { change { _, log in log.completions[id]?.effort = effort } }

    func finish(_ session: Session) { change { _, log in log.completions[session.id] = Completion(session) } }

    func reopen(_ session: Session) {
        guard let completion = trainer?.log.completions[session.id] else { return }
        change { _, log in
            log.completions[session.id] = nil
            if let workout = completion.workoutID { log.ignored.insert(workout) }
        }
    }

    func answer(_ review: WeekReview, accept: Bool) {
        guard let suggestion = review.offer?.suggestion, let trainer else { return }
        let next = trainer.plan.monday(of: review.week + 1)
        // The week after the reviewed one has begun by now, so what changes starts today.
        let from = max(next, today)
        change { settings, log in
            log.answers[review.week] = accept
            guard accept else { return }
            switch suggestion {
            case .easierWeek: log.easierWeeks.insert(review.week + 1)
            case let .rebuild(base): log.rebuilds[review.week + 1] = base
            case let .strength(count):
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
    func restore(_ backup: Backup) {
        foundBackup = nil
        replace(with: backup.settings(name: trainer?.settings.name ?? ""), backup.log, id: backup.plan)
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
    /// Set once the person was asked for everything the app reads today.
    private static let everythingKey = "askedHealthForEnergy"

    private func rememberHealthAnswer() {
        hasAnsweredHealth = true
        defaults.set(true, forKey: Self.healthKey)
        defaults.set(true, forKey: Self.everythingKey)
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
        foundZones = await health.zones()
        let baseline = Baseline(await health.workouts(from: today - 56, efforts: nil) ?? [], zones: foundZones, today: today)
        await refresh()
        return .answered(baseline)
    }

    func pulse(during workout: UUID) async -> [(minute: Double, beats: Double)] {
        #if DEBUG
        if !isConnected { return Demo.pulse }
        #endif
        return await health.pulse(during: workout)
    }

    /// How long the two halves of a run took, in seconds. `nil` without its distance from second to second.
    func halves(of workout: UUID) async -> (first: Double, second: Double)? {
        #if DEBUG
        if !isConnected { return trainer?.log.workouts[workout].map { ($0.seconds * 0.502, $0.seconds * 0.498) } }
        #endif
        return await health.halves(of: workout)
    }

    /// Listens for new workouts and ratings, also while the app is closed.
    func start() {
        guard isConnected, Health.isAvailable, hasAnsweredHealth, !isListening else { return }
        isListening = true
        health.watch { [weak self] in await self?.hearFromHealth() }
    }

    /// Reads the file if it couldn't be read yet, and moves on to today.
    private func catchUp() {
        // The file can't be read when iOS starts the app before the iPhone was first unlocked.
        if trainer == nil, let saved = storage.load() {
            open(saved)
            checkBackup()
        }
        guard let current = trainer, current.today != today else { return }
        if shownDay == current.today { shownDay = today }
        trainer = Trainer(current.settings, log: current.log, today: today)
    }

    /// Catches up with the clock and Apple Health.
    /// - Parameter tells: whether to send a notification about a run that arrived, because the app isn't on screen.
    func refresh(tells: Bool = false) async {
        catchUp()
        if cloud?.isEmpty == true { backUp() }
        guard trainer != nil, isConnected else { return }
        // Access can also be given in Settings, without the button in this app.
        if !hasAnsweredHealth, Health.isAvailable, await health.isAnswered() { rememberHealthAnswer() }
        // Ratings and calories came later than the rest, so whoever connected Apple Health before is asked once more.
        if hasAnsweredHealth, !tells, !defaults.bool(forKey: Self.everythingKey), await health.ask() { defaults.set(true, forKey: Self.everythingKey) }
        if hasAnsweredHealth { await readHealth(tells: tells) }
        remindersDeclined = await notifications.isDeclined()
        sync()
        await syncing?.value
    }

    private func hearFromHealth() async { await refresh(tells: UIApplication.shared.applicationState == .background) }

    private func readHealth(tells: Bool) async {
        guard let before = trainer else { return }
        // The runs from before the plan show the pace in each zone while there are few others.
        let from = min(before.firstDay, today) - 42
        let zones = await health.zones()
        let found = await health.workouts(from: from, sessions: before.log.watchRuns, efforts: before.log.workouts.compactMapValues(\.effort),
                                          steady: before.log.workouts.compactMapValues(\.steady)) ?? []
        // An empty answer can also mean that access was taken away, which is no reason to forget anything.
        if !found.isEmpty || zones != nil, var next = trainer {
            if let zones { next.log.zones = zones }
            if !found.isEmpty {
                next.log.replaceWorkouts(with: found)
                _ = next.take(Array(next.log.workouts.values))
                next.attach()
            }
            if next.log != trainer?.log {
                let old = trainer?.log
                set(next.settings, next.log)
                if tells, !next.settings.reminders.isOff { await tellAboutRuns(since: old) }
            }
        }
        let report = await health.body(today: today)
        body = report.isEmpty ? nil : report
    }

    /// Sends word of today's runs that were ticked off or rated since. A rating replaces the first notification.
    private func tellAboutRuns(since old: TrainingLog?) async {
        guard let trainer else { return }
        for (id, done) in trainer.log.completions where done.activity == .run && done.day == today && done.workoutID != nil {
            guard old?.completions[id] == nil || old?.effort(of: done) != trainer.log.effort(of: done) else { continue }
            let news = trainer.finished(done)
            await notifications.send(.init(subject: .finished(id, today), title: news.title, body: news.body))
        }
    }

    // MARK: Taps on notifications

    /// Opens what a notification is about, or does what the tapped button says. Returns the next question, if there is one.
    /// - Parameter answer: `nil` for a tap on the notification itself.
    func respond(to subject: Notifications.Subject, _ answer: Notifications.Answer?) async -> Notifications.Message? {
        catchUp()
        switch (subject, answer) {
        case let (.morning(day), .see): open(day, trainer?.sessions(on: day).first { $0.activity == .run }.map { .session($0.id) })
        case let (.finished(id, day), _): open(day, .review(id))
        case (.review, _): open(nil, tab: .progress)
        case let (.morning(day), nil), let (.evening(day), nil), let (.howBad(day), nil), let (.proposal(_, day), nil): open(day)
        case let (.morning(day), answer?), let (.evening(day), answer?), let (.howBad(day), answer?):
            // Yesterday's notification can still be there, and must not change today.
            guard day == today else { return nil }
            let question = act(on: answer)
            // iOS stops the app again as soon as this returns.
            await syncing?.value
            return question
        case let (.proposal(feeling, day), answer?):
            guard day == today, answer == .change else { return nil }
            setFeeling(feeling, on: day)
            await syncing?.value
        }
        return nil
    }

    private func act(on answer: Notifications.Answer) -> Notifications.Message? {
        switch answer {
        case .tired: return propose(.tired)
        case .short: return propose(.short)
        case .mild: return propose(.ache)
        case .severe: return propose(.pain)
        case .ache: return .init(subject: .howBad(today), title: "How bad is it?", body: "Then I change today to fit.")
        case .done:
            for session in trainer?.sessions(on: today) ?? [] where trainer?.isDone(session) == false { finish(session) }
            return nil
        case .see, .change, .keep, .skip: return nil
        }
    }

    /// The change to ask about. With nothing left to change, how the person feels is only noted.
    private func propose(_ feeling: Feeling) -> Notifications.Message? {
        guard let proposal = trainer?.proposal(for: feeling, on: today) else {
            setFeeling(feeling, on: today)
            return nil
        }
        return .init(subject: .proposal(feeling, today), title: proposal.title + "?", body: proposal.short)
    }

    private func open(_ day: Day?, _ link: Link? = nil, tab: Tab = .today) {
        if let day { shownDay = day }
        self.tab = tab
        self.link = link
    }

    /// Opens what a widget shows.
    func open(_ url: URL) {
        catchUp()
        switch WidgetLink(url) {
        case .today: open(today)
        case .progress: open(nil, tab: .progress)
        case .race: open(nil, tab: .race)
        case nil: break
        }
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
        // A missed run stays there, under its own day, so it can be started late without the iPhone.
        return (canSend(session) || trainer.isMissed(session)) && (trainer.settings.sendRunsToWatch || trainer.log.sent.contains(session.id))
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
            // A missed run stays as it was on its own day, so the Watch keeps the one it has.
            let runs = (trainer.missed.compactMap { trainer.session(id: $0.id) } + (0 ... 6).flatMap { trainer.sessions(on: today + $0) }).filter { $0.activity == .run && isOnWatch($0) && !trainer.isDone($0) }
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
    var isOff: Bool { !daily && !evening }
}
