import Foundation
import HealthKit
import os
import TrainerCore
import WorkoutKit

/// Reads runs, heart rate and sleep from Apple Health, and saves the sessions done on the iPhone.
///
/// Apple never says whether someone declined reading, so no data and no permission look the same here.
nonisolated struct Health: Sendable {
    private static let log = Logger(subsystem: "MarathonTrainer", category: "Health")
    private let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let reads: Set<HKObjectType> = [
        .workoutType(), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate),
        HKQuantityType(.distanceWalkingRunning), HKCategoryType(.sleepAnalysis),
    ]
    private static let writes: Set<HKSampleType> = [.workoutType()]

    /// Asks for access, and returns whether the person has answered, now or earlier. It is `false` when iOS never showed its page.
    func ask() async -> Bool {
        await Self.ask {
            try await store.requestAuthorization(toShare: Self.writes, read: Self.reads)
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
            return try await store.statusForAuthorizationRequest(toShare: Self.writes, read: Self.reads) == .unnecessary
        } catch {
            Self.log.error("Reading the state of access failed: \(error)")
            return false
        }
    }

    /// Whether this app may save workouts. Unlike for reading, Apple does tell.
    var canSave: Bool { store.authorizationStatus(for: .workoutType()) == .sharingAuthorized }

    // MARK: Workouts

    /// `nil` when Health can't be read, such as while the iPhone is locked.
    /// - Parameter sessions: which session each run on the watch belongs to, by the id of its plan.
    func workouts(from: Day, sessions: [UUID: String] = [:]) async -> [RecordedWorkout]? {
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
        for workout in found where workout.sourceRevision.source != own || (countsOwnRuns && workout.workoutActivityType == .running) {
            guard let activity = Self.activity(workout.workoutActivityType) else { continue }
            let pulse = workout.statistics(for: HKQuantityType(.heartRate))
            let beats = HKUnit.count().unitDivided(by: .minute())
            var session: String?
            if activity == .run, !sessions.isEmpty, let plan = try? await workout.workoutPlan { session = sessions[plan.id] }
            made.append(RecordedWorkout(
                id: workout.uuid, activity: activity, day: Day(workout.startDate), seconds: workout.duration,
                km: activity == .run ? workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)) : nil,
                averagePulse: pulse?.averageQuantity()?.doubleValue(for: beats),
                peakPulse: pulse?.maximumQuantity()?.doubleValue(for: beats), sessionID: session))
        }
        return made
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

    /// Saves a session that was just finished, unless something of its kind was recorded today. Returns the workout's id.
    func save(_ session: Session, end: Date) async -> UUID? {
        let types: [Activity: HKWorkoutActivityType] = [.strength: .functionalStrengthTraining, .core: .coreTraining, .yoga: .yoga]
        guard let type = types[session.activity], canSave else { return nil }
        let recorded = await workouts(from: session.day) ?? []
        guard !recorded.contains(where: { $0.activity == session.activity && $0.day == session.day }) else { return nil }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = type
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: end.addingTimeInterval(-Double(session.minutes) * 60))
            try await builder.endCollection(at: end)
            return try await builder.finishWorkout()?.uuid
        } catch {
            Self.log.error("Saving a workout failed: \(error)")
            return nil
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// A 6.2 km run that just ended, with heart rate, as a Watch would record it.
    func addSampleRun(end: Date) async {
        let distance = HKQuantityType(.distanceWalkingRunning), pulse = HKQuantityType(.heartRate), rest = HKQuantityType(.restingHeartRate)
        let sleep = HKCategoryType(.sleepAnalysis)
        let start = end.addingTimeInterval(-44 * 60), beats = HKUnit.count().unitDivided(by: .minute())
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await store.requestAuthorization(toShare: [.workoutType(), distance, pulse, rest, sleep], read: Self.reads)
            var samples: [HKSample] = [HKQuantitySample(type: distance, quantity: HKQuantity(unit: .meterUnit(with: .kilo), doubleValue: 6.2), start: start, end: end)]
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
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
            try await store.save(others)
        } catch {
            Self.log.error("Adding a sample run failed: \(error)")
        }
    }
    #endif

    /// Takes back a workout this app saved.
    func delete(_ id: UUID) async {
        let find = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
        guard let workout = try? await find.result(for: store).first else { return }
        try? await store.delete(workout)
    }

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

    /// Calls `news` whenever a workout is recorded, also while the app is closed. Call it once at launch.
    func watch(_ news: @escaping @Sendable () async -> Void) {
        let query = HKObserverQuery(sampleType: .workoutType(), predicate: nil) { @Sendable _, done, error in
            nonisolated(unsafe) let done = done
            guard error == nil else { return done() }
            Task {
                await news()
                done()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: .workoutType(), frequency: .immediate) { @Sendable ok, error in
            if !ok { Self.log.error("Background delivery is off: \(String(describing: error))") }
        }
    }
}
