import Foundation
import HealthKit
import os
import TrainerCore
import WorkoutKit

/// Reads workouts with their effort, calories and heart rate, the heart rate zones, and sleep from Apple Health. It never saves anything there.
///
/// Apple never says whether someone declined reading, so no data and no permission look the same here.
nonisolated struct Health: Sendable {
    private static let log = Logger(subsystem: "MarathonTrainer", category: "Health")
    private let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let reads: Set<HKObjectType> = [
        .workoutType(), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate),
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned), HKQuantityType(.workoutEffortScore),
        HKCategoryType(.sleepAnalysis),
    ]

    /// Asks for access, and returns whether the person has answered, now or earlier. It is `false` when iOS never showed its page.
    func ask() async -> Bool {
        await Self.ask {
            try await store.requestAuthorization(toShare: [], read: Self.reads)
        } isAnswered: {
            await isAnswered()
        }
    }

    /// iOS can finish a request without an error and without showing its page, so only the status afterwards counts.
    static func ask(_ request: () async throws -> Void, isAnswered: () async -> Bool) async -> Bool {
        do {
            try await request()
        } catch {
            log.error("Asking for access failed: \(error)")
        }
        let answered = await isAnswered()
        if !answered { log.error("Asking for access ended without an answer") }
        return answered
    }

    /// Whether iOS has nothing left to ask, because the person chose what to allow on its page or in Settings.
    func isAnswered() async -> Bool {
        do {
            return try await store.statusForAuthorizationRequest(toShare: [], read: Self.reads) == .unnecessary
        } catch {
            Self.log.error("Reading the state of access failed: \(error)")
            return false
        }
    }

    // MARK: Workouts

    /// `nil` when Health can't be read, such as while the iPhone is locked.
    /// - Parameters:
    ///   - sessions: which session each run on the watch belongs to, by the id of its plan.
    ///   - efforts: the ratings known so far, by workout. Without it, ratings aren't read.
    ///   - steady: the steady parts known so far, by workout.
    func workouts(from: Day, sessions: [UUID: String] = [:], efforts: [UUID: Int]?, steady: [UUID: [SteadyPart]] = [:]) async -> [RecordedWorkout]? {
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: from.date(), end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let found = try? await query.result(for: store) else { return nil }
        let own = HKSource.default()
        #if DEBUG && targetEnvironment(simulator)
        let countsOwnRuns = ProcessInfo.processInfo.arguments.contains("-sample-run")
        #else
        let countsOwnRuns = false
        #endif
        var made: [RecordedWorkout] = []
        let recent = Date.now.addingTimeInterval(-3 * 86400)
        for workout in found where workout.sourceRevision.source != own || (countsOwnRuns && workout.workoutActivityType == .running) {
            guard let activity = Self.activity(workout.workoutActivityType) else { continue }
            let pulse = workout.statistics(for: HKQuantityType(.heartRate))
            let beats = HKUnit.count().unitDivided(by: .minute())
            var session: String?
            if activity == .run, !sessions.isEmpty, let plan = try? await workout.workoutPlan { session = sessions[plan.id] }
            var effort = efforts?[workout.uuid]
            // Someone can still rate or change a run from the last days. Older ones stay as they are.
            if let efforts, activity == .run, efforts[workout.uuid] == nil || workout.startDate > recent { effort = await rating(of: workout) }
            var parts = steady[workout.uuid]
            // A run can arrive before all of its heart rates do.
            if activity == .run, parts == nil || parts?.isEmpty == true && workout.startDate > recent { parts = await self.steady(in: workout) }
            made.append(RecordedWorkout(
                id: workout.uuid, activity: activity, day: Day(workout.startDate), seconds: workout.duration,
                km: activity == .run ? workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)) : nil,
                averagePulse: pulse?.averageQuantity()?.doubleValue(for: beats),
                peakPulse: pulse?.maximumQuantity()?.doubleValue(for: beats),
                calories: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                elevation: (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter()), effort: effort, sessionID: session, steady: parts))
        }
        return made
    }

    /// How hard a workout was, as rated on the Watch or in the Fitness app, from 1 to 10.
    private func rating(of workout: HKWorkout) async -> Int? {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.workoutEffortScore), predicate: HKQuery.predicateForWorkoutEffortSamplesRelated(workout: workout, activity: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        guard let score = try? await query.result(for: store).first?.quantity.doubleValue(for: .appleEffortScore()), score >= 1 else { return nil }
        return min(10, Int(score.rounded()))
    }

    /// The parts of a run that show which pace goes with which heart rate. `nil` when they can't be read.
    private func steady(in workout: HKWorkout) async -> [SteadyPart]? {
        do {
            let pulse = try await series(.heartRate, in: workout), distance = try await series(.distanceWalkingRunning, in: workout)
            let beats = HKUnit.count().unitDivided(by: .minute())
            return SteadyPart.find(pulse: pulse.map { ($0.from, $0.quantity.doubleValue(for: beats)) },
                                   distance: distance.map { ($0.from, $0.to, $0.quantity.doubleValue(for: .meterUnit(with: .kilo))) })
        } catch {
            Self.log.error("Reading a run's heart rate failed: \(error)")
            return nil
        }
    }

    /// Every single measurement of a workout, in seconds from its start. Health merges older ones into long samples,
    /// which an ordinary query would return as one.
    private func series(_ type: HKQuantityTypeIdentifier, in workout: HKWorkout) async throws -> [(from: Double, to: Double, quantity: HKQuantity)] {
        let query = HKQuantitySeriesSampleQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(type), predicate: HKQuery.predicateForObjects(from: workout)), options: .orderByQuantitySampleStartDate)
        var made: [(from: Double, to: Double, quantity: HKQuantity)] = []
        for try await entry in query.results(for: store) {
            made.append((entry.dateInterval.start.timeIntervalSince(workout.startDate), entry.dateInterval.end.timeIntervalSince(workout.startDate), entry.quantity))
        }
        return made
    }

    /// The person's heart rate zones, which Apple works out unless they set their own. The Watch uses the same ones.
    /// `nil` before iOS 27, and in a build from before Xcode 27.
    func zones() async -> HeartZones? {
        #if compiler(>=6.4)
        guard #available(iOS 27, *) else { return nil }
        do {
            let found = try await store.preferredWorkoutZoneConfiguration(for: HKQuantityType(.heartRate))
            let beats = HKUnit.count().unitDivided(by: .minute())
            return found.flatMap { HeartZones(starts: $0.zones.dropFirst().compactMap { $0.minimum?.doubleValue(for: beats) }) }
        } catch {
            Self.log.error("Reading the heart rate zones failed: \(error)")
            return nil
        }
        #else
        return nil
        #endif
    }

    private static func activity(_ type: HKWorkoutActivityType) -> Activity? {
        switch type {
        case .running: .run
        case .functionalStrengthTraining, .traditionalStrengthTraining: .strength
        case .coreTraining, .pilates: .core
        case .yoga, .flexibility, .mindAndBody: .yoga
        default: nil
        }
    }

    /// Heart rate through a workout, as minutes from its start and beats a minute.
    func pulse(during id: UUID) async -> [(minute: Double, beats: Double)] {
        let find = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
        guard let workout = try? await find.result(for: store).first else { return [] }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: store) else { return [] }
        let beats = HKUnit.count().unitDivided(by: .minute())
        let every = max(1, samples.count / 120)
        return samples.enumerated().compactMap { index, sample in
            index % every == 0 ? (sample.startDate.timeIntervalSince(workout.startDate) / 60, sample.quantity.doubleValue(for: beats)) : nil
        }
    }

    /// How long the two halves of a run took, in seconds.
    func halves(of id: UUID) async -> (first: Double, second: Double)? {
        let find = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
        guard let workout = try? await find.result(for: store).first else { return nil }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.distanceWalkingRunning), predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: store), samples.count > 20 else { return nil }
        let half = samples.reduce(0) { $0 + $1.quantity.doubleValue(for: .meter()) } / 2
        var ran = 0.0
        for sample in samples {
            let meters = sample.quantity.doubleValue(for: .meter())
            if ran + meters >= half, meters > 0 {
                let share = (half - ran) / meters
                let first = sample.startDate.timeIntervalSince(workout.startDate) + sample.endDate.timeIntervalSince(sample.startDate) * share
                return first > 0 && first < workout.duration ? (first, workout.duration - first) : nil
            }
            ran += meters
        }
        return nil
    }

    #if DEBUG && targetEnvironment(simulator)
    /// A 6.2 km run that just ended, with heart rate, calories and elevation, as a Watch would record it.
    func addSampleRun(end: Date) async {
        let distance = HKQuantityType(.distanceWalkingRunning), pulse = HKQuantityType(.heartRate), rest = HKQuantityType(.restingHeartRate)
        let energy = HKQuantityType(.activeEnergyBurned), sleep = HKCategoryType(.sleepAnalysis)
        let start = end.addingTimeInterval(-44 * 60), beats = HKUnit.count().unitDivided(by: .minute())
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await store.requestAuthorization(toShare: [.workoutType(), distance, pulse, energy, rest, sleep], read: Self.reads)
            var samples: [HKSample] = [HKQuantitySample(type: distance, quantity: HKQuantity(unit: .meterUnit(with: .kilo), doubleValue: 6.2), start: start, end: end),
                                       HKQuantitySample(type: energy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 436), start: start, end: end)]
            for minute in 0 ..< 44 {
                let time = start.addingTimeInterval(Double(minute) * 60)
                samples.append(HKQuantitySample(type: pulse, quantity: HKQuantity(unit: beats, doubleValue: 118 + Double(min(minute, 25))), start: time, end: time))
            }
            var others: [HKSample] = []
            for night in 0 ..< 14 {
                let wake = Day(end).date(minutes: 7 * 60).addingTimeInterval(Double(-night) * 86400)
                others.append(HKCategorySample(type: sleep, value: HKCategoryValueSleepAnalysis.asleepCore.rawValue, start: wake.addingTimeInterval(-(night == 0 ? 8.1 : 7) * 3600), end: wake))
                others.append(HKQuantitySample(type: rest, quantity: HKQuantity(unit: beats, doubleValue: 52), start: wake, end: wake))
            }
            try await builder.beginCollection(at: start)
            try await builder.addSamples(samples)
            try await builder.addMetadata([HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: 48)])
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            try await store.save(others)
        } catch {
            Self.log.error("Adding a sample run failed: \(error)")
        }
    }
    #endif

    // MARK: The body

    func body(today: Day) async -> BodyReport {
        async let nights = nights(today: today)
        async let pulses = restingPulses(today: today)
        return await BodyReport(nights: nights, pulses: pulses, today: today)
    }

    private func nights(today: Day) async -> [Day: Double] {
        let asleep = HKCategoryValueSleepAnalysis.predicateForSamples(equalTo: HKCategoryValueSleepAnalysis.allAsleepValues)
        let time = HKQuery.predicateForSamples(withStart: (today - 15).date(minutes: 18 * 60), end: nil)
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [asleep, time]))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: store) else { return [:] }
        // A night belongs to the day it ends on. A watch and a phone can both record it, so overlaps count once.
        var spans: [Day: [(start: Date, end: Date)]] = [:]
        for sample in samples {
            let day = Day(sample.endDate.addingTimeInterval(6 * 3600))
            var night = spans[day] ?? []
            if let last = night.last, sample.startDate <= last.end {
                night[night.count - 1].end = max(last.end, sample.endDate)
            } else {
                night.append((sample.startDate, sample.endDate))
            }
            spans[day] = night
        }
        return spans.mapValues { $0.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 3600 }
    }

    private func restingPulses(today: Day) async -> [Day: Double] {
        let from = (today - 28).date()
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.restingHeartRate), predicate: HKQuery.predicateForSamples(withStart: from, end: nil)),
            options: .discreteAverage, anchorDate: from, intervalComponents: DateComponents(day: 1))
        guard let found = try? await query.result(for: store) else { return [:] }
        var made: [Day: Double] = [:]
        found.enumerateStatistics(from: from, to: (today + 1).date()) { day, _ in
            if let value = day.averageQuantity()?.doubleValue(for: .count().unitDivided(by: .minute())) { made[Day(day.startDate)] = value }
        }
        return made
    }

    // MARK: News

    /// Calls `news` whenever a workout is recorded or rated, also while the app is closed. Call it once at launch.
    func watch(_ news: @escaping @Sendable () async -> Void) {
        for type in [HKSampleType.workoutType(), HKQuantityType(.workoutEffortScore)] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { @Sendable _, done, error in
                nonisolated(unsafe) let done = done
                guard error == nil else { return done() }
                Task {
                    await news()
                    done()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .immediate) { @Sendable ok, error in
                if !ok { Self.log.error("Background delivery is off: \(String(describing: error))") }
            }
        }
    }
}
