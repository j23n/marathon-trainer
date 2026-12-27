import Foundation
import TrainerCore

/// Keeps the plan's settings and log in one file on the iPhone.
nonisolated struct Storage: Sendable {
    struct Contents: Codable, Sendable {
        var version = 1
        /// Tells this plan's backup in iCloud from another plan's. Files from before there were backups have none.
        var plan: UUID?
        var settings: PlanSettings
        var log: TrainingLog
    }

    let folder: URL
    private var file: URL { folder.appending(path: "trainer.json") }

    static func standard() -> Storage { Storage(folder: URL.applicationSupportDirectory.appending(path: "Trainer")) }

    func load() -> Contents? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        if let contents = try? JSONDecoder().decode(Contents.self, from: data) { return contents }
        // What can't be read is set aside, never overwritten.
        setAside("unreadable")
        return nil
    }

    func save(_ contents: Contents) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(contents).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Keeps an old plan's file under another name.
    func setAside(_ name: String) {
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))
        try? FileManager.default.moveItem(at: file, to: folder.appending(path: "\(name)-\(stamp).json"))
    }
}
