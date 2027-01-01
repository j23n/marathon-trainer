import Foundation

/// The trainer's judgment: today's sessions, what to say about them, and what to suggest next.
public struct Trainer: Sendable {
    public let settings: PlanSettings
    public var log: TrainingLog
    public let today: Day
    public let plan: TrainingPlan
    /// How the target pace changed so far, oldest first.
    public let targetMoves: [TargetMove]
    public var format: Formatter { plan.format }

    public init(_ settings: PlanSettings, log: TrainingLog, today: Day) {
        self.settings = settings
        self.log = log
        self.today = today
        let start = TrainingPlan(settings)
        let tracker = TargetTracker(settings, log: log, plan: start, today: today)
        plan = TrainingPlan(settings, easierWeeks: log.easierWeeks, rebuilds: log.rebuilds, paceSteps: tracker.steps, zones: log.zones)
        targetMoves = tracker.moves
    }

    public enum Stage: Sendable, Equatable { case waiting, training, raceDay, finished }

    public var stage: Stage {
        if today < plan.start { return .waiting }
        if today == plan.raceDay { return .raceDay }
        return today > plan.raceDay ? .finished : .training
    }

    /// The week today is in, kept inside the plan.
    public var week: Int { min(max(plan.week(of: today), 0), plan.weekCount - 1) }

    // MARK: Days

    /// A day's sessions after the check-in. What's already done stays as it was.
    public func sessions(on day: Day) -> [Session] {
        let planned = planned(on: day)
        let done = planned.filter { log.completions[$0.id] != nil }
        let open = plan.adjusted(planned.filter { log.completions[$0.id] == nil }, for: log.feeling(on: day))
        return done + open
    }

    public func session(id: String) -> Session? {
        day(of: id).flatMap { sessions(on: $0).first { $0.id == id } }
    }

    public func isDone(_ session: Session) -> Bool { log.completions[session.id] != nil }

    public func isDone(_ day: Day) -> Bool {
        let sessions = sessions(on: day)
        return !sessions.isEmpty && sessions.allSatisfy(isDone)
    }

    /// The next day with training after a session.
    public func next(after day: Day) -> String {
        for step in 1 ... 7 {
            let next = day + step, sessions = sessions(on: next)
            if !sessions.isEmpty {
                return Day.fullNames[next.weekday] + ", " + Formatter.list(sessions.map { $0.text(format) })
            }
        }
        return "Nothing more. Enjoy the rest."
    }

    // MARK: Words for the day

    public func mood(on day: Day) -> Mood {
        if isDone(day) { return .cheer }
        let sessions = sessions(on: day)
        switch log.feeling(on: day) {
        case .tired: return .tired
        case .ache, .pain: return .ache
        case .short: return sessions.isEmpty ? .rest : .run
        case .good: break
        }
        guard let first = sessions.first else { return .rest }
        return first.isRace ? .medal : .ready
    }

    public func verdict(on day: Day, body: BodyReport? = nil) -> String {
        if day < plan.start, sessions(on: day).isEmpty { return "Your plan \(today < plan.start ? "starts" : "started") on " + plan.start.text(.full) + "." }
        if isDone(day) { return day == plan.raceDay ? "You did it. Congratulations!" : day == today ? "That is today done. Nice work." : "All done. Nice work." }
        let sessions = sessions(on: day)
        switch log.feeling(on: day) {
        case .tired: return "Shorter and easier today. A smart call."
        case .ache: return "We take it gently today."
        case .pain: return "No running today. Let it settle."
        case .short: return "Short and done beats long and skipped."
        case .good: break
        }
        guard let first = sessions.first else { return day == plan.start ? "Your plan starts with a rest day." : "Rest day. Let your body catch up." }
        if first.isRace { return "You are ready. Start slowly." }
        if day < today { return "This one was left open. That is fine, the week still works." }
        guard let key = sessions.first(where: \.role.isKey) else { return "Keep it easy. That is the point." }
        if isDone(key) { return "The hard part is done. Well run." }
        if day == today, let sleep = body?.sleep {
            if sleep.verdict == .more { return "You slept well, so today suits hard work." }
            if sleep.verdict == .less { return "That was a short night. Tell me if you feel it and I will adjust." }
        }
        return "This is a key session. Take your time."
    }

