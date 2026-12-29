import Foundation

/// The first runs of the run-walk plan, which is where someone starts and not how they race. The running between the
/// walk breaks gets longer until there are none left. From then on the runs are the same as in the other plans.
extension SessionMaker {
    /// Seconds per km of a brisk walk.
    private static let walkPace = 630.0

    private var runningPace: Double { pace?.easyAverage ?? 450 }

    /// Minutes of easy running before each minute of walking, from the first week to the last one with walk breaks.
    private static let ladder = [4, 5, 6, 8, 10, 12, 15, 20]

    /// How many weeks a run has walk breaks. The long run keeps them for longer, because its distance grows too. They
    /// are gone by the taper, also in a short plan.
    private func walkingWeeks(_ role: Role) -> Int { min(role == .long ? 12 : 8, plan.buildUp) }

    /// Whether a run still has walk breaks this week.
    func walks(_ role: Role) -> Bool { plan.settings.plan == .runWalk && week < walkingWeeks(role) }

    private func runMinutes(_ role: Role) -> Int { Self.ladder[min(Self.ladder.count - 1, week * Self.ladder.count / walkingWeeks(role))] }

    /// The distance of one stretch of running and the walk after it.
    private func roundKm(run: Int, at pace: Double, walk: Int) -> Double { Double(run) * 60 / pace + Double(walk) * 60 / Self.walkPace }

    /// An easy or a long run in words. One too short for a walk break is a plain easy run.
    private func easyText(_ role: Role, km: Double) -> String {
        fitsWalk(role, km: km) ? "Run \(runMinutes(role)) min in zone 2, walk 1 min" : easy
    }

    /// The same before and after the main part, where only the upper end of the zone counts.
    private func gentleText(km: Double) -> String {
        fitsWalk(.quality, km: km) ? "Run \(runMinutes(.quality)) min, walk 1 min, no higher than zone 2" : Self.gentle
    }

    private func fitsWalk(_ role: Role, km: Double) -> Bool { km >= roundKm(run: runMinutes(role), at: runningPace, walk: 1) }

    /// Whole rounds of running and walking, then a shorter run for what's left of the distance.
    private func easyBlocks(_ role: Role, km: Double, zone: Zone? = nil) -> [WatchWorkout.Block] {
        func part(_ minutes: Int) -> WatchWorkout.Part { .init(name: "Run", goal: .seconds(Double(minutes) * 60), zone: zone) }
        let run = runMinutes(role), round = roundKm(run: run, at: runningPace, walk: 1), rounds = max(0, Int(km / round))
        let left = min(run, Int(((km - Double(rounds) * round) * runningPace / 60).rounded()))
        var blocks: [WatchWorkout.Block] = []
        if rounds > 0 { blocks.append(.init(times: rounds, parts: [part(run), .init(name: "Walk", goal: .seconds(60), isRecovery: true)])) }
        if left > 0 { blocks.append(.init(times: 1, parts: [part(left)])) }
        return blocks
    }

    /// How long a run takes with its walk breaks.
    private func timed(_ session: Session, _ watch: WatchWorkout) -> Session {
        let seconds = watch.blocks.reduce(0.0) { sum, block in
            sum + Double(block.times) * block.parts.reduce(0.0) { if case let .seconds(time) = $1.goal { $0 + time } else { $0 } }
        }
        var session = session
        session.minutes = max(5, Int((seconds / 300).rounded()) * 5)
        return session
    }

    func runWalk(_ role: Role, _ badge: Badge, km: Double, title: String, goal: String, guide: Guide) -> Session {
        let text = easyText(role, km: km), watch = WatchWorkout(blocks: easyBlocks(role, km: km, zone: .easy))
        return timed(run(role, title, badge, km: km, zone: .easy, target: text, goal: goal, steps: [Step(format.distance(km), text)],
                         shape: [Stretch(1, 0.4)], guide: guide, watch: watch), watch)
    }

    /// Short hills first, then race effort between walk breaks. Both are gentler than the harder runs of the other plans.
    func runWalkQuality(_ km: Double) -> Session {
        phase == .base ? runWalkHills(km) : runWalkRaceEffort(km)
    }

    private func runWalkHills(_ km: Double) -> Session {
        // Six short climbs and the way back down are about 1 km.
        let warmup = 2.0, finish = km - warmup - 1
        let watch = WatchWorkout(blocks: easyBlocks(.quality, km: warmup) + [
            .init(times: 6, parts: [
                .init(name: "Uphill", goal: .seconds(30)),
                .init(name: "Walk back down", goal: .seconds(90), isRecovery: true),
            ]),
        ] + easyBlocks(.quality, km: finish))
        return timed(run(.quality, "Short hills", .hills, km: km, zone: nil, target: "6 × 30 s uphill, brisk but smooth", goal: "Build strong legs",
                         steps: [Step("Warm-up " + format.distance(warmup), gentleText(km: warmup)), Step("6 × 30 s uphill", "Brisk effort, walk back down"),
                                 Step("Easy to finish", gentleText(km: finish))],
                         shape: [Stretch(4, 0.34)] + (0 ..< 6).flatMap { _ in [Stretch(1, 0.68), Stretch(1, 0.2)] } + [Stretch(4, 0.34)],
                         guide: .goal, watch: watch), watch)
    }

    private func runWalkRaceEffort(_ km: Double) -> Session {
        let minutes = phase == .peak ? 5 : 3, walk = 2, warmup = 2.0
        // A few minutes are over before the heart rate has caught up, so these go by effort.
        let effort = "Effort \(Guide.goal.effort) of 10"
        // Without a pace, a little faster than an ordinary easy one.
        let round = roundKm(run: minutes, at: pace?.goal ?? 420, walk: walk)
        let count = max(2, min(phase == .peak ? 6 : 8, Int((km - warmup - 1) / round))), finish = km - warmup - Double(count) * round
        let watch = WatchWorkout(blocks: easyBlocks(.quality, km: warmup) + [
            .init(times: count, parts: [
                .init(name: "Race effort", goal: .seconds(Double(minutes) * 60)),
                .init(name: "Walk", goal: .seconds(Double(walk) * 60), isRecovery: true),
            ]),
        ] + easyBlocks(.quality, km: finish))
        return timed(run(.quality, "\(count) × \(minutes) min at race effort", .intervals, km: km, zone: nil,
                         target: "\(effort), then \(walk) min walk", goal: "Get to know your race effort",
                         steps: [Step("Warm-up " + format.distance(warmup), gentleText(km: warmup)), Step("\(count) × \(minutes) min", effort + ", a little faster than easy"),
                                 Step("Walk between them", "\(walk) min"), Step("Easy to finish", gentleText(km: finish))],
                         shape: [Stretch(3, 0.34)] + (0 ..< count).flatMap { _ in [Stretch(2, 0.62), Stretch(1, 0.2)] } + [Stretch(2, 0.34)],
                         guide: .goal, watch: watch), watch)
    }
}
