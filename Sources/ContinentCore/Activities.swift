import CoreGraphics
import Foundation
import Observation

public enum MediaSource: String, Sendable, CaseIterable {
    case music
    case spotify

    public var bundleIdentifier: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }

    public var displayName: String {
        switch self {
        case .music: "Music"
        case .spotify: "Spotify"
        }
    }
}

public struct NowPlayingInfo: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var isPlaying: Bool
    public var duration: TimeInterval?
    public var source: MediaSource
    public var artwork: Data?

    public init(
        title: String,
        artist: String,
        album: String,
        isPlaying: Bool,
        duration: TimeInterval?,
        source: MediaSource,
        artwork: Data? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.duration = duration
        self.source = source
        self.artwork = artwork
    }

    /// Same track, ignoring play state and artwork.
    public func isSameTrack(as other: NowPlayingInfo) -> Bool {
        title == other.title && artist == other.artist && album == other.album && source == other.source
    }

    /// Parses the userInfo of Music's `com.apple.Music.playerInfo` or Spotify's
    /// `com.spotify.client.PlaybackStateChanged` distributed notification.
    /// Returns nil when playback stopped or the payload has no track.
    public static func parse(_ userInfo: [AnyHashable: Any], source: MediaSource) -> NowPlayingInfo? {
        let state = (userInfo["Player State"] as? String)?.lowercased() ?? ""
        guard state == "playing" || state == "paused" else { return nil }
        guard let title = userInfo["Name"] as? String, !title.isEmpty else { return nil }

        // Music reports "Total Time", Spotify reports "Duration"; both in milliseconds.
        let milliseconds = (userInfo["Total Time"] as? NSNumber) ?? (userInfo["Duration"] as? NSNumber)
        return NowPlayingInfo(
            title: title,
            artist: userInfo["Artist"] as? String ?? "",
            album: userInfo["Album"] as? String ?? "",
            isPlaying: state == "playing",
            duration: milliseconds.map { $0.doubleValue / 1000 },
            source: source
        )
    }
}

/// The track shown in the open island's player card. Kept while paused.
@MainActor
@Observable
public final class NowPlayingStore {
    public var current: NowPlayingInfo?

    public init() {}
}

public enum ActivityKind: String, Sendable, CaseIterable {
    case nowPlaying
    case volume
    case battery
    case download
    /// Files just added to the tray.
    case trayAdded
    /// An AI plan window running low.
    case usageLow
    /// Murmur couldn't paste a dictation.
    case pasteFailed
}

public enum ActivityContent: Equatable, Sendable {
    case nowPlaying(NowPlayingInfo)
    case volume(level: Double, muted: Bool)
    case batteryLow(percent: Int)
    case charging(percent: Int)
    case download(fileName: String, byteCount: Int64, folderName: String)
    /// `count` files added; `firstName` is the first of them.
    case trayAdded(firstName: String, count: Int)
    case usageLow(provider: AIProvider, leftPercent: Int)
    case pasteFailed(text: String)

    public var kind: ActivityKind {
        switch self {
        case .nowPlaying: .nowPlaying
        case .volume: .volume
        case .batteryLow, .charging: .battery
        case .download: .download
        case .trayAdded: .trayAdded
        case .usageLow: .usageLow
        case .pasteFailed: .pasteFailed
        }
    }
}

public struct LiveActivity: Equatable, Sendable, Identifiable {
    public let content: ActivityContent
    public let postedAt: Date
    /// nil means it stays until dismissed (Now Playing). Otherwise it's a short heads-up.
    public let expiresAt: Date?

    public var kind: ActivityKind { content.kind }
    public var id: ActivityKind { kind }
    public var isTransient: Bool { expiresAt != nil }
}

