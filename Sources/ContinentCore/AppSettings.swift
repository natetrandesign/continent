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
        public static let showHeadphones = "settings.activities.headphones"
        public static let showAgents = "settings.agents.enabled"
        public static let accentHex = "settings.accent"
        public static let notesFolder = "settings.notes.folder"
        public static let weatherCache = "settings.weather.cache"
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

    /// A heads-up with the battery when AirPods or other headphones connect.
    public var showHeadphones: Bool {
        didSet { defaults.set(showHeadphones, forKey: Keys.showHeadphones) }
    }

    /// The color every live activity uses for progress and charging, as "#RRGGBB".
    public var accentHex: String {
        didSet { defaults.set(accentHex, forKey: Keys.accentHex) }
    }

    /// Claude Code sessions in the island (needs the hooks installed from Settings).
    public var showAgents: Bool {
        didSet { defaults.set(showAgents, forKey: Keys.showAgents) }
    }

    /// Where notes are kept as Markdown files.
    public var notesFolder: URL {
        didSet { defaults.set(notesFolder.path, forKey: Keys.notesFolder) }
    }

    /// The last forecast, shown dimmed when a refresh fails.
    public var weatherCache: WeatherReport? {
        get { defaults.data(forKey: Keys.weatherCache).flatMap { try? JSONDecoder().decode(WeatherReport.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.weatherCache)
            } else {
                defaults.removeObject(forKey: Keys.weatherCache)
            }
        }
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
        showHeadphones = defaults.object(forKey: Keys.showHeadphones) as? Bool ?? true
        showAgents = defaults.object(forKey: Keys.showAgents) as? Bool ?? true
        accentHex = defaults.string(forKey: Keys.accentHex).flatMap(AccentColor.normalized) ?? AccentColor.presets[0].hex
        notesFolder = defaults.string(forKey: Keys.notesFolder).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? NotesStore.defaultFolder
        trackedFolders = (defaults.stringArray(forKey: Keys.trackedFolders) ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}

/// The accent presets and hex parsing for the accent color setting.
public enum AccentColor {
    public struct Preset: Equatable, Sendable {
        public let name: String
        public let hex: String
    }

    public static let presets: [Preset] = [
        Preset(name: "Blue", hex: "#0A84FF"),
        Preset(name: "Gold", hex: "#E6C76E"),
        Preset(name: "Green", hex: "#30D158"),
        Preset(name: "Orange", hex: "#FF9F0A"),
        Preset(name: "Pink", hex: "#FF375F"),
        Preset(name: "Purple", hex: "#BF5AF2"),
    ]

    /// "#RRGGBB" in capitals for a valid 6-digit hex (with or without "#"), otherwise nil.
    public static func normalized(_ text: String) -> String? {
        var hex = text.trimmingCharacters(in: .whitespaces).uppercased()
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + hex
    }

    /// Red, green and blue from 0 to 1, for a hex that `normalized` accepts.
    public static func components(_ hex: String) -> (red: Double, green: Double, blue: Double)? {
        guard let clean = normalized(hex), let value = UInt32(clean.dropFirst(), radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }
}
