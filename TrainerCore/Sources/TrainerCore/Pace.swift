import Foundation

/// The training paces and the finish estimate, in seconds per km and seconds.
public struct Pace: Sendable, Hashable {
    public let easy: ClosedRange<Double>
    public let goal: Double
    public let threshold: Double
    public let interval: Double
    /// What the classic formula says, before the correction for the marathon.
    public let formula: Double
    /// Ambitious, realistic, cautious.
    public let finish: [Double]

    public init(_ effort: Effort, for distance: RaceDistance) {
        formula = effort.time(over: distance.km)
        // The formula was at least 10 minutes too fast for half of recreational
        // marathoners (PMC5000509), so the marathon range sits above it.
        finish = distance == .full
            ? [formula + 168, formula + 609, formula + 1187]
            : [formula * 0.98, formula, formula * 1.03]
        goal = finish[1] / distance.km
        interval = effort.time(over: 5) / 5
        let hour = effort.reference.km * pow(3600 / effort.seconds, 1 / 1.07)
        threshold = 3600 / hour
        easy = distance == .full ? goal + 20 ... goal + 65 : goal + 45 ... goal + 90
    }

    public var easyAverage: Double { (easy.lowerBound + easy.upperBound) / 2 }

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

    public static func list(_ items: [String]) -> String {
        items.count > 1 ? items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1] : items.first ?? ""
    }
}
