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
    /// A new song started: its title drops below the camera for a moment.
    case trackChanged
    case volume
    case battery
    case download
    /// Files just added to the tray.
    case trayAdded
    /// An AI plan window running low.
    case usageLow
    /// Murmur couldn't paste a dictation.
    case pasteFailed
    /// AirPods or other headphones connected.
    case headphones
    /// A new message in the Messages app.
    case message
    /// A coding agent is waiting for permission.
    case agentApproval
    /// Coding agents working, waiting or just finished.
    case agentRunning

    /// Seat order beside the camera: lower goes first. Ties go to the newest.
    public var rank: Int {
        switch self {
        case .agentApproval: 1
        case .message: 2
        case .headphones: 3
        case .battery, .volume, .trayAdded, .pasteFailed, .trackChanged: 4
        case .download: 5
        case .agentRunning: 6
        case .nowPlaying: 7
        case .usageLow: 8
        }
    }
}

/// A download still arriving. Several at once are combined into one.
public struct DownloadProgress: Equatable, Sendable {
    public var fileName: String
    public var count: Int
    public var bytesSoFar: Int64
    /// Known only when the browser says how big the file is. Never estimated.
    public var totalBytes: Int64?
    public var bytesPerSecond: Double?

    public init(fileName: String, count: Int, bytesSoFar: Int64, totalBytes: Int64?, bytesPerSecond: Double?) {
        self.fileName = fileName
        self.count = count
        self.bytesSoFar = bytesSoFar
        self.totalBytes = totalBytes
        self.bytesPerSecond = bytesPerSecond
    }

    /// 0...1, or nil when the total isn't known.
    public var fraction: Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(1, max(0, Double(bytesSoFar) / Double(totalBytes)))
    }

    /// Seconds left, only when both the total and the speed are known.
    public var secondsLeft: Double? {
        guard let totalBytes, let bytesPerSecond, bytesPerSecond > 0 else { return nil }
        return max(0, Double(totalBytes - bytesSoFar) / bytesPerSecond)
    }
}

/// Headphones and their battery, as macOS reports them.
public struct HeadphoneBattery: Equatable, Sendable {
    public enum Model: String, Equatable, Sendable {
        case airPods, airPodsPro, airPodsMax, headphones

        public var symbolName: String {
            switch self {
            case .airPods: "airpods"
            case .airPodsPro: "airpodspro"
            case .airPodsMax: "airpodsmax"
            case .headphones: "headphones"
            }
        }
    }

    public var name: String
    public var model: Model
    public var left: Int?
    public var right: Int?
    public var caseLevel: Int?
    /// Single-battery headphones.
    public var main: Int?

    public init(name: String, model: Model, left: Int? = nil, right: Int? = nil, caseLevel: Int? = nil, main: Int? = nil) {
        self.name = name
        self.model = model
        self.left = left
        self.right = right
        self.caseLevel = caseLevel
        self.main = main
    }

    /// The level to show in one number: the single battery, or the lower bud.
    public var summary: Int? {
        if let main { return main }
        return [left, right].compactMap { $0 }.min()
    }
}

/// A message that just arrived.
public struct IncomingMessage: Equatable, Sendable {
    public var chatGUID: String
    /// The contact's name, or their number or email when there's no contact.
    public var sender: String
    /// Nil when message text is hidden in Settings.
    public var preview: String?
    /// Unread messages from this chat since the island last showed it.
    public var count: Int
    public var groupName: String?

    public init(chatGUID: String, sender: String, preview: String?, count: Int, groupName: String? = nil) {
        self.chatGUID = chatGUID
        self.sender = sender
        self.preview = preview
        self.count = count
        self.groupName = groupName
    }

    /// One or two letters for the avatar.
    public var initials: String {
        let words = sender.split(separator: " ").filter { $0.first?.isLetter == true }
        let letters = words.prefix(2).compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "#" : letters.uppercased()
    }
}

/// A coding agent asking to use a tool.
public struct AgentApprovalRequest: Equatable, Sendable, Identifiable {
    public var id: String
    public var sessionID: String
    public var agent: String
    public var project: String
    public var toolName: String
    /// The command, file path or other main argument, in full.
    public var detail: String

    public init(id: String, sessionID: String, agent: String, project: String, toolName: String, detail: String) {
        self.id = id
        self.sessionID = sessionID
        self.agent = agent
        self.project = project
        self.toolName = toolName
        self.detail = detail
    }
}

/// What the closed island shows for running agents.
public struct AgentSummary: Equatable, Sendable {
    public enum State: String, Equatable, Sendable { case working, waiting, finished, failed }
    public var count: Int
    public var state: State
    public var project: String

    public init(count: Int, state: State, project: String) {
        self.count = count
        self.state = state
        self.project = project
    }
}

