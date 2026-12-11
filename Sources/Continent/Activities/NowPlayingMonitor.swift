import AppKit
import ContinentCore

enum MediaError: LocalizedError {
    case notRunning(String)
    case script(String)

    var errorDescription: String? {
        switch self {
        case .notRunning(let app): "\(app) isn't open."
        case .script(let message): "Couldn't talk to the music app: \(message)"
        }
    }
}

/// Talks to Music and Spotify through AppleScript. First use triggers macOS's
/// Automation permission prompt for each app.
@MainActor
enum MediaController {
    enum Command {
        case playPause, next, previous

        var verb: String {
            switch self {
            case .playPause: "playpause"
            case .next: "next track"
            case .previous: "previous track"
            }
        }
    }

    static func isRunning(_ source: MediaSource) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleIdentifier).isEmpty
    }

    static func send(_ command: Command, to source: MediaSource) throws {
        // Scripting an app that isn't running would launch it. Don't.
        guard isRunning(source) else { throw MediaError.notRunning(source.displayName) }
        _ = try run("tell application id \"\(source.bundleIdentifier)\" to \(command.verb)")
    }

    /// Seconds into the current track. Both apps report it in seconds.
    static func position(_ source: MediaSource) throws -> TimeInterval {
        guard isRunning(source) else { throw MediaError.notRunning(source.displayName) }
        let result = try run("tell application id \"\(source.bundleIdentifier)\" to return player position")
        guard let number = result.coerce(toDescriptorType: typeIEEE64BitFloatingPoint), number.doubleValue.isFinite else {
            throw MediaError.script("the player position wasn't a number")
        }
        return number.doubleValue
    }

    static func seek(_ source: MediaSource, to seconds: TimeInterval) throws {
        guard isRunning(source) else { throw MediaError.notRunning(source.displayName) }
        _ = try run("tell application id \"\(source.bundleIdentifier)\" to set player position to \(seconds)")
    }

    /// Reads the current track, for when Continent launches mid-song.
    static func currentTrack(_ source: MediaSource) throws -> NowPlayingInfo? {
        guard isRunning(source) else { return nil }
        // Music reports duration in seconds, Spotify in milliseconds.
        let duration = source == .music ? "duration of t" : "(duration of t) / 1000"
        let result = try run("""
            tell application id "\(source.bundleIdentifier)"
                if player state is stopped then return {}
                set t to current track
                return {name of t, artist of t, album of t, (player state as text), \(duration)}
            end tell
            """)
        guard result.numberOfItems >= 5, let title = result.atIndex(1)?.stringValue, !title.isEmpty else {
            return nil
        }
        return NowPlayingInfo(
            title: title,
            artist: result.atIndex(2)?.stringValue ?? "",
            album: result.atIndex(3)?.stringValue ?? "",
            isPlaying: result.atIndex(4)?.stringValue?.lowercased() == "playing",
            duration: result.atIndex(5)?.doubleValue,
            source: source
        )
    }

    /// Album art for the current track, or nil when the track has none.
    static func artwork(for source: MediaSource) async throws -> Data? {
        guard isRunning(source) else { return nil }
        switch source {
        case .music:
            let result = try run("""
                tell application id "com.apple.Music"
                    if (count of artworks of current track) is 0 then return ""
                    return raw data of artwork 1 of current track
                end tell
                """)
            let data = result.data
            return data.isEmpty || result.stringValue == "" ? nil : data
        case .spotify:
            let result = try run("tell application id \"com.spotify.client\" to return artwork url of current track")
            guard let text = result.stringValue, let url = URL(string: text), url.scheme == "https" else {
                return nil
            }
            let (data, _) = try await URLSession.shared.data(from: url)
            return data
        }
    }

    private static func run(_ source: String) throws -> NSAppleEventDescriptor {
        guard let script = NSAppleScript(source: source) else {
            throw MediaError.script("the script didn't compile")
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
            throw MediaError.script(message)
        }
        return result
    }
}

