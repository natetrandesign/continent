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
        public static let shelfWidgets = "settings.shelf.widgets"
        public static let weatherPlace = "settings.weather.place"
        public static let temperatureUnit = "settings.weather.unit"
        public static let weatherRefreshMinutes = "settings.weather.refreshMinutes"
        public static let trackedFolders = "settings.trackedFolders"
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

    /// Widgets on the shelf, in order.
    public var shelf: ShelfLayout {
        didSet { defaults.set(shelf.storedNames, forKey: Keys.shelfWidgets) }
    }

    /// Where the weather widget reports for. Nil until the user picks a place.
    public var weatherPlace: WeatherPlace? {
        didSet {
            if let weatherPlace, let data = try? JSONEncoder().encode(weatherPlace) {
                defaults.set(data, forKey: Keys.weatherPlace)
            } else {
                defaults.removeObject(forKey: Keys.weatherPlace)
            }
        }
    }

    public var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Keys.temperatureUnit) }
    }

    public static let weatherRefreshChoices = [15, 30, 60, 180]

    /// How often the weather widget asks for a new forecast.
    public var weatherRefreshMinutes: Int {
        didSet { defaults.set(weatherRefreshMinutes, forKey: Keys.weatherRefreshMinutes) }
    }

    /// Folders whose new files are added to the tray as they arrive.
    public private(set) var trackedFolders: [URL] {
        didSet { defaults.set(trackedFolders.map(\.path), forKey: Keys.trackedFolders) }
    }

    /// Starts tracking a folder. Throws if it isn't an existing folder.
    public func track(_ folder: URL, fileManager: FileManager = .default) throws {
        let standardized = folder.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: standardized.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw TrayError.notAFolder(standardized.lastPathComponent)
        }
        guard !trackedFolders.contains(where: { $0.path == standardized.path }) else { return }
        trackedFolders.append(standardized)
    }

    public func untrack(_ folder: URL) {
        trackedFolders.removeAll { $0.path == folder.standardizedFileURL.path }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hoverDelay = defaults.object(forKey: Keys.hoverDelay) as? Double ?? Self.defaultHoverDelay
        showOnDisplaysWithoutNotch = defaults.object(forKey: Keys.showOnDisplaysWithoutNotch) as? Bool ?? true
        showNowPlaying = defaults.object(forKey: Keys.showNowPlaying) as? Bool ?? true
        showVolume = defaults.object(forKey: Keys.showVolume) as? Bool ?? true
        showBattery = defaults.object(forKey: Keys.showBattery) as? Bool ?? true
        showDownloads = defaults.object(forKey: Keys.showDownloads) as? Bool ?? true
        shelf = (defaults.stringArray(forKey: Keys.shelfWidgets)).map(ShelfLayout.init(storedNames:)) ?? .default
        weatherPlace = defaults.data(forKey: Keys.weatherPlace).flatMap { try? JSONDecoder().decode(WeatherPlace.self, from: $0) }
        temperatureUnit = defaults.string(forKey: Keys.temperatureUnit).flatMap(TemperatureUnit.init(rawValue:)) ?? .localDefault
        weatherRefreshMinutes = defaults.object(forKey: Keys.weatherRefreshMinutes) as? Int ?? 30
        trackedFolders = (defaults.stringArray(forKey: Keys.trackedFolders) ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
