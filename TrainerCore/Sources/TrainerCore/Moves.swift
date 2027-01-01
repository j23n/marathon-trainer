import Foundation

/// A session done on another day than planned: brought forward from a later one, or done late. The plan itself never changes, so without its move a session is back on its day.
public struct Move: Codable, Hashable, Sendable {
    /// The day it was on, where what it swapped with goes.
    public var from: Day
    /// The day to do it.
    public var to: Day
    /// The ids of the sessions it changed places with.
    public var swapped: [String]

    public init(from: Day, to: Day, swapped: [String] = []) {
        self.from = from
        self.to = to
        self.swapped = swapped
    }
}

extension TrainingLog {
    public mutating func move(_ id: String, _ move: Move) {
        // Changing places with a session that was brought forward itself sends that one back.
        for other in move.swapped { moves[other] = nil }
        moves[id] = move
    }

    /// Puts a session back on its day, and with it everything that moved because of it.
    public mutating func putBack(_ id: String) {
        guard let move = moves.removeValue(forKey: id) else { return }
        for other in move.swapped where completions[other] == nil { putBack(other) }
    }
}

extension TrainingPlan {
    /// The day a session's id stands for.
    func day(of id: String) -> Day? {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        return parts.count == 2 ? day(week: parts[0], weekday: parts[1]) : nil
    }

    func session(id: String) -> Session? {
        day(of: id).flatMap { sessions(on: $0).first { $0.id == id } }
    }
}

extension Trainer {
    /// The first day with training. It's before the plan's start when a session was brought forward to there.
    public var firstDay: Day { min(plan.start, log.moves.values.map(\.to).min() ?? plan.start) }

    /// What a day holds once sessions have moved, before how the person feels.
    func planned(on day: Day) -> [Session] {
        guard !log.moves.isEmpty else { return plan.sessions(on: day) }
        let moved = Set(log.moves.flatMap { [$0.key] + $0.value.swapped }).sorted()
        let here = plan.sessions(on: day).filter { self.day(of: $0.id) == day }
        let come = moved.filter { self.day(of: $0) == day && plan.day(of: $0) != day }.compactMap { plan.session(id: $0) }.map { session in
            var session = session
            session.day = day
            return session
        }
        // Runs come first, as on every day.
        return Activity.allCases.flatMap { activity in (here + come).filter { $0.activity == activity } }
    }

    /// The day a session is on. What's done stays where it was done.
    func day(of id: String) -> Day? {
        let own = log.moves[id], swaps = log.moves.filter { $0.value.swapped.contains(id) }
        if let done = log.completions[id]?.day {
            return done == own?.to || swaps.values.contains { $0.from == done } ? done : plan.day(of: id)
        }
        if let own, holds(id, own) { return own.to }
        return swaps.first { holds($0.key, $0.value) }?.value.from ?? plan.day(of: id)
    }

    /// A session that wasn't done on the day it was moved to goes back to its own day. So does one on a day with pain.
    private func holds(_ id: String, _ move: Move) -> Bool {
        if let done = log.completions[id] { return done.day == move.to }
        return move.to >= today && log.feeling(on: move.to) != .pain
    }

    /// The day an open session would go back to, when it was moved.
    public func movedFrom(_ session: Session) -> Day? {
        guard !isDone(session), let move = log.moves[session.id], holds(session.id, move) else { return nil }
        return move.from
    }

    // MARK: Doing a session today

    /// What changes when a session of another day is done today. Nothing does until the person accepts.
    public struct TodayOffer: Sendable, Equatable {
        public let move: Move
        public let text: String
        /// A reason to think twice. The choice stays with the person.
        public let caution: String?
        /// What today would hold.
        public let today: [Line]
        /// What the session's own day would hold. Empty when that day is over.
        public let after: [Line]
    }

    /// What was left open and can still be done today, the latest day first.
    ///
    /// A session can be caught up on through the day of the next planned run, so older ones never crowd out what's ahead.
    /// The last days before the race stay light.
    public var missed: [Session] {
        guard plan.raceDay - today > 6, log.feeling(on: today) != .pain else { return [] }
        var made: [Session] = [], since = Set(planned(on: today).map(\.activity))
        // A second run is the person's choice, with a caution. Strength, core and yoga are over once the next one of their kind came.
        for back in 1 ... 7 {
            let day = today - back, all = planned(on: day)
            // As planned, because how the person felt then no longer counts. Only a day with pain asked for rest.
            if log.feeling(on: day) != .pain { made += all.filter { !isDone($0) && ($0.activity == .run || !since.contains($0.activity)) } }
            // What moved on from here to a later day still makes it a day with a run.
            let movedOn = log.moves.filter { $0.value.from == day && $0.value.to > day }.compactMap { plan.session(id: $0.key) }
            let kinds = (all + movedOn).map(\.activity)
            if kinds.contains(.run) { break }
            since.formUnion(kinds)
        }
        return made
    }