/// What the island is showing while closed. One activity per kind; a newer post of the
/// same kind replaces the older one.
///
/// Display rule: the newest short heads-up (volume, battery, download) wins while it lasts,
/// then the island falls back to the lasting activity (Now Playing).
@MainActor
@Observable
public final class ActivityCenter {
    public private(set) var activities: [LiveActivity] = []

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let autoExpire: Bool
    @ObservationIgnored private var expiryTask: Task<Void, Never>?

    /// Music keeps the notch while it plays; a low plan window shows when nothing is playing.
    public static let lastingPriority: [ActivityKind] = [.nowPlaying, .usageLow]

    public init(now: @escaping () -> Date = { Date() }, autoExpire: Bool = true) {
        self.now = now
        self.autoExpire = autoExpire
    }

    /// Posts an activity. `duration` nil keeps it until `dismiss`.
    public func post(_ content: ActivityContent, duration: TimeInterval? = nil) {
        let posted = now()
        let activity = LiveActivity(
            content: content,
            postedAt: posted,
            expiresAt: duration.map { posted.addingTimeInterval($0) }
        )
        activities.removeAll { $0.kind == content.kind }
        activities.append(activity)
        scheduleExpiry()
    }

    public func dismiss(_ kind: ActivityKind) {
        activities.removeAll { $0.kind == kind }
        scheduleExpiry()
    }

    /// Removes heads-ups whose time is up.
    public func expire() {
        let current = now()
        activities.removeAll { activity in
            guard let expiresAt = activity.expiresAt else { return false }
            return expiresAt <= current
        }
        scheduleExpiry()
    }

    /// The activity the closed island should show, if any.
    public var current: LiveActivity? {
        if let headsUp = activities.filter(\.isTransient).max(by: { $0.postedAt < $1.postedAt }) {
            return headsUp
        }
        for kind in Self.lastingPriority {
            if let lasting = activities.first(where: { $0.kind == kind && !$0.isTransient }) {
                return lasting
            }
        }
        return nil
    }

    public var nextExpiry: Date? {
        activities.compactMap(\.expiresAt).min()
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        guard autoExpire, let next = nextExpiry else { return }
        let delay = max(0, next.timeIntervalSince(now()))
        expiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.expire()
        }
    }
}

/// How the closed island is drawn for an activity.
public enum CollapsedPresentation: Equatable, Sendable {
    /// Just the notch (or pill).
    case idle
    /// Notch-height, with a wing on each side of the camera (Now Playing).
    case wings
    /// Notch-height, with wider wings for a status (a plan window running low).
    case statusWings
    /// Taller card that drops below the camera for a short heads-up.
    case peek

    public init(_ activity: LiveActivity?) {
        switch activity?.kind {
        case nil: self = .idle
        case .nowPlaying: self = .wings
        case .usageLow: self = .statusWings
        case .volume, .battery, .download, .trayAdded, .pasteFailed: self = .peek
        }
    }
}

public enum IslandMetrics {
    public static let wingWidth: CGFloat = 62
    public static let statusWingWidth: CGFloat = 104
    public static let peekRowHeight: CGFloat = 46
    public static let peekMinimumWidth: CGFloat = 340

    public static func collapsedSize(for layout: IslandLayout, presentation: CollapsedPresentation) -> CGSize {
        let base = layout.collapsedRect.size
        switch presentation {
        case .idle:
            return base
        case .wings:
            return CGSize(width: base.width + 2 * wingWidth, height: base.height)
        case .statusWings:
            return CGSize(width: base.width + 2 * statusWingWidth, height: base.height)
        case .peek:
            return CGSize(
                width: max(peekMinimumWidth, base.width + 2 * wingWidth),
                height: base.height + peekRowHeight
            )
        }
    }

    /// The visible closed island in global coordinates: centered on the notch, hanging from the top.
    public static func collapsedRect(for layout: IslandLayout, presentation: CollapsedPresentation) -> CGRect {
        let size = collapsedSize(for: layout, presentation: presentation)
        return CGRect(
            x: layout.collapsedRect.midX - size.width / 2,
            y: layout.collapsedRect.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
