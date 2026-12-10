import Foundation
import Observation

/// A file held in the tray. The tray stores a reference to the file, never a copy.
public struct TrayItem: Identifiable, Hashable, Sendable {
    public let url: URL
    public var id: String { url.path }

    public init(url: URL) {
        self.url = url
    }
}

public enum TrayError: LocalizedError, Equatable, Sendable {
    case notAFile(String)
    case missing(String)
    case notAFolder(String)

    public var errorDescription: String? {
        switch self {
        case .notAFile(let name): "\(name) isn't a file on this Mac."
        case .missing(let name): "\(name) no longer exists."
        case .notAFolder(let name): "\(name) isn't a folder, so it can't be pinned."
        }
    }
}

/// The tray's contents and pinned folders, saved to UserDefaults.
@MainActor
@Observable
public final class TrayStore {
    public private(set) var items: [TrayItem] = []
    public private(set) var pinnedFolders: [URL] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fileManager: FileManager

    public enum Keys {
        public static let items = "tray.items"
        public static let pinnedFolders = "tray.pinnedFolders"
    }

    public init(defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        self.defaults = defaults
        self.fileManager = fileManager
        let itemPaths = defaults.stringArray(forKey: Keys.items) ?? []
        let folderPaths = defaults.stringArray(forKey: Keys.pinnedFolders) ?? []
        items = itemPaths.map { TrayItem(url: URL(fileURLWithPath: $0)) }
        pinnedFolders = folderPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Adds files to the front of the tray. Files already in the tray are skipped.
    /// Returns one error per URL that couldn't be added.
    @discardableResult
    public func add(_ urls: [URL]) -> [TrayError] {
        var errors: [TrayError] = []
        var added: [TrayItem] = []
        var known = Set(items.map(\.id))

        for url in urls {
            guard url.isFileURL else {
                errors.append(.notAFile(url.absoluteString))
                continue
            }
            let standardized = url.standardizedFileURL
            guard fileManager.fileExists(atPath: standardized.path) else {
                errors.append(.missing(standardized.lastPathComponent))
                continue
            }
            let item = TrayItem(url: standardized)
            guard !known.contains(item.id) else { continue }
            known.insert(item.id)
            added.append(item)
        }

        if !added.isEmpty {
            items.insert(contentsOf: added, at: 0)
            save()
        }
        return errors
    }

    public func remove(_ item: TrayItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    public func clear() {
        items.removeAll()
        save()
    }

    /// Pins a folder so it stays in the tray. Throws if the URL isn't an existing folder.
    public func pin(_ url: URL) throws {
        let standardized = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw TrayError.notAFolder(standardized.lastPathComponent)
        }
        guard !pinnedFolders.contains(where: { $0.path == standardized.path }) else { return }
        pinnedFolders.append(standardized)
        save()
    }

    public func unpin(_ url: URL) {
        pinnedFolders.removeAll { $0.path == url.standardizedFileURL.path }
        save()
    }

    public func isPinned(_ url: URL) -> Bool {
        pinnedFolders.contains { $0.path == url.standardizedFileURL.path }
    }

    /// Drops tray items and pinned folders whose files were deleted or moved.
    /// Returns the names that were dropped.
    @discardableResult
    ///
    /// Anything on an external disk that isn't connected stays: it comes back when the disk
    /// is plugged in again. Only things missing from a connected disk are dropped.
    public func pruneMissing() -> [String] {
        let missingItems = items.filter { isGone($0.url) }
        let missingFolders = pinnedFolders.filter { isGone($0) }
        guard !missingItems.isEmpty || !missingFolders.isEmpty else { return [] }
        items.removeAll { item in missingItems.contains(item) }
        pinnedFolders.removeAll { folder in missingFolders.contains(folder) }
        save()
        return missingItems.map(\.url.lastPathComponent) + missingFolders.map(\.lastPathComponent)
    }

    /// True when the file is unreachable only because its disk isn't connected.
    public func isOnDisconnectedVolume(_ url: URL) -> Bool {
        guard let root = Self.volumeRoot(of: url) else { return false }
        return !fileManager.fileExists(atPath: root.path)
    }

    /// `/Volumes/<name>` for a path on another disk, nil for the startup disk.
    static func volumeRoot(of url: URL) -> URL? {
        let parts = url.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[0] == "/", parts[1] == "Volumes" else { return nil }
        return URL(fileURLWithPath: "/Volumes", isDirectory: true)
            .appendingPathComponent(parts[2], isDirectory: true)
    }

    private func isGone(_ url: URL) -> Bool {
        !fileManager.fileExists(atPath: url.path) && !isOnDisconnectedVolume(url)
    }

    private func save() {
        defaults.set(items.map(\.url.path), forKey: Keys.items)
        defaults.set(pinnedFolders.map(\.path), forKey: Keys.pinnedFolders)
    }
}
