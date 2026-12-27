import Foundation

public enum Phase: String, CaseIterable, Sendable {
    case base = "Base", build = "Build", peak = "Peak", taper = "Taper"
    public var focus: String {
        switch self {
        case .base: "Easy distance, hills, learn the lifts"
        case .build: "Intervals, goal pace, heavy strength"
        case .peak: "Longest runs, strength just ticks over"
        case .taper: "Less running, same rhythm, then race"
        }
    }
}

/// The whole road to race day, worked out from the settings. The same settings always give the same plan.
public struct TrainingPlan: Sendable {
    public let settings: PlanSettings
    /// Weeks the person asked to be lighter.
    public let easierWeeks: Set<Int>
    /// Where the plan went on from what was really run, by the first week that changed.
    public let rebuilds: [Int: Rebuild]
    public let format: Formatter

    /// Weeks from the first possible Monday to the race, before the plan's own limit.
    public let available: Int
    public let weekCount: Int
    public let start: Day
    /// Weeks before the taper.
    let buildUp: Int
    public let phaseLengths: [(phase: Phase, weeks: Int)]
    /// One for the start, then one for each rebuild. Each holds until the next.
    private var ramps: [Ramp] = []

    /// How distances grow from a week to the last one before the taper.
    private struct Ramp {
        /// The first week it's for.
        let first: Int
        /// The week whose distances it grows from: its own first week at the start, and the week before after a rebuild.
        let from: Int
        let weeklyKm: Double
        let longKm: Double
        /// The weekly distance it grows to.
        let top: Double
        /// How much the long run grows each time, in km. It has steps of its own to a distance that prepares for the race,
        /// because a share of the weekly distance stays far too short when someone starts low or has few weeks.
        let longStep: Double
    }

    public init(_ settings: PlanSettings, easierWeeks: Set<Int> = [], rebuilds: [Int: Rebuild] = [:]) {
        self.settings = settings
        self.easierWeeks = easierWeeks
        self.rebuilds = rebuilds
        format = Formatter(settings.unit)
        let full = settings.distance == .full
        available = (settings.raceDay.monday - settings.firstMonday) / 7 + 1
        weekCount = max(4, min(full ? 20 : 14, available))
        start = settings.raceDay.monday - (weekCount - 1) * 7
        let taper = full ? 3 : 2
        buildUp = max(1, weekCount - taper)
        let base = max(1, Int((Double(buildUp) * 0.35).rounded()))
        let build = Int((Double(buildUp - base) * 0.62).rounded())
        phaseLengths = [(.base, base), (.build, build), (.peak, buildUp - base - build), (.taper, taper)].filter { $0.1 > 0 }

        let share = switch settings.plan.runsPerWeek {
        case 3: full ? 0.56 : 0.5
        case 4: full ? 0.46 : 0.4
        default: full ? 0.38 : 0.34
        }
        ramps = [ramp(first: 0, from: 0, weeklyKm: settings.weeklyKm, longKm: settings.weeklyKm * share, share: share)]
        for (week, rebuild) in rebuilds.sorted(by: { $0.key < $1.key }) where week > 0 && week < buildUp {
            ramps.append(ramp(first: week, from: week - 1, weeklyKm: rebuild.weeklyKm, longKm: rebuild.longKm, share: share))
        }
    }

    private func ramp(first: Int, from: Int, weeklyKm: Double, longKm: Double, share: Double) -> Ramp {
        let full = settings.distance == .full, most = full ? 32.0 : 20.0
        let top = max(settings.plan.ceiling(settings.distance), settings.weeklyKm, weeklyKm)
        let start = min(most, longKm), longest = min(most, max(top * share, full ? 0 : 16, start))
        // More than 4 km at a time is a leap that no note makes sensible. Only plans of a few weeks need it.
        let step = min(4, (longest - start) / Double(max(1, climbs(from: from, to: buildUp - 1))))
        return Ramp(first: first, from: from, weeklyKm: weeklyKm, longKm: start, top: top, longStep: step)
    }

    private func ramp(_ week: Int) -> Ramp { ramps.last { $0.first <= week } ?? ramps[0] }