public enum ActivityContent: Equatable, Sendable {
    case nowPlaying(NowPlayingInfo)
    case trackChanged(NowPlayingInfo)
    case volume(level: Double, muted: Bool)
    case batteryLow(percent: Int)
    case charging(percent: Int)
    case batteryFull
    case downloadProgress(DownloadProgress)
    case download(fileName: String, byteCount: Int64, folderName: String)
    /// `count` files added; `firstName` is the first of them.
    case trayAdded(firstName: String, count: Int)
    case usageLow(provider: AIProvider, leftPercent: Int)
    case pasteFailed(text: String)
    case headphones(HeadphoneBattery)
    case message(IncomingMessage)
    case agentApproval(AgentApprovalRequest)
    case agentRunning(AgentSummary)

    public var kind: ActivityKind {
        switch self {
        case .nowPlaying: .nowPlaying
        case .trackChanged: .trackChanged
        case .volume: .volume
        case .batteryLow, .charging, .batteryFull: .battery
        case .downloadProgress, .download: .download
        case .trayAdded: .trayAdded
        case .usageLow: .usageLow
        case .pasteFailed: .pasteFailed
        case .headphones: .headphones
        case .message: .message
        case .agentApproval: .agentApproval
        case .agentRunning: .agentRunning
        }
    }
}

public struct LiveActivity: Equatable, Sendable, Identifiable {
    public let content: ActivityContent
    public let postedAt: Date
    /// nil means it stays until dismissed (Now Playing). Otherwise it's a short heads-up.
    public internal(set) var expiresAt: Date?

    public var kind: ActivityKind { content.kind }
    public var id: ActivityKind { kind }
    public var isTransient: Bool { expiresAt != nil }
}

/// What the island is showing while closed. One activity per kind; a newer post of the
/// same kind replaces the older one.
///
/// Up to two activities sit beside the camera at once, chosen by `ActivityKind.rank` and
/// then by recency. The rest wait: a lasting activity bumped by a heads-up comes back when
/// the heads-up ends. Hovering the island holds heads-ups so they don't run out while read.
@MainActor
@Observable
public final class ActivityCenter {
    public private(set) var activities: [LiveActivity] = []

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let autoExpire: Bool
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var heldSince: Date?

    public static let maximumSeats = 2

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

    public func content(of kind: ActivityKind) -> ActivityContent? {
        activities.first { $0.kind == kind }?.content
    }

    /// Removes heads-ups whose time is up. Does nothing while held.
    public func expire() {
        guard heldSince == nil else { return }
        let current = now()
        activities.removeAll { activity in
            guard let expiresAt = activity.expiresAt else { return false }
            return expiresAt <= current
        }
        scheduleExpiry()
    }

    /// While held (the pointer is on the island), heads-ups don't count down.
    public func hold(_ held: Bool) {
        if held {
            guard heldSince == nil else { return }
            heldSince = now()
            expiryTask?.cancel()
        } else {
            guard let since = heldSince else { return }
            heldSince = nil
            let paused = now().timeIntervalSince(since)
            for index in activities.indices {
                activities[index].expiresAt = activities[index].expiresAt?.addingTimeInterval(paused)
            }
            scheduleExpiry()
        }
    }

    /// What sits beside the camera, primary first (the left wing).
    public var seats: [LiveActivity] {
        var pool = activities
        // A song's title card stands in for the song itself.
        if pool.contains(where: { $0.kind == .trackChanged }) {
            pool.removeAll { $0.kind == .nowPlaying }
        }
        let ordered = pool.sorted { a, b in
            a.kind.rank != b.kind.rank ? a.kind.rank < b.kind.rank : a.postedAt > b.postedAt
        }
        return Array(ordered.prefix(Self.maximumSeats))
    }

    /// The primary activity, if any.
    public var current: LiveActivity? { seats.first }

    public var nextExpiry: Date? {
        activities.compactMap(\.expiresAt).min()
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        guard autoExpire, heldSince == nil, let next = nextExpiry else { return }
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
    /// Notch-height, with a wing on each side of the camera (Now Playing, a download).
    case wings
    /// Notch-height, with wider wings for a status (a plan window running low).
    case statusWings
    /// Taller card that drops below the camera for a short heads-up.
    case peek
    /// Two activities: one compact capsule in each wing.
    case dual

    public init(_ activity: LiveActivity?) {
        guard let activity else {
            self = .idle
            return
        }
        switch activity.content {
        case .nowPlaying, .downloadProgress, .agentRunning: self = .wings
        case .usageLow: self = .statusWings
        default: self = .peek
        }
    }

    public init(seats: [LiveActivity]) {
        self = seats.count >= 2 ? .dual : CollapsedPresentation(seats.first)
    }
}

public enum IslandMetrics {
    public static let wingWidth: CGFloat = 62
    public static let dualWingWidth: CGFloat = 84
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
        case .dual:
            return CGSize(width: base.width + 2 * dualWingWidth, height: base.height)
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
