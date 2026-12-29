import CryptoKit
import Foundation
import HealthKit
import TrainerCore
import WorkoutKit

/// Puts runs into Apple's Workout app on the Watch. Only runs go there.
///
/// `WorkoutScheduler` isn't sendable and its calls leave the caller's actor, so what uses it is `@concurrent`.
nonisolated struct WatchRuns: Sendable {
    enum Access: Sendable { case unsupported, declined, ready }

    static var isSupported: Bool { WorkoutScheduler.isSupported }

    /// Asks the first time.
    @concurrent func access() async -> Access {
        guard Self.isSupported else { return .unsupported }
        let scheduler = WorkoutScheduler.shared
        var state = await scheduler.authorizationState
        if state == .notDetermined { state = await scheduler.requestAuthorization() }
        return state == .authorized ? .ready : .declined
    }

    /// Makes the Watch hold exactly these runs, and returns which session each belongs to.
    /// - Parameter minutes: when a run shows as due, in minutes after midnight.
    @concurrent func update(_ runs: [Session], minutes: Int) async -> [UUID: String] {
        guard Self.isSupported, await WorkoutScheduler.shared.authorizationState == .authorized else { return [:] }
        let scheduler = WorkoutScheduler.shared
        var wanted: [UUID: (plan: WorkoutPlan, day: Day)] = [:], sessions: [UUID: String] = [:]
        for run in runs.prefix(WorkoutScheduler.maxAllowedScheduledWorkoutCount) {
            guard let steps = run.watch else { continue }
            let plan = Self.plan(run, steps)
            wanted[plan.id] = (plan, run.day)
            sessions[plan.id] = run.id
        }
        for scheduled in await scheduler.scheduledWorkouts {
            let sameDay = wanted[scheduled.plan.id].map { Self.date($0.day, minutes) }.map {
                $0.year == scheduled.date.year && $0.month == scheduled.date.month && $0.day == scheduled.date.day
            }
            if sameDay == true { wanted[scheduled.plan.id] = nil } else { await scheduler.remove(scheduled.plan, at: scheduled.date) }
        }
        for (plan, day) in wanted.values { await scheduler.schedule(plan, at: Self.date(day, minutes)) }
        return sessions
    }

    private static func date(_ day: Day, _ minutes: Int) -> DateComponents {
        var parts = day.components
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        return DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute)
    }

    // MARK: Building a workout

    static func plan(_ run: Session, _ steps: WatchWorkout) -> WorkoutPlan {
        let workout = CustomWorkout(
            activity: .running, location: .outdoor, displayName: run.title, warmup: steps.warmup.map(step),
            blocks: steps.blocks.map { block in
                IntervalBlock(steps: block.parts.map { IntervalStep($0.isRecovery ? .recovery : .work, step: step($0)) }, iterations: block.times)
            },
            cooldown: steps.cooldown.map(step))
        // The same run always gets the same id, and a changed one a new id, so an update replaces only what changed.
        let digest = Array(SHA256.hash(data: Data("\(run.id) \(run.day.number) \(run.title) \(steps)".utf8)))
        let id = NSUUID(uuidBytes: digest) as UUID
        return WorkoutPlan(.custom(workout), id: id)
    }

    private static func step(_ part: WatchWorkout.Part) -> WorkoutStep {
        let goal: WorkoutGoal = switch part.goal {
        case let .km(km): .distance(km, .kilometers)
        case let .seconds(seconds): .time(seconds, .seconds)
        }
        var step = WorkoutStep(goal: goal, displayName: part.name)
        let alert: (any WorkoutAlert)? = if let zone = part.zone {
            HeartRateZoneAlert(zone: zone.rawValue)
        } else if let pace = part.pace {
            SpeedRangeAlert.speed(1000 / pace.upperBound ... 1000 / pace.lowerBound, unit: .metersPerSecond, metric: .current)
        } else {
            nil
        }
        if let alert, CustomWorkout.supportsAlert(alert, activity: .running, location: .outdoor) { step.alert = alert }
        return step
    }
}

/// A plain enum of integers that the SDK doesn't mark as sendable.
extension WorkoutScheduler.AuthorizationState: @retroactive @unchecked Sendable {}
