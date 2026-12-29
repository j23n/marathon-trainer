import Foundation

/// One of Apple's five heart rate zones, from easiest to hardest. The Watch counts them the same way.
public enum Zone: Int, Codable, CaseIterable, Sendable {
    case one = 1, two, three, four, five

    public var name: String { "Zone \(rawValue)" }

    static let easy = Zone.two
    static let threshold = Zone.four
    /// Where the race is run. A half marathon is short enough to go one zone higher.
    static func race(_ distance: RaceDistance) -> Zone { distance == .full ? .three : .four }
}

/// The heart rates that separate the zones, as set in Apple Health.
///
/// They are health information, so `Backup` takes them out.
public struct HeartZones: Codable, Hashable, Sendable {
    /// Where zones 2 to 5 begin, in beats a minute.
    public let starts: [Double]

    /// `nil` unless there are five zones, each above the one before.
    public init?(starts: [Double]) {
        guard starts.count == Zone.allCases.count - 1, starts[0] > 0, zip(starts, starts.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        self.starts = starts
    }

    public func zone(of beats: Double) -> Zone { Zone(rawValue: starts.count { $0 <= beats } + 1) ?? .five }

    /// Where a zone begins and ends. The lowest has no beginning and the highest no end.
    public func bounds(of zone: Zone) -> (from: Double?, to: Double?) {
        let index = zone.rawValue - 1
        return (index > 0 ? starts[index - 1] : nil, index < starts.count ? starts[index] : nil)
    }

    /// "132–145 bpm"
    public func text(_ zone: Zone) -> String {
        // The first whole beat of a zone.
        let first = { (start: Double) in Int(start.rounded(.up)) }
        return switch bounds(of: zone) {
        case let (from?, to?): "\(first(from))–\(first(to) - 1) bpm"
        case let (nil, to?): "Below \(first(to)) bpm"
        case let (from?, nil): "\(first(from)) bpm and up"
        case (nil, nil): ""
        }
    }

    /// How far into its zone a heart rate is, from 0 to 1. `nil` in the lowest and the highest, which have no end.
    func place(of beats: Double) -> (zone: Zone, share: Double)? {
        let zone = zone(of: beats)
        guard case let (from?, to?) = bounds(of: zone) else { return nil }
        return (zone, (beats - from) / (to - from))
    }
}

/// A few minutes of a run with an even heart rate. How fast someone ran then says what pace goes with that heart rate.
public struct SteadyPart: Codable, Hashable, Sendable {
    /// Beats a minute.
    public let beats: Double
    public let seconds: Double
    public let km: Double

    public init(beats: Double, seconds: Double, km: Double) {
        self.beats = beats
        self.seconds = seconds
        self.km = km
    }

    static let length = 180.0
    /// The heart needs a few minutes to catch up with the legs, and drifts upward in a long run at the same pace.
    private static let counted = 300.0 ..< 3900.0
    /// More than this between the lowest and the highest heart rate is a change of effort.
    private static let mostSpread = 10.0

    /// Finds the steady parts of a run.
    /// - Parameters:
    ///   - pulse: heart rates by seconds from the start.
    ///   - distance: what was covered between two times, in seconds from the start and km. Pauses are gaps.
    public static func find(pulse: [(time: Double, beats: Double)], distance: [(from: Double, to: Double, km: Double)]) -> [SteadyPart] {
        stride(from: counted.lowerBound, to: counted.upperBound, by: length).compactMap { from in
            let to = from + length
            let beats = pulse.filter { $0.time >= from && $0.time < to }.map(\.beats)
            guard beats.count >= 3, let low = beats.min(), let high = beats.max(), high - low <= mostSpread else { return nil }
            var covered = 0.0, km = 0.0
            for piece in distance where piece.to > piece.from {
                let shared = min(to, piece.to) - max(from, piece.from)
                guard shared > 0 else { continue }
                covered += shared
                km += piece.km * shared / (piece.to - piece.from)
            }
            // A gap is a pause, and more than the whole time means that two devices recorded the same run.
            guard covered > length * 0.9, covered < length * 1.1, km > 0, (150 ... 900).contains(length / km) else { return nil }
            let average = beats.reduce(0, +) / Double(beats.count)
            return SteadyPart(beats: (average * 10).rounded() / 10, seconds: length, km: (km * 1000).rounded() / 1000)
        }
    }
}

/// What someone's runs show about their pace in each zone.
struct ZoneCalibration {
    /// Seconds and km in each zone.
    private var totals: [Zone: (seconds: Double, km: Double)] = [:]
    /// How much each of the model's three paces counts, in seconds, by where in the zones the heart rates were.
    private var easy = 0.0, steady = 0.0, threshold = 0.0