    public var isTooSoon: Bool { available < 4 }
    public var isShort: Bool { available < (settings.distance == .full ? 14 : 8) }
    /// How much the long run grows each time in the weeks still ahead, in km.
    var longStep: Double { ramp(weekCount).longStep }
    /// Whether the long run has to grow faster than is comfortable to be ready for the race.
    public var isAmbitious: Bool { isAmbitious(weekCount) }
    func isAmbitious(_ week: Int) -> Bool { ramp(week).longStep > (settings.injury == .none ? 2 : 1.5) }
    public var raceDay: Day { settings.raceDay }

    // MARK: Weeks

    /// The week a day belongs to. Below 0 before the plan starts, and `weekCount` or more after the race week.
    public func week(of day: Day) -> Int { Int((Double(day - start) / 7).rounded(.down)) }
    public func day(week: Int, weekday: Int) -> Day { start + week * 7 + weekday }
    public func monday(of week: Int) -> Day { start + week * 7 }

    public func phase(_ week: Int) -> Phase {
        var end = 0
        for (phase, weeks) in phaseLengths {
            end += weeks
            if week < end { return phase }
        }
        return .taper
    }

    public func isRecoveryWeek(_ week: Int) -> Bool { week < buildUp - 1 && (week + 1) % 4 == 0 }

    public func focus(_ week: Int) -> String {
        if week == weekCount - 1 { return "Race week. Stay fresh." }
        if easierWeeks.contains(week) { return "Eased off at your request" }
        if isRecoveryWeek(week) { return "Recovery week, about a fifth lighter" }
        return switch phase(week) {
        case .base: "Easy distance and hills"
        case .build: "Intervals and goal pace"
        case .peak: "The longest runs"
        case .taper: "Freshen up"
        }
    }

    /// The running distance a week aims for, in km. Race week has its own runs.
    func volume(_ week: Int) -> Double { fullVolume(week) * lightness(week) }

    /// The long run's distance in km, a whole number.
    func longKm(_ week: Int) -> Double { max(3, (fullLongKm(week) * lightness(week)).rounded()) }

    /// The weekly distance a week has grown to, before anything makes it lighter.
    func fullVolume(_ week: Int) -> Double {
        let ramp = ramp(week), week = min(week, buildUp - 1), weeks = Double(week - ramp.from)
        let climb = weeks / Double(max(1, buildUp - 1 - ramp.from))
        let growth = settings.injury == .none ? 1.08 : 1.06
        return min(ramp.weeklyKm + (ramp.top - ramp.weeklyKm) * climb, ramp.weeklyKm * pow(growth, weeks))
    }

    /// The long run a week has grown to, before anything makes it lighter.
    func fullLongKm(_ week: Int) -> Double {
        let ramp = ramp(week)
        return ramp.longKm + ramp.longStep * Double(climbs(from: ramp.from, to: min(week, buildUp - 1)))
    }

    /// How many times the long run grows between two weeks. Recovery weeks don't count, so the week after one goes
    /// a single step past the longest run so far.
    private func climbs(from: Int, to week: Int) -> Int { (from ..< max(from, week)).filter { !isRecoveryWeek($0 + 1) }.count }

    /// How much of the full distance a week keeps: less in recovery weeks, the taper and weeks the person asked to be lighter.
    private func lightness(_ week: Int) -> Double {
        var share = if week < buildUp {
            isRecoveryWeek(week) ? 0.8 : 1
        } else if settings.distance == .full {
            week == buildUp ? 0.7 : 0.5
        } else {
            0.6
        }
        if easierWeeks.contains(week) { share *= 0.7 } else if easierWeeks.contains(week - 1), week < buildUp { share *= 0.88 }
        return share
    }

    public func km(_ week: Int) -> Double {
        self.week(week).joined().reduce(0) { $0 + ($1.km ?? 0) }
    }

    public func pace(on day: Day) -> Pace { Pace(settings.effort(on: day), for: settings.distance) }

    // MARK: The typical week

