import Foundation
import Observation

@MainActor
@Observable
public final class AppSettings {
    public enum Keys {
        public static let hoverDelay = "settings.hoverDelay"
        public static let showOnDisplaysWithoutNotch = "settings.showOnDisplaysWithoutNotch"
        public static let showNowPlaying = "settings.activities.nowPlaying"
        public static let showVolume = "settings.activities.volume"
        public static let showBattery = "settings.activities.battery"
        public static let showDownloads = "settings.activities.downloads"
    }

    public static let defaultHoverDelay: Double = 0.15

    @ObservationIgnored private let defaults: UserDefaults

    /// Seconds the pointer rests on the notch before the island opens.
    public var hoverDelay: Double {
        didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) }
    }

    /// Draw an island on displays that have no camera notch.
    public var showOnDisplaysWithoutNotch: Bool {
        didSet { defaults.set(showOnDisplaysWithoutNotch, forKey: Keys.showOnDisplaysWithoutNotch) }
    }

    /// Music and Spotify in the island.
    public var showNowPlaying: Bool {
        didSet { defaults.set(showNowPlaying, forKey: Keys.showNowPlaying) }
    }

    /// Volume level heads-up.
    public var showVolume: Bool {
        didSet { defaults.set(showVolume, forKey: Keys.showVolume) }
    }

    /// Low battery and charger heads-ups.
    public var showBattery: Bool {
        didSet { defaults.set(showBattery, forKey: Keys.showBattery) }
    }

    /// Finished downloads heads-up.
    public var showDownloads: Bool {
        didSet { defaults.set(showDownloads, forKey: Keys.showDownloads) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hoverDelay = defaults.object(forKey: Keys.hoverDelay) as? Double ?? Self.defaultHoverDelay
        showOnDisplaysWithoutNotch = defaults.object(forKey: Keys.showOnDisplaysWithoutNotch) as? Bool ?? true
        showNowPlaying = defaults.object(forKey: Keys.showNowPlaying) as? Bool ?? true
        showVolume = defaults.object(forKey: Keys.showVolume) as? Bool ?? true
        showBattery = defaults.object(forKey: Keys.showBattery) as? Bool ?? true
        showDownloads = defaults.object(forKey: Keys.showDownloads) as? Bool ?? true
    }
}
