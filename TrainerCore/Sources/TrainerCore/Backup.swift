import Foundation

/// The copy of a plan and its log that goes to iCloud, to bring the plan back after the app was deleted.
///
/// Apple doesn't allow personal health information there (App Review Guideline 5.1.3), so whatever says how
/// someone's body is doing is taken out, and so is their name. A new field of that kind has to be taken out here too.
public struct Backup: Codable, Hashable, Sendable {
    /// The plan it's a copy of.
    public var plan: UUID
    public var saved: Date
    public private(set) var settings: PlanSettings
    public private(set) var log: TrainingLog

    public init(of plan: UUID, _ settings: PlanSettings, log: TrainingLog, saved: Date) {
        self.plan = plan
        self.saved = saved
        self.settings = settings
        self.log = log
        self.settings.name = ""
        self.settings.injury = .none
        self.log.feelings = [:]
        // They come back from Apple Health, where the log's ids find them.
        self.log.workouts = [:]
    }

    /// The settings to go on with, once the person has told what the backup leaves out.
    public func settings(name: String, injury: Injury) -> PlanSettings {
        var made = settings
        made.name = name
        made.injury = injury
        return made
    }
}