    /// What falls on each day, Monday first, before anything about a certain week.
    public func slots(_ mix: Mix) -> [[Role]] {
        // Written for a long run on Sunday and shifted when it's on Saturday.
        func shift(_ day: Int) -> Int { (day + settings.longRunDay + 1) % 7 }
        let runs: [(Role, Int)], lifting: [Int]
        switch settings.plan.runsPerWeek {
        case 3: (runs, lifting) = ([(.quality, 1), (.easy, 3)], [2, 4, 1])
        case 4: (runs, lifting) = ([(.quality, 1), (.easy, 2), (.goalPace, 4)], [4, 2, 1])
        default: (runs, lifting) = ([(.quality, 1), (.easy, 2), (.goalPace, 3), (.recovery, 5)], [3, 1, 4])
        }
        let strength = Array(lifting.prefix(mix.strength))
        // Core goes on days without strength first.
        let coreDays = [1, 3, 4, 0, 5, 2]
        let core = (coreDays.filter { !strength.contains($0) } + coreDays.filter(strength.contains)).prefix(mix.core)
        let yoga = [0, 5, 3, 2, 1, 4, 6].prefix(mix.yoga)

        var days = [[Role]](repeating: [], count: 7)
        for (role, day) in runs + [(.long, 6)] { days[shift(day)].append(role) }
        for day in strength { days[shift(day)].append(.strength) }
        for day in core { days[shift(day)].append(.core) }
        for day in yoga { days[shift(day)].append(.yoga) }
        return days
    }

    /// What Tempo says about a mix.
    public func advice(_ mix: Mix) -> String {
        let free = slots(mix).filter(\.isEmpty).count
        if free == 0 { return "That leaves no full rest day. It is your call, but I would drop one core or yoga session." }
        if mix.strength == 3 { return "Three strength sessions is the most that fits around your key runs. Keep one of them light." }
        if mix.strength == 0 { return "That works. If you find the time later, one strength session a week would help your running most." }
        return "That fits. You keep " + (free == 1 ? "one full rest day" : "\(free) full rest days") + " and fresh legs for your key runs."
    }

    public func days(of role: Role, in mix: Mix) -> [Int] {
        slots(mix).indices.filter { slots(mix)[$0].contains(role) }
    }

    // MARK: Sessions

    /// The seven days of a week as planned, before how the person feels.
    public func week(_ week: Int) -> [[Session]] {
        guard week >= 0, week < weekCount else { return [[Session]](repeating: [], count: 7) }
        return (0 ..< 7).map { sessions(week: week, weekday: $0) }
    }

    public func sessions(on day: Day) -> [Session] {
        let week = week(of: day)
        guard week >= 0, week < weekCount else { return [] }
        return sessions(week: week, weekday: day.weekday)
    }

    private func sessions(week: Int, weekday: Int) -> [Session] {
        let day = day(week: week, weekday: weekday)
        let make = SessionMaker(plan: self, week: week, day: day)
        if week == weekCount - 1 { return raceWeek(make) }
        let planned = slots(settings.mix(on: day))[weekday].compactMap(make.session)
        return beforeRace(planned, make)
    }

    private func raceWeek(_ make: SessionMaker) -> [Session] {
        switch raceDay - make.day {
        case 0: [make.race()]
        case 1: [make.yoga(1)]
        case 3: [make.easyRun(.easy, km: 4, title: "Easy run with 4 short strides")]
        case 5: [make.easyRun(.easy, km: 6, title: "Easy run with 4 short strides")]
        default: []
        }
    }

    /// A race early in its week reaches into the week before, so that nobody lifts or runs long just ahead of it.
    private func beforeRace(_ sessions: [Session], _ make: SessionMaker) -> [Session] {
        let left = raceDay - make.day
        guard left <= 6 else { return sessions }
        if left == 1 { return [make.yoga(1)] }
        return sessions.compactMap { session in
            guard let km = session.km else { return session.role == .strength ? nil : session }
            return make.easyRun(session.role, km: min(km, left <= 3 ? 4 : 8), title: "Easy run")
        }
    }

    // MARK: How the person feels

