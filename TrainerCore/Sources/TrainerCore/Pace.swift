import Foundation

/// How fast someone is, as the time they could race 10 km in. All paces come from it.
public struct Fitness: Hashable, Sendable {
    /// Seconds over 10 km.
    public let seconds: Double

    public init(seconds: Double) { self.seconds = seconds }

    /// From a race or a run, in seconds and km.
    public init(running seconds: Double, km: Double) { self.seconds = Pace.riegel(seconds, from: km, to: 10) }

    /// The fitness whose goal pace this is, in seconds per km.
    public init(goal: Double, for distance: RaceDistance) {
        self.init(running: goal * distance.km - Pace.marathonExtra(distance), km: distance.km)
    }

    /// The fitness whose easy runs are this fast on average, in seconds per km.
    public init(easy: Double, for distance: RaceDistance) {
        self.init(goal: easy - Pace.easyExtra(distance), for: distance)
    }

    /// Reads a run as a race result. Short runs say too little.
    public init?(_ run: RecordedWorkout) {
        guard run.activity == .run, let km = run.km, km >= 4.9, let pace = run.pace, pace > 150 else { return nil }
        self.init(running: run.seconds, km: km)
    }

    public func time(over km: Double) -> Double { Pace.riegel(seconds, from: 10, to: km) }
    func slowed(by share: Double) -> Fitness { Fitness(seconds: seconds * share) }
}

/// The paces to expect at each effort and the finish estimate, in seconds per km and seconds.
public struct Pace: Sendable, Hashable {
    public let easy: ClosedRange<Double>
    public let goal: Double
    /// In the middle of zone 3, which is close to marathon pace for either distance.
    public let steady: Double
    public let threshold: Double
    /// Ambitious, realistic, cautious, as far apart as at the start of a plan.
    public let finish: [Double]

    public init(_ fitness: Fitness, for distance: RaceDistance) {
        let formula = fitness.time(over: distance.km)
        // The formula was at least 10 minutes too fast for half of recreational
        // marathoners (PMC5000509), so the marathon range sits above it.
        finish = distance == .full
            ? [formula + 168, formula + Self.marathonExtra(distance), formula + 1187]
            : [formula * 0.98, formula, formula * 1.03]
        goal = finish[1] / distance.km
        steady = (fitness.time(over: RaceDistance.full.km) + Self.marathonExtra(.full)) / RaceDistance.full.km
        threshold = 3600 / (10 * pow(3600 / fitness.seconds, 1 / 1.07))
        let middle = goal + Self.easyExtra(distance)
        easy = middle - 22.5 ... middle + 22.5
    }

    public var easyAverage: Double { (easy.lowerBound + easy.upperBound) / 2 }

    /// Seconds a realistic finish takes longer than the formula says.
    static func marathonExtra(_ distance: RaceDistance) -> Double { distance == .full ? 609 : 0 }
    /// Seconds per km an easy run is slower than goal pace.
    static func easyExtra(_ distance: RaceDistance) -> Double { distance == .full ? 42.5 : 67.5 }

    public static func riegel(_ seconds: Double, from: Double, to: Double) -> Double {
        seconds * pow(to / from, 1.07)
    }
}

/// Writes distances, paces and times in the person's unit.
public struct Formatter: Sendable, Hashable {
    public var unit: LengthUnit
    public init(_ unit: LengthUnit) { self.unit = unit }
    private static let mile = 1.60934

    public func value(_ km: Double) -> Double { unit == .mi ? km / Self.mile : km }

    /// A whole distance without its unit.
    public func number(_ km: Double) -> String { "\(Int(value(km).rounded()))" }

    public func distance(_ km: Double, whole: Bool = false) -> String {
        let number = value(km)
        let shown = whole ? number.rounded() : unit == .mi ? (number * 2).rounded() / 2 : (number * 10).rounded() / 10
        return shown.formatted(.number.precision(.fractionLength(0 ... 1)).grouping(.never).locale(Locale(identifier: "en_US"))) + " " + unit.rawValue
    }

    public func pace(_ secondsPerKm: Double) -> String {
        Self.clock(convert(secondsPerKm)) + " /" + unit.rawValue
    }

    public func pace(_ range: ClosedRange<Double>) -> String {
        Self.clock(convert(range.lowerBound)) + "–" + Self.clock(convert(range.upperBound)) + " /" + unit.rawValue
    }

    /// The next pace up or down on a scale of 5 seconds, in the person's unit.
    public func stepped(_ pace: Double, by steps: Int) -> Double {
        let shown = (convert(pace) / 5).rounded() * 5 + Double(steps) * 5
        return unit == .mi ? shown / Self.mile : shown
    }

    /// "48 m", or "157 ft" with miles. `nil` when nothing was measured.
    public func elevation(_ meters: Double?) -> String? {
        Self.measured(meters.map { unit == .mi ? $0 / 0.3048 : $0 }).map { "\($0) " + (unit == .mi ? "ft" : "m") }
    }

    /// "640 kcal". `nil` when nothing was measured.
    public static func calories(_ kcal: Double?) -> String? { measured(kcal).map { "\($0) kcal" } }

    /// A 0 only means that nobody measured it.
    private static func measured(_ value: Double?) -> Int? {
        value.map { Int($0.rounded()) }.flatMap { $0 > 0 ? $0 : nil }
    }

    private func convert(_ pace: Double) -> Double { unit == .mi ? pace * Self.mile : pace }

    /// 4:13:09, or 6:05 under an hour.
    public static func clock(_ seconds: Double) -> String {
        let all = Int(seconds.rounded()), h = all / 3600, m = all % 3600 / 60, s = all % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 4:13, in hours and minutes.
    public static func hours(_ seconds: Double) -> String {
        let all = Int((seconds / 60).rounded())
        return String(format: "%d:%02d", all / 60, all % 60)
    }

    /// "55 min", or "3 h 50 min" from two hours on.
    public static func duration(_ minutes: Int) -> String {
        guard minutes >= 120 else { return "\(minutes) min" }
        return "\(minutes / 60) h" + (minutes % 60 > 0 ? " \(minutes % 60) min" : "")
    }

    public static func list(_ items: [String]) -> String {
        items.count > 1 ? items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1] : items.first ?? ""
    }
}
