import Foundation

/// Files Continent itself just wrote (promised files from Photos and Mail, copies into
/// pinned folders). The Downloads watcher skips them, so saving a dropped photo doesn't
/// also announce it as a finished download.
///
/// Safe to use from any thread: promised files are moved in on a background queue.
public final class SavedByContinent: @unchecked Sendable {
    public static let shared = SavedByContinent()

    private let lock = NSLock()
    private var paths: [String: Date] = [:]
    private let window: TimeInterval
    private let now: @Sendable () -> Date

    public init(window: TimeInterval = 30, now: @escaping @Sendable () -> Date = Date.init) {
        self.window = window
        self.now = now
    }

    public func note(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        paths[url.standardizedFileURL.path] = now()
    }

    /// True if Continent wrote this file in the last `window` seconds. Each note answers once.
    public func consume(_ url: URL) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let cutoff = now().addingTimeInterval(-window)
        paths = paths.filter { $0.value >= cutoff }
        return paths.removeValue(forKey: url.standardizedFileURL.path) != nil
    }
}