    public func adjusted(_ sessions: [Session], for feeling: Feeling) -> [Session] {
        guard let first = sessions.first else { return [] }
        switch feeling {
        case .good: return sessions
        case .pain: return [SessionMaker(plan: self, week: week(of: first.day), day: first.day).gentle()]
        case .ache, .tired, .short: break
        }
        return sessions.map { session in
            if session.isRace { return session }
            if let km = session.km {
                // Made for its planned day, so that it keeps its id.
                let make = SessionMaker(plan: self, week: week(of: session.plannedDay), day: session.plannedDay)
                var eased = switch feeling {
                case .ache: make.easyRun(session.role, km: max(3, (km * 0.6).rounded()), title: "Easy run, flat route")
                case .short: make.easyRun(session.role, km: min(km, 4), title: "Short easy run")
                default: make.easyRun(session.role, km: max(3, (km * 0.7).rounded()), title: session.role == .long ? "Shorter long run" : "Easy run")
                }
                eased.day = session.day
                return eased
            }
            var changed = session
            switch feeling {
            case .ache where !session.exercises.isEmpty:
                changed.activity = .yoga
                changed.title = "Gentle mobility"
                changed.minutes = 10
                changed.exercises = []
                changed.steps = [Step("Pain-free movement", "10 min")]
                changed.why = "Moving gently keeps you loose without loading what aches."
                changed.guide = .gentle
            case .short:
                if !session.exercises.isEmpty {
                    changed.title += ", short"
                    changed.exercises = Array(session.exercises.prefix(2))
                }
                changed.minutes = min(10, session.minutes)
            case .tired where !session.exercises.isEmpty:
                changed.title += ", lighter"
                changed.minutes = Int((Double(session.minutes) * 0.6).rounded())
                changed.exercises = session.exercises.map {
                    Exercise(name: $0.name, cue: "Stay well short of hard", sets: max(1, $0.sets - 1), amount: $0.amount)
                }
            default: break
            }
            return changed
        }
    }
}

/// What someone really runs, for the plan to go on from.
public struct Rebuild: Codable, Hashable, Sendable {
    public var weeklyKm: Double
    /// Their longest run lately, in km. The next long run is one step past it.
    public var longKm: Double

    public init(weeklyKm: Double, longKm: Double) {
        self.weeklyKm = weeklyKm
        self.longKm = longKm
    }
}

// MARK: Explaining the plan

extension TrainingPlan {
    public var reasons: [(title: String, text: String)] {
        let mix = settings.latestMix
        return [
            ("Starts at \(format.distance(settings.weeklyKm, whole: true)) a week", "That is about what you run now, so week one will feel familiar."),
            isAmbitious
                ? ("Builds your long run to \(format.distance(peakLong, whole: true))", (fallsShort ? "That is as far as I can take it in this time." : "That is what gets you ready for the distance.") + (settings.injury == .none ? "" : " Because of your \(settings.injury.history) history, I have also added one exercise for it to each strength session."))
                : settings.injury == .none
                ? ("Grows by about 8% a week", "With an easier week every fourth, so your body keeps up.")
                : ("Grows more slowly, about 6% a week", "Because of your \(settings.injury.history) history. I have also added one exercise for it to each strength session."),
            mix.strength > 0
                ? ("Strength on " + Formatter.list(days(of: .strength, in: mix).map { Day.names[$0] }), "Never the day before a key run, so you start those fresh.")
                : ("No strength for now", "You can add it at any time. I would suggest at least one session a week."),
        ]
    }

    /// The longest run before the race, unless weeks are made easier.
    var peakLong: Double { fullLongKm(buildUp - 1).rounded() }

    /// Whether even the fastest build-up leaves the longest run far from the race's distance.
    private var fallsShort: Bool { peakLong < settings.distance.km * 0.55 }

    /// A warning for a plan that has to build up very fast. `nil` for any other.
    public var warning: String? {
        guard isAmbitious else { return nil }
        let first = format.distance(max(3, ramp(weekCount).longKm.rounded()), whole: true), last = format.distance(peakLong, whole: true)
        let step = format.distance((longStep * 2).rounded() / 2)
        let risk = "raises your risk of injury" + (settings.injury == .none ? "." : ", more so with your \(settings.injury.history) history.")
        let text = fallsShort
            ? "There are too few weeks to get you ready for this distance. Your longest run before the race is \(last), so plan on walk breaks. Racing on so little \(risk)"
            : "To get you ready in time, your long run grows from \(first) to \(last), about \(step) at a time. That is faster than I would like, and it \(risk)"
        return text + " If something hurts, tell me and rest. A later race would be the safer choice."
    }

    public var phaseRows: [(weeks: String, text: String)] {
        var first = 1
        return phaseLengths.map { phase, weeks in
            defer { first += weeks }
            return (weeks > 1 ? "Weeks \(first)–\(first + weeks - 1)" : "Week \(first)", "\(phase.rawValue). \(phase.focus)")
        }
    }
}