    /// What a day without sessions is for.
    public func restText(on day: Day) -> String {
        if log.feeling(on: day) == .pain { return "No running or strength today. If the pain has not settled in two or three days, see a physio or doctor." }
        if day < plan.start { return today < plan.start ? "Until then, keep your current routine." : "Nothing was planned yet." }
        if day > plan.raceDay { return "The plan is finished. Walk, sleep and eat well this week." }
        if day < today, let moved = plan.sessions(on: day).first(where: { (self.day(of: $0.id) ?? day) > day }), let to = self.day(of: moved.id) {
            return "\(moved.title) moved to \(to.text(to - day > 6 ? .full : .weekday))."
        }
        if day == plan.start { return "No training today. If you would rather begin right away, open a later session and do it today." }
        return "No training today. Your body adapts to the work while you rest, so this day is part of the plan."
    }

    // MARK: Check-in

    public struct Proposal: Sendable, Equatable {
        public let title: String
        public let why: String
        public let planned: [Line]
        public let instead: [Line]
        /// The same in one short line, for a notification.
        public let short: String
    }

    /// What would change today. Nothing does until the person accepts.
    public func proposal(for feeling: Feeling, on day: Day) -> Proposal? {
        let open = planned(on: day).filter { !isDone($0) }
        guard !open.isEmpty else { return nil }
        var changed = self
        changed.log.feelings[day.number] = feeling
        let instead = changed.sessions(on: day).filter { !isDone($0) }
        let (title, why): (String, String)
        switch feeling {
        case .good: return nil
        case .tired: (title, why) = ("Shorter and easier today", "An easier day now keeps the rest of your week on track.")
        case .ache: (title, why) = ("Easy, flat and shorter", "Hills and speed load the area most, so I take those out. Stop if the ache gets worse while you run. If it is still there in three days, make the week easier.")
        case .pain: (title, why) = ("No running today", "Pain that changes how you move needs rest first. If it has not settled in two or three days, see a physio or doctor before running again.")
        case .short: (title, why) = ("The short version", "Keeping the habit matters more than the full distance. I will not move the rest to another day.")
        }
        return Proposal(title: title, why: why, planned: open.map { $0.line(format) }, instead: instead.isEmpty ? [.rest] : instead.map { $0.line(format) },
                        short: (instead.first?.text(format) ?? "Rest") + ", instead of \(open[0].title).")
    }

    /// Pain or an ache reported in the last two days, when today has no answer yet.
    public var openComplaint: String? {
        guard log.feelings[today.number] == nil else { return nil }
        for back in 1 ... 2 {
            let feeling = log.feeling(on: today - back)
            let when = back == 1 ? "Yesterday" : "Two days ago"
            if feeling == .pain { return when + " you reported pain. If it still changes how you move, do not run today." }
            if feeling == .ache { return when + " you reported an ache. How is it now?" }
        }
        return nil
    }

    // MARK: After a session

    public struct Response: Sendable, Equatable {
        public let title: String
        public let text: String
        public let mood: Mood
    }

    public func response(to completion: Completion) -> Response? {
        guard let gap = log.gap(of: completion) else { return nil }
        if gap >= 2 {
            return Response(title: "Harder than I intended", text: "One hard day can be sleep, heat or a busy week. I am keeping the plan. If the next run feels the same, I lower your target a little.", mood: .tired)
        }
        if gap <= -2 {
            return Response(title: "You had more in reserve", text: "That is a good sign. I will not raise anything on one session. If the next two runs feel this easy, I raise your target.", mood: .cheer)
        }
        return Response(title: "Right where it should be", text: "Effort and plan match, so nothing changes. This is how fitness builds: ordinary sessions, done as intended.", mood: .cheer)
    }

    // MARK: Apple Health

