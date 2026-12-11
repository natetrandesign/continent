import Foundation
import ContinentCore
import Observation

/// Watches the folders chosen in Settings and adds files that arrive in them to the tray.
@MainActor
final class TrackedFolders {
    private let settings: AppSettings
    private let store: TrayStore
    private let reportError: (String) -> Void
    private var watchers: [String: FolderWatcher] = [:]

    init(settings: AppSettings, store: TrayStore, reportError: @escaping (String) -> Void) {
        self.settings = settings
        self.store = store
        self.reportError = reportError
    }

    /// Starts watching and follows changes to the list from then on.
    func start() {
        withObservationTracking {
            apply(settings.trackedFolders)
        } onChange: { [weak self] in
            // Fires before the change lands; pick it up on the next turn.
            DispatchQueue.main.async { self?.start() }
        }
    }

    private func apply(_ folders: [URL]) {
        let wanted = Set(folders.map(\.path))
        for (path, watcher) in watchers where !wanted.contains(path) {
            watcher.stop()
            watchers[path] = nil
        }
        for folder in folders where watchers[folder.path] == nil {
            let watcher = FolderWatcher(
                folder: folder,
                onArrival: { [weak self] arrived in self?.add(arrived, from: folder) },
                reportError: reportError
            )
            watcher.start()
            watchers[folder.path] = watcher
        }
    }

    /// Files and packages (apps, bundles) go in. New plain folders don't: making one in
    /// Finder would otherwise put "untitled folder" in the tray.
    private func add(_ arrived: [DirectoryEntry], from folder: URL) {
        let urls = arrived.compactMap { entry -> URL? in
            let url = folder.appendingPathComponent(entry.name)
            guard entry.isDirectory else { return url }
            let isPackage = (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            return isPackage ? url : nil
        }
        guard !urls.isEmpty else { return }
        for error in store.add(urls) {
            // Gone again before the scan finished (a temporary file): nothing to report.
            if case .missing = error { continue }
            reportError(error.localizedDescription)
        }
    }
}