    public func isMissed(_ session: Session) -> Bool { missed.contains { $0.id == session.id } }

    /// `nil` when a session can't be done today: a run was planned since, it's the race, or pain rules today out.
    public func offerToday(_ session: Session) -> TodayOffer? {
        if isMissed(session) { return offerLate(session) }
        guard session.day > today, today < plan.raceDay, !session.isRace, !isDone(session), log.feeling(on: today) != .pain else { return nil }
        // Two sessions of a kind change places within a week, so the week keeps its distance. A late one stays, because it's not worth
        // moving any further. The last days before the race stay light.
        let swapped = session.day.monday == today.monday && plan.raceDay - session.day > 6
            ? planned(on: today).filter { $0.activity == session.activity && !isDone($0) && !isLate($0) } : []
        let move = Move(from: session.day, to: today, swapped: swapped.map(\.id))
        var next = self
        next.log.move(session.id, move)

        let day = session.day - today > 6 ? session.day.text(.full) : session.day.text(.weekday)
        let after = next.sessions(on: session.day)
        var text = "Everything else stays as planned."
        if !swapped.isEmpty {
            text = Formatter.list(swapped.map(\.title)) + (swapped.count == 1 ? " moves" : " move") + " to \(day) in its place."
        } else if after.isEmpty {
            text = "\(day) becomes a rest day. " + text
        }
        return TodayOffer(move: move, text: text + " If you do not get to it today, it goes back to \(day).", caution: next.caution(session) ?? next.caution(swapped, on: session.day),
                          today: next.sessions(on: today).map { $0.line(format) }, after: after.isEmpty ? [.rest] : after.map { $0.line(format) })
    }

    private func isLate(_ session: Session) -> Bool { movedFrom(session).map { $0 < session.day } ?? false }

    /// Nothing makes room for a late session, so whatever today has stays too.
    private func offerLate(_ session: Session) -> TodayOffer {
        let move = Move(from: session.day, to: today)
        var next = self
        next.log.move(session.id, move)
        return TodayOffer(move: move, text: "A little late is fine. Everything else stays as planned. If you do not get to it today, it goes back to \(session.day.text(.weekday)).",
                          caution: next.caution(session), today: next.sessions(on: today).map { $0.line(format) }, after: [])
    }

    /// The best reason against doing a session today, once it's there.
    private func caution(_ session: Session) -> String? {
        let tomorrow = sessions(on: today + 1).first { $0.role.isKey && !isDone($0) }
        if session.role == .strength, let tomorrow {
            return "\(tomorrow.title) is tomorrow, and strength today can leave your legs heavy for it."
        }
        guard session.activity == .run else { return nil }
        if let complaint = openComplaint { return complaint }
        if let other = sessions(on: today).first(where: { $0.activity == .run && $0.id != session.id }) {
            if isDone(other) { return "You have already run today. I would leave this one " + (session.day < today ? "out." : "for another day.") }
            if other.role.isKey, !session.role.isKey { return "\(other.title) is today too, and it matters more. I would do only that one." }
            return "That makes two runs today. I would do only one of them."
        }
        let recent = log.workouts.values.filter { $0.activity == .run && $0.day > today - 28 }.compactMap(\.km)
        let longest = (plan.week(week).joined().compactMap(\.km) + recent).max() ?? 0
        if plan.week(of: session.plannedDay) > week, let km = session.km, km > longest * 1.1 {
            return "This is longer than the \(format.distance(longest)) you are ready for now. The weeks in between build up to it."
        }
        guard session.role.isKey else { return nil }
        if let yesterday = sessions(on: today - 1).first(where: { $0.role.isKey && isDone($0) }) {
            return "You did \(yesterday.title) yesterday. Two key runs in a row are a lot, so I would leave a day between them."
        }
        if let tomorrow { return "\(tomorrow.title) is tomorrow. Two key runs in a row are a lot, so I would leave a day between them." }
        return nil
    }

    /// Whether what changed places now has a key run next to another one.
    private func caution(_ swapped: [Session], on day: Day) -> String? {
        guard let key = swapped.first(where: { $0.role.isKey }),
              let other = [day - 1, day + 1].flatMap({ sessions(on: $0) }).first(where: { $0.role.isKey }) else { return nil }
        return "\(key.title) would then be right next to \(other.title). Two key runs in a row are a lot."
    }
}
