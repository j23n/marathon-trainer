import Foundation
import TrainerCore

/// The part of iCloud's key-value store the app uses, so that demos and tests can bring their own.
protocol CloudStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudStore {}

/// Keeps one backup of the plan in the person's iCloud, which stays there when the app is deleted.
///
/// It's a backup and doesn't keep two iPhones in step: the last one to save wins.
struct CloudBackup {
    let store: any CloudStore
    private static let key = "backup"

    var isEmpty: Bool { store.data(forKey: Self.key) == nil }

    func load() -> Backup? {
        guard let data = store.data(forKey: Self.key) else { return nil }
        if let backup = try? JSONDecoder().decode(Backup.self, from: data) { return backup }
        // The next save replaces it, so what can't be read is kept under another name.
        store.set(data, forKey: "unreadable")
        return nil
    }

    func save(_ backup: Backup) throws {
        store.set(try JSONEncoder().encode(backup), forKey: Self.key)
    }

    /// Calls `news` when iCloud brings something new, such as the first download after the app was installed.
    /// iCloud drops what was saved before that download, so an older backup always gets through.
    func watch(_ news: @escaping @MainActor @Sendable () -> Void) {
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main) { _ in
            Task { @MainActor in news() }
        }
        store.synchronize()
    }
}

#if DEBUG
/// Stands in for iCloud in demos and tests.
final class MemoryCloud: CloudStore {
    private var values: [String: Data] = [:]
    func data(forKey key: String) -> Data? { values[key] }
    func set(_ data: Data?, forKey key: String) { values[key] = data }
    func synchronize() -> Bool { true }
}
#endif
