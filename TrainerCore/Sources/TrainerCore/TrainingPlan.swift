import Foundation

public enum Phase: String, CaseIterable, Sendable {
    case base = "Base", build = "Build", peak = "Peak", taper = "Taper"
    public var focus: String {
        switch self {
        case .base: "Easy km and hills"
        case .build: "Intervals and race effort"
        case .peak: "Longest runs"
        case .taper: "Rest, then race"
        }
    }
}

/// How fast someone is from a day on. `nil` until a beginner's runs have shown it.
struct PaceStep: Hashable, Sendable {
    let from: Day
    let fitness: Fitness?
}

/// The whole road to race day, worked out from the settings. The same settings always give the same plan.
public struct TrainingPlan: Sendable {
    public let settings: PlanSettings
    /// Weeks the person asked to be lighter.
    public let easierWeeks: Set<Int>
    /// Where the plan went on from what was really run, by the first week that changed.
    public let rebuilds: [Int: Rebuild]
    /// What the paces come from, oldest first.
    let paceSteps: [PaceStep]
    /// Only to say the heart rates next to a zone. The plan is the same without them.
    let zones: HeartZones?
    public let format: Formatter

    /// Whole weeks from the start to the race. The rest of the week the plan was made in doesn't count.
    public let available: Int
    /// Every week with training, also when the first one is only a few days long.
    public let weekCount: Int
    /// The first day with training. It can be in the middle of the first week.
    public let start: Day
    /// The Monday of the first week, which the weeks are counted from.
    private let firstMonday: Day
    /// The weeks before the distances start to grow: the rest of the week the plan was made in, and what a far race
    /// leaves over. They stay at the distance the person runs now.
    public let steadyWeeks: Int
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
        self.init(settings, easierWeeks: easierWeeks, rebuilds: rebuilds, paceSteps: settings.paces.map {
            PaceStep(from: $0.from, fitness: $0.value.fitness(for: settings.distance))
        })
    }

    init(_ settings: PlanSettings, easierWeeks: Set<Int>, rebuilds: [Int: Rebuild], paceSteps: [PaceStep], zones: HeartZones? = nil) {
        self.settings = settings
        self.easierWeeks = easierWeeks
        self.rebuilds = rebuilds
        self.paceSteps = paceSteps
        self.zones = zones
        format = Formatter(settings.unit)
        let full = settings.distance == .full
        let raceWeek = settings.raceDay.monday, isCut = settings.firstDay.weekday > 0
        available = (raceWeek - settings.firstDay.monday) / 7 + (isCut ? 0 : 1)
        // A race that is too soon still gets four weeks to show, which then start before today.
        let growing = max(4, min(full ? 20 : 14, available))
        steadyWeeks = max(0, available - growing) + (isCut && available >= 4 ? 1 : 0)
        weekCount = steadyWeeks + growing
        firstMonday = raceWeek - (weekCount - 1) * 7
        start = available >= 4 ? settings.firstDay : firstMonday
        let taper = full ? 3 : 2, climbing = max(1, growing - taper)
        buildUp = steadyWeeks + climbing
        let base = max(1, Int((Double(climbing) * 0.35).rounded()))
        let build = Int((Double(climbing - base) * 0.62).rounded())
        phaseLengths = [(.base, steadyWeeks + base), (.build, build), (.peak, climbing - base - build), (.taper, taper)].filter { $0.1 > 0 }

        let share = switch settings.plan.runsPerWeek {
        case 3: full ? 0.56 : 0.5
        case 4: full ? 0.46 : 0.4
        default: full ? 0.38 : 0.34
        }
        ramps = [ramp(first: 0, from: steadyWeeks, weeklyKm: settings.weeklyKm, longKm: settings.weeklyKm * share, share: share)]
        for (week, rebuild) in rebuilds.sorted(by: { $0.key < $1.key }) where week > 0 && week < buildUp {
            ramps.append(ramp(first: week, from: max(week - 1, steadyWeeks), weeklyKm: rebuild.weeklyKm, longKm: rebuild.longKm, share: share))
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
    func isAmbitious(_ week: Int) -> Bool { ramp(week).longStep > 2 }
    public var raceDay: Day { settings.raceDay }

    // MARK: Weeks

    /// The week a day belongs to. Below 0 before the plan starts, and `weekCount` or more after the race week.
    public func week(of day: Day) -> Int { Int((Double(day - firstMonday) / 7).rounded(.down)) }
    public func day(week: Int, weekday: Int) -> Day { firstMonday + week * 7 + weekday }
    public func monday(of week: Int) -> Day { firstMonday + week * 7 }
    /// The first week with all its days. The one the plan was made in can be cut short.
    public var firstWholeWeek: Int { start > firstMonday ? 1 : 0 }

    public func phase(_ week: Int) -> Phase {
        var end = 0
        for (phase, weeks) in phaseLengths {
            end += weeks
            if week < end { return phase }
        }
        return .taper
    }

    public func isRecoveryWeek(_ week: Int) -> Bool { week >= steadyWeeks && week < buildUp - 1 && (week - steadyWeeks + 1) % 4 == 0 }

    public func focus(_ week: Int) -> String {
        if week == weekCount - 1 { return "Race week. Stay fresh." }
        if easierWeeks.contains(week) { return "Eased off at your request" }
        if isRecoveryWeek(week) { return "Recovery week, about a fifth lighter" }
        if week < steadyWeeks { return week < firstWholeWeek ? "The rest of this week" : "Steady, before the distance grows" }
        return switch phase(week) {
        case .base: "Easy distance and hills"
        case .build: "Intervals and race effort"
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
        let ramp = ramp(week), week = min(week, buildUp - 1), weeks = Double(max(0, week - ramp.from))
        let climb = weeks / Double(max(1, buildUp - 1 - ramp.from))
        return min(ramp.weeklyKm + (ramp.top - ramp.weeklyKm) * climb, ramp.weeklyKm * pow(1.08, weeks))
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

    /// `nil` until a beginner's runs have shown it.
    public func pace(on day: Day) -> Pace? {
        let step = paceSteps.last { $0.from <= day } ?? paceSteps.first
        return step?.fitness.map { Pace($0, for: settings.distance) }
    }

    // MARK: The typical week

    /// What falls on each day, Monday first, before anything about a certain week.
    public func slots(_ mix: Mix) -> [[Role]] {
        // Written for a long run on Sunday and shifted when it's on another day.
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

    /// What the trainer says about a mix.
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
        guard day >= start else { return [] }
        let make = SessionMaker(plan: self, week: week, day: day)
        if week == weekCount - 1 { return raceWeek(make) }
        let planned = slots(settings.mix(on: day))[weekday].compactMap(make.session)
        return beforeRace(planned, make)
    }

    private func raceWeek(_ make: SessionMaker) -> [Session] {
        switch raceDay - make.day {
        case 0: [make.race()]
        case 1: [make.yoga()]
        case 3: [make.easyRun(.easy, km: 4, title: "Easy run with 4 short strides")]
        case 5: [make.easyRun(.easy, km: 6, title: "Easy run with 4 short strides")]
        default: []
        }
    }

    /// A race early in its week reaches into the week before, so that nobody lifts or runs long just ahead of it.
    private func beforeRace(_ sessions: [Session], _ make: SessionMaker) -> [Session] {
        let left = raceDay - make.day
        guard left <= 6 else { return sessions }
        if left == 1 { return [make.yoga()] }
        return sessions.compactMap { session in
            guard let km = session.km else { return session.role == .strength ? nil : session }
            return make.easyRun(session.role, km: min(km, left <= 3 ? 4 : 8), title: "Easy run")
        }
    }

    // MARK: How the person feels

    public func adjusted(_ sessions: [Session], for feeling: Feeling) -> [Session] {
        switch feeling {
        case .good: return sessions
        case .pain: return []
        case .ache, .tired, .short: break
        }
        return sessions.map { session in
            if session.isRace { return session }
            if let km = session.km {
                // Made for its planned day, so that it keeps its id.
                let make = SessionMaker(plan: self, week: week(of: session.plannedDay), day: session.plannedDay)
                var eased = switch feeling {
                case .ache: make.easyRun(session.role, km: max(3, (km * 0.6).rounded()), title: "Easy run, flat route", goal: "Keep moving without the strain")
                case .short: make.easyRun(session.role, km: min(km, 4), title: "Short easy run", goal: "Keep the habit alive")
                default: make.easyRun(session.role, km: max(3, (km * 0.7).rounded()), title: session.role == .long ? "Shorter long run" : "Easy run")
                }
                eased.day = session.day
                return eased
            }
            guard session.activity != .yoga else { return session }
            var changed = session
            switch feeling {
            case .ache:
                changed.activity = .yoga
                changed.badge = .yoga
                changed.title = "Gentle yoga"
            case .short: changed.title += ", kept short"
            default: changed.title += ", kept light"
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
    /// One thing that makes the plan fit the person.
    public struct Reason: Hashable, Sendable {
        /// `nil` for how the plan grows.
        public let badge: Badge?
        public let title: String
        public let text: String
    }

    public var reasons: [Reason] {
        let strength = days(of: .strength, in: settings.latestMix).map { Day.names[$0] }
        // Whole kilometers for every run can add up to a little more or less than now.
        let first = format.distance(km(steadyWeeks), whole: true), now = format.distance(settings.weeklyKm, whole: true)
        let growth = Int(((fullVolume(steadyWeeks + 1) / fullVolume(steadyWeeks) - 1) * 100).rounded())
        return [
            Reason(badge: .easy, title: first, text: "a week to start, " + (first == now ? "same as now" : "close to your \(now) now")),
            isAmbitious ? Reason(badge: nil, title: "+" + longStepText, text: "at a time on your long run")
                : growth < 1 ? Reason(badge: nil, title: "Steady", text: "distance, with every fourth week easier")
                : Reason(badge: nil, title: "+\(growth)%", text: "a week" + (steadyWeeks > 1 ? " after week \(steadyWeeks)" : "") + ", with every fourth easier"),
            strength.isEmpty ? Reason(badge: .strength, title: "None", text: "for now, but you can add it at any time")
                : Reason(badge: .strength, title: strength.joined(separator: ", "), text: "never right before a key run"),
        ]
    }

    private var longStepText: String { format.distance((longStep * 2).rounded() / 2) }

    /// The longest run before the race, unless weeks are made easier.
    var peakLong: Double { fullLongKm(buildUp - 1).rounded() }

    /// A plan that has to build up very fast.
    public struct Warning: Hashable, Sendable {
        public let title: String
        public let text: String
        /// The longest run of each week from when they start to grow until race week, in km.
        public let longest: [Double]
    }

    /// `nil` when the plan builds up at a sensible rate.
    public var warning: Warning? {
        guard isAmbitious else { return nil }
        let longest = (steadyWeeks ..< weekCount - 1).map(longKm)
        // Even the fastest build-up can leave the longest run far from the race's distance.
        if peakLong < settings.distance.km * 0.55 {
            let advice = settings.distance == .full ? "plan on walk breaks" : "start very slowly"
            return Warning(title: "There are too few weeks", text: "Your longest run before the race is \(format.distance(peakLong, whole: true)), so \(advice). Racing on so little raises your risk of injury.", longest: longest)
        }
        return Warning(title: "That is a steep climb", text: "Your long run has to grow by about \(longStepText) at a time. That raises your risk of injury.", longest: longest)
    }
}
