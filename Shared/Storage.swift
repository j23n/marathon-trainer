import Foundation
import TrainerCore

/// Keeps the plan's settings and log in one file on the iPhone. The widgets read a second copy, in a folder they share with the app.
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

    /// Where the copy for the widgets goes. `nil` without the app group's entitlement, as in unsigned builds.
    static func forWidgets() -> Storage? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        // The widgets' own id is the app's with an ending.
        let app = id.hasSuffix(".widgets") ? String(id.dropLast(8)) : id
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group." + app).map { Storage(folder: $0) }
    }

    /// Reads the file and changes nothing, whatever is in it.
    func peek() -> Contents? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Contents.self, from: $0) }
    }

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