    /// Takes in workouts and ticks off the sessions they belong to. Returns the ids of the sessions it ticked.
    public mutating func take(_ workouts: [RecordedWorkout]) -> [String] {
        var ticked: [String] = []
        for workout in workouts { log.workouts[workout.id] = workout }
        var used = Set(log.completions.values.compactMap(\.workoutID)).union(log.ignored)
        for workout in workouts.sorted(by: { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }) where !used.contains(workout.id) {
            guard workout.day >= firstDay || workout.sessionID != nil, workout.day <= today else { continue }
            if let id = workout.sessionID, let done = log.completions[id], done.workoutID == nil, done.activity == workout.activity {
                // Ticked off by hand before its recording arrived, which also knows the day it was done.
                if workout.day != done.day, log.moves[id]?.to != workout.day { log.moves[id] = Move(from: done.day, to: workout.day) }
                log.completions[id]?.workoutID = workout.id
                log.completions[id]?.day = workout.day
                used.insert(workout.id)
                continue
            }
            let named = workout.sessionID.flatMap { session(id: $0) }.flatMap { isDone($0) || $0.activity != workout.activity ? nil : $0 }
            guard var match = named ?? candidate(for: workout) else { continue }
            if match.day != workout.day {
                // Started from the Watch on another day than planned.
                if log.moves[match.id]?.to != workout.day { log.moves[match.id] = Move(from: match.day, to: workout.day) }
                match.day = workout.day
            }
            log.completions[match.id] = Completion(match, workoutID: workout.id)
            used.insert(workout.id)
            ticked.append(match.id)
        }
        return ticked
    }

    private func candidate(for workout: RecordedWorkout) -> Session? {
        // A recording can arrive days later, when a session brought forward is back on its own day.
        let then = workout.day == today ? self : Trainer(settings, log: log, today: workout.day)
        // A session ticked by hand takes the recording that belongs to it only through `attach`.
        let open = then.sessions(on: workout.day).filter { !isDone($0) && $0.activity == workout.activity }
        // On a day without one of its kind, done or not, it's the missed one, done late.
        let isExtra = then.planned(on: workout.day).contains { $0.activity == workout.activity }
        let late = isExtra ? [] : then.missed.filter { $0.activity == workout.activity }
        guard workout.activity == .run else {
            // Strength, core and yoga have no length of their own, but a few seconds were a mistake.
            return workout.seconds >= 300 ? open.first ?? late.first : nil
        }
        guard let km = workout.km else { return nil }
        // Running for the bus shouldn't count as the long run.
        return (open.isEmpty ? late : open).first { km >= ($0.km ?? 0) * 0.5 }
    }

    /// Gives runs that were ticked by hand the recording that arrived later.
    public mutating func attach() {
        var used = Set(log.completions.values.compactMap(\.workoutID)).union(log.ignored)
        for (id, completion) in log.completions.sorted(by: { $0.key < $1.key }) where completion.workoutID == nil {
            let match = log.workouts.values.first {
                !used.contains($0.id) && $0.activity == completion.activity && $0.day == completion.day
                    && ($0.activity == .run ? ($0.km ?? 0) >= (completion.km ?? 0) * 0.5 : $0.seconds >= 300)
            }
            guard let match else { continue }
            log.completions[id]?.workoutID = match.id
            used.insert(match.id)
        }
    }
}

/// The states the mascot can show. A new mascot needs a picture for each.
public enum Mood: String, CaseIterable, Sendable {
    case ready, wave, run, tired, ache, rest, yoga, lift, cheer, medal

    public init(_ activity: Activity) {
        self = switch activity {
        case .run: .run
        case .strength, .core: .lift
        case .yoga: .yoga
        }
    }
}

/// How the body did this morning, next to what's usual for it. Missing data stays missing.
public struct BodyReport: Sendable, Equatable {
    public enum Verdict: Sendable { case more, usual, less }
    public struct Sleep: Sendable, Equatable {
        /// Hours a night, oldest first, last night last.
        public let nights: [Double]
        public let verdict: Verdict?
        public var last: Double { nights.last ?? 0 }
        public var text: String {
            switch verdict {
            case .more: "More than usual"
            case .usual: "About your usual"
            case .less: "Less than usual"
            case nil: "Still learning your usual"
            }
        }
    }
    public struct Pulse: Sendable, Equatable {
        public let value: Double
        public let usual: ClosedRange<Double>?
        public var text: String {
            guard let usual else { return "Still learning your usual" }
            return usual.contains(value) ? "In your usual range" : value > usual.upperBound ? "Higher than usual" : "Lower than usual"
        }
    }

    public var sleep: Sleep?
    public var pulse: Pulse?

