import Foundation

/// How to pace and fuel race day.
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
    public let gelCount: Int
    public let minutesBetweenGels: Int
    /// Where each gel falls, from 0 at the start to 1 at the finish.
    public let gels: [Double]

    public init(plan: TrainingPlan, target: Int, on day: Day) {
        let km = plan.settings.distance.km
        time = plan.pace(on: day).finish[min(max(target, 0), 2)]
        pace = time / km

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

        let gram = 25.0, carbs = Double(plan.settings.carbs)
        minutesBetweenGels = Int((gram / carbs * 60).rounded())
        gelCount = max(1, Int((carbs * (time / 3600 - 0.5) / gram).rounded()))
        gels = (0 ..< gelCount).map { [time, minutesBetweenGels] in min(0.98, Double(30 + $0 * minutesBetweenGels) * 60 / time) }
    }
}
