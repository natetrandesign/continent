import Foundation

// MARK: Battery

public struct BatteryReading: Equatable, Sendable {
    public var percent: Int
    public var onBattery: Bool

    public init(percent: Int, onBattery: Bool) {
        self.percent = percent
        self.onBattery = onBattery
    }
}

public enum BatteryAlert: Equatable, Sendable {
    case low(percent: Int)
    case pluggedIn(percent: Int)
}

/// Decides when to show a battery heads-up: once each time the charge drops past
/// 20, 10 and 5 percent on battery, and once when the charger is connected.
public struct BatteryAlertPolicy: Sendable {
    public static let thresholds = [20, 10, 5]

    private var last: BatteryReading?
    private var lowestAlerted: Int?

    public init() {}

    public mutating func evaluate(_ reading: BatteryReading) -> BatteryAlert? {
        defer { last = reading }

        guard reading.onBattery else {
            lowestAlerted = nil
            if last?.onBattery == true { return .pluggedIn(percent: reading.percent) }
            return nil
        }

        // The lowest threshold the charge is at or below.
        guard let crossed = Self.thresholds.filter({ reading.percent <= $0 }).min() else { return nil }
        if let lowestAlerted, crossed >= lowestAlerted { return nil }
        lowestAlerted = crossed
        return .low(percent: reading.percent)
    }
}

// MARK: Downloads

public struct DirectoryEntry: Hashable, Sendable {
    public var name: String
    public var byteCount: Int64
    public var isDirectory: Bool

    public init(name: String, byteCount: Int64, isDirectory: Bool) {
        self.name = name
        self.byteCount = byteCount
        self.isDirectory = isDirectory
    }
}

/// Spots files that finished arriving in a folder. Browsers write to a partial file
/// (".crdownload", ".download", ".part") and rename it when done, so the finished
/// file shows up as a new name.
public struct DownloadDetector: Sendable {
    public static let partialExtensions: Set<String> = [
        "crdownload", "download", "part", "partial", "opdownload", "tmp",
    ]

    private var known: Set<String>

    public init(existing: [DirectoryEntry]) {
        known = Set(existing.map(\.name))
    }

    /// Returns entries that are new since the last call and look finished.
    public mutating func update(_ entries: [DirectoryEntry]) -> [DirectoryEntry] {
        let arrived = entries.filter { entry in
            !known.contains(entry.name) && !entry.name.hasPrefix(".") && !Self.isPartial(entry.name)
        }
        known = Set(entries.map(\.name))
        return arrived
    }

    public static func isPartial(_ name: String) -> Bool {
        partialExtensions.contains((name as NSString).pathExtension.lowercased())
    }
}