/// Follows Music and Spotify through the distributed notifications they post on every
/// track and play-state change. No polling.
@MainActor
final class NowPlayingMonitor {
    private let store: NowPlayingStore
    private let activities: ActivityCenter
    private let reportError: (String) -> Void
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var artworkTask: Task<Void, Never>?

    private static let notificationNames: [MediaSource: String] = [
        .music: "com.apple.Music.playerInfo",
        .spotify: "com.spotify.client.PlaybackStateChanged",
    ]

    var isRunning: Bool { !observers.isEmpty }

    init(store: NowPlayingStore, activities: ActivityCenter, reportError: @escaping (String) -> Void) {
        self.store = store
        self.activities = activities
        self.reportError = reportError
    }

    func start() {
        guard !isRunning else { return }
        let distributed = DistributedNotificationCenter.default()
        for (source, name) in Self.notificationNames {
            let token = distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let userInfo = note.userInfo
                MainActor.assumeIsolated { self?.received(userInfo, from: source) }
            }
            observers.append((distributed, token))
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let token = workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            MainActor.assumeIsolated { self?.appQuit(bundleID) }
        }
        observers.append((workspace, token))
        loadCurrentTrack()
    }

    func stop() {
        observers.forEach { center, token in center.removeObserver(token) }
        observers.removeAll()
        artworkTask?.cancel()
        store.current = nil
        activities.dismiss(.nowPlaying)
    }

    private func received(_ userInfo: [AnyHashable: Any]?, from source: MediaSource) {
        let info = userInfo.flatMap { NowPlayingInfo.parse($0, source: source) }
        // A stop from one app shouldn't clear a song playing in the other.
        if info == nil, let current = store.current, current.source != source { return }
        // A pause in one app shouldn't replace a song playing in the other.
        if let info, !info.isPlaying, let current = store.current, current.isPlaying, current.source != source {
            return
        }
        update(info)
    }

    private func appQuit(_ bundleID: String?) {
        guard let current = store.current, current.source.bundleIdentifier == bundleID else { return }
        update(nil)
    }

    private func update(_ incoming: NowPlayingInfo?) {
        guard var info = incoming else {
            artworkTask?.cancel()
            store.current = nil
            activities.dismiss(.nowPlaying)
            return
        }
        if let previous = store.current, previous.isSameTrack(as: info) {
            info.artwork = previous.artwork
        } else {
            // A new song while one was already showing: drop its title below the camera.
            if store.current != nil && info.isPlaying {
                activities.post(.trackChanged(info), duration: Self.titleCardDuration)
            }
            loadArtwork(for: info)
        }
        store.current = info
        publish(info)
    }

    static let titleCardDuration: TimeInterval = 3
    /// A paused song keeps its art beside the camera this long, then steps aside.
    static let pausedLinger: TimeInterval = 10

    private func publish(_ info: NowPlayingInfo) {
        if info.isPlaying {
            activities.post(.nowPlaying(info))
        } else {
            activities.post(.nowPlaying(info), duration: Self.pausedLinger)
        }
    }

    private func loadArtwork(for info: NowPlayingInfo) {
        artworkTask?.cancel()
        artworkTask = Task { @MainActor [weak self] in
            let data: Data?
            do {
                data = try await MediaController.artwork(for: info.source)
            } catch {
                // Missing art is cosmetic: log it, keep the song showing.
                NSLog("Continent: album art unavailable for \(info.title): \(error.localizedDescription)")
                return
            }
            guard !Task.isCancelled, let self, var current = self.store.current, current.isSameTrack(as: info) else {
                return
            }
            current.artwork = data
            self.store.current = current
            self.publish(current)
            if case .trackChanged(let shown) = self.activities.content(of: .trackChanged), shown.isSameTrack(as: current) {
                self.activities.post(.trackChanged(current), duration: 2)
            }
        }
    }

    private func loadCurrentTrack() {
        for source in MediaSource.allCases {
            do {
                guard let info = try MediaController.currentTrack(source) else { continue }
                if store.current == nil || info.isPlaying { update(info) }
            } catch {
                reportError(error.localizedDescription)
            }
        }
    }
}
