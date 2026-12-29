import Foundation

/// How to pace race day.
public struct RacePlan: Sendable {
    public struct Split: Identifiable, Sendable, Hashable {
        public let from: Double
        public let to: Double
        /// Next to the average pace. Above 1 is slower.
        public let factor: Double
        public let name: String
        public let pace: Double
        public let paceText: String
        /// The race clock at the end of the split.
        public let clock: String
        public var id: Double { from }
    }

    public let time: Double
    public let pace: Double
    public let splits: [Split]

    /// `nil` until a beginner's runs have shown a pace.
    public init?(plan: TrainingPlan, on day: Day) {
        guard let paces = plan.pace(on: day) else { return nil }
        let km = plan.settings.distance.km
        pace = paces.goal
        time = pace * km

        // A slow start and a quicker finish. The stretch before the finish takes up the difference.
        let cuts: [(Double, Double, Double?)] = plan.settings.distance == .full
            ? [(0, 5, 1.02), (5, 30, 1), (30, 40, nil), (40, km, 0.98)]
            : [(0, 3, 1.02), (3, 15, 1), (15, 20, nil), (20, km, 0.98)]
        let known = cuts.reduce(0) { $0 + ($1.1 - $1.0) * ($1.2 ?? 0) }
        let open = cuts.reduce(0) { $0 + ($1.2 == nil ? $1.1 - $1.0 : 0) }
        var clock = 0.0, made: [Split] = []
        for (from, to, factor) in cuts {
            let factor = factor ?? (km - known) / open
            clock += (to - from) * factor * pace
            made.append(Split(from: from, to: to, factor: factor, name: to == km ? "To the finish" : "To " + plan.format.distance(to),
                              pace: pace * factor, paceText: plan.format.pace(pace * factor), clock: Formatter.clock(clock)))
        }
        splits = made
    }
}