    /// Runs change with the training, so older ones no longer count.
    static let days = 42

    init(_ runs: some Sequence<RecordedWorkout>, zones: HeartZones) {
        for part in runs.lazy.filter({ $0.activity == .run }).flatMap({ $0.steady ?? [] }) {
            totals[zones.zone(of: part.beats), default: (0, 0)].seconds += part.seconds
            totals[zones.zone(of: part.beats), default: (0, 0)].km += part.km
            guard let (zone, share) = zones.place(of: part.beats) else { continue }
            // The model's paces belong to the middle of zones 2, 3 and 4. Speed rises evenly with heart rate in between.
            let place = Double(zone.rawValue) + share - 2.5
            if place < 1 {
                easy += part.seconds * (1 - place)
                steady += part.seconds * place
            } else {
                steady += part.seconds * (2 - place)
                threshold += part.seconds * (place - 1)
            }
        }
    }

    /// Seconds per km really run in a zone. `nil` with less than a quarter of an hour there.
    func pace(in zone: Zone) -> Double? {
        guard let total = totals[zone], total.seconds >= 900, total.km > 0 else { return nil }
        return total.seconds / total.km
    }

    /// The fitness that covers the same distance at the same heart rates. `nil` with less than half an hour to go by.
    func fitness(for distance: RaceDistance) -> Fitness? {
        let inner = totals.filter { [.two, .three, .four].contains($0.key) }.values
        guard inner.reduce(0, { $0 + $1.seconds }) >= 1800 else { return nil }
        let km = inner.reduce(0) { $0 + $1.km }
        // From 10 km in 25 minutes to 10 km in 2 hours. A slower one covers less.
        var fast = 1500.0, slow = 7200.0
        for _ in 0 ..< 24 {
            let middle = (fast + slow) / 2, pace = Pace(Fitness(seconds: middle), for: distance)
            if easy / pace.easyAverage + steady / pace.steady + threshold / pace.threshold > km { fast = middle } else { slow = middle }
        }
        return Fitness(seconds: (fast + slow) / 2)
    }
}

/// One zone with what it's for, its heart rates and the pace that goes with it.
public struct ZoneLine: Hashable, Sendable, Identifiable {
    public let zone: Zone
    public let use: String
    /// `nil` without zones from Apple Health.
    public let beats: String?
    /// Seconds per km. `nil` where pace says little, and before a beginner's runs have shown any.
    public let pace: Double?
    /// Whether the pace was really run. Otherwise it's an estimate.
    public let isMeasured: Bool
    public var id: Zone { zone }

    /// All five zones.
    /// - Parameter pace: what the estimates come from.
    public static func all(for distance: RaceDistance, zones: HeartZones?, pace: Pace?) -> [ZoneLine] {
        all(for: distance, zones: zones, pace: pace, measured: nil)
    }

    static func all(for distance: RaceDistance, zones: HeartZones?, pace: Pace?, measured: ZoneCalibration?) -> [ZoneLine] {
        Zone.allCases.map { zone in
            let (use, estimate): (String, Double?) = switch zone {
            case .one: ("Walks and warm-ups", nil)
            case .two: ("Easy and long runs", pace?.easyAverage)
            case .three: (distance == .full ? "Steady runs and your race" : "Between easy and hard", pace?.steady)
            case .four: (distance == .full ? "Threshold runs" : "Threshold, steady runs, your race", pace?.threshold)
            case .five: ("The end of hard repeats", nil)
            }
            // Nobody aims for a pace in the lowest and the highest zone.
            let ran = zone == .one || zone == .five ? nil : measured?.pace(in: zone)
            return ZoneLine(zone: zone, use: use, beats: zones?.text(zone), pace: ran ?? estimate, isMeasured: ran != nil)
        }
    }
}

extension Trainer {
    /// The zones with today's paces.
    public var zoneLines: [ZoneLine] {
        ZoneLine.all(for: settings.distance, zones: log.zones, pace: pace, measured: log.zones.map { ZoneCalibration(log.runs(from: today - ZoneCalibration.days, before: today + 1), zones: $0) })
    }
}