    /// - Parameters:
    ///   - nights: hours slept by the day of waking up.
    ///   - pulses: resting pulse by day.
    public init(nights: [Day: Double], pulses: [Day: Double], today: Day) {
        if let last = nights[today] {
            let before = (1 ... 14).compactMap { nights[today - $0] }
            var verdict: Verdict?
            if before.count >= 4 {
                let usual = before.reduce(0, +) / Double(before.count)
                verdict = last > usual + 1 / 3 ? .more : last < usual - 0.5 ? .less : .usual
            }
            sleep = Sleep(nights: (0 ... 6).reversed().compactMap { $0 == 0 ? last : nights[today - $0] }, verdict: verdict)
        }
        if let value = pulses[today] ?? pulses[today - 1] {
            let before = (1 ... 28).compactMap { pulses[today - $0] }
            var usual: ClosedRange<Double>?
            if before.count >= 5 {
                let mean = before.reduce(0, +) / Double(before.count)
                let spread = sqrt(before.reduce(0) { $0 + pow($1 - mean, 2) } / Double(before.count))
                let half = max(3, spread * 1.5)
                usual = mean - half ... mean + half
            }
            pulse = Pulse(value: value, usual: usual)
        }
    }

    public var isEmpty: Bool { sleep == nil && pulse == nil }
}

extension Trainer {
    /// The last seven days of running next to what the plan has for this week.
    public var load: (km: Double, share: Double, text: String) {
        let km = log.km(from: today - 6, through: today)
        // Before and early in the plan, the usual week is the measure.
        let isEarly = plan.week(of: today) <= plan.firstWholeWeek
        let aim = stage == .training && !isEarly ? plan.km(week - (today.weekday < 4 ? 1 : 0)) : settings.weeklyKm
        var share = aim > 0 ? km / aim : 0
        if stage == .training, isEarly {
            // There is no whole week to look back on yet, so running all that was due until yesterday is enough.
            let due = (0 ..< today - plan.start).flatMap { sessions(on: plan.start + $0) }.reduce(0) { $0 + ($1.km ?? 0) }
            if due > 0 { share = max(share, min(1, log.km(from: plan.start, through: today) / due)) }
        }
        return (km, share, stage == .raceDay ? "Fresh for today" : share < 0.7 ? "Less than planned" : share > 1.25 ? "More than planned" : "A good amount")
    }
}

// MARK: The race

/// How the race went, once it was recorded.
public struct RaceResult: Sendable, Equatable {
    public let seconds: Double
    /// Seconds per km.
    public let pace: Double
    /// Seconds slower than planned, below 0 when it was faster. `nil` without a planned time.
    public let difference: Double?

    /// "a minute faster than we planned"
    public var comparison: String? {
        guard let difference else { return nil }
        let minutes = Int((abs(difference) / 60).rounded())
        if minutes == 0 { return "just as we planned" }
        let amount = minutes == 1 ? "a minute" : minutes < 60 ? "\(minutes) minutes" : Formatter.hours(abs(difference)) + " hours"
        return amount + (difference < 0 ? " faster" : " slower") + " than we planned"
    }

    /// What the two halves say about the pacing.
    public static func pacing(first: Double, second: Double) -> String {
        if second < first { return "You started slowly and finished faster. Exactly right." }
        if second < first * 1.05 { return "Two even halves. That is well paced." }
        return "The second half was hard work, and you kept going."
    }
}

extension Trainer {
    /// The race, whether it's done or not.
    public var race: Session? { sessions(on: plan.raceDay).first(where: \.isRace) }

    /// `nil` while the race isn't done, and when it was ticked off without a recording.
    public var raceResult: RaceResult? {
        guard let id = race.flatMap({ log.completions[$0.id]?.workoutID }), let run = log.workouts[id], let pace = run.pace else { return nil }
        let planned = plan.pace(on: plan.raceDay).map { $0.goal * settings.distance.km }
        return RaceResult(seconds: run.seconds, pace: pace, difference: planned.map { run.seconds - $0 })
    }

    /// Everything done from the first day to the race.
    public var totals: (weeks: Int, km: Double, sessions: Int) {
        (plan.weekCount, log.km(from: firstDay, through: plan.raceDay), log.completions.values.filter { $0.day <= plan.raceDay }.count)
    }
}
