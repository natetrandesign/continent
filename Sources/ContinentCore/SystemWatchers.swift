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
    case full
}

/// Decides when to show a battery heads-up: once each time the charge drops past
/// 20, 10 and 5 percent on battery, once when the charger is connected, and once when
/// it reaches 100% on the charger. "Full" can show again only after the charge drops
/// to 95% or below, so a battery hovering at 99-100% doesn't keep firing.
public struct BatteryAlertPolicy: Sendable {
    public static let thresholds = [20, 10, 5]
    public static let fullResetPercent = 95

    private var last: BatteryReading?
    private var lowestAlerted: Int?
    private var fullAlerted = false

    public init() {}

    public mutating func evaluate(_ reading: BatteryReading) -> BatteryAlert? {
        defer { last = reading }

        if reading.percent <= Self.fullResetPercent { fullAlerted = false }

        guard reading.onBattery else {
            lowestAlerted = nil
            if last?.onBattery == true {
                // Plugging in already full says so once, as the charging card.
                if reading.percent >= 100 { fullAlerted = true }
                return .pluggedIn(percent: reading.percent)
            }
            // The first reading after launch only records where things stand.
            if last == nil {
                if reading.percent >= 100 { fullAlerted = true }
                return nil
            }
            if reading.percent >= 100 && !fullAlerted {
                fullAlerted = true
                return .full
            }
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
    /// Finished-looking names whose partial file is still there. Firefox makes the final
    /// file empty first and fills it in when the ".part" file goes away.
    private var waiting: Set<String> = []

    public init(existing: [DirectoryEntry]) {
        known = Set(existing.map(\.name))
    }

    /// Returns entries that are new since the last call and look finished.
    public mutating func update(_ entries: [DirectoryEntry]) -> [DirectoryEntry] {
        let names = Set(entries.map(\.name))
        var arrived: [DirectoryEntry] = []
        for entry in entries where !entry.name.hasPrefix(".") && !Self.isPartial(entry.name) {
            let isNew = !known.contains(entry.name) || waiting.contains(entry.name)
            guard isNew else { continue }
            if Self.partialExtensions.contains(where: { names.contains(entry.name + "." + $0) }) {
                waiting.insert(entry.name)
            } else {
                waiting.remove(entry.name)
                arrived.append(entry)
            }
        }
        waiting.formIntersection(names)
        known = names
        return arrived
    }

    public static func isPartial(_ name: String) -> Bool {
        partialExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// "report.pdf.crdownload" -> "report.pdf". Other names are returned as they are.
    public static func finalName(ofPartial name: String) -> String {
        isPartial(name) ? (name as NSString).deletingPathExtension : name
    }
}

/// One partial download file, as last measured.
public struct PartialSample: Equatable, Sendable {
    public var name: String
    public var bytesSoFar: Int64
    /// From the browser, when it records one (Safari's ".download" bundles). Nil otherwise.
    public var totalBytes: Int64?

    public init(name: String, bytesSoFar: Int64, totalBytes: Int64?) {
        self.name = name
        self.bytesSoFar = bytesSoFar
        self.totalBytes = totalBytes
    }
}

/// Turns repeated measurements of partial download files into one combined progress,
/// with a speed smoothed over the last few seconds.
public struct DownloadProgressTracker: Sendable {
    private var last: [String: (bytes: Int64, at: Date)] = [:]
    private var speeds: [String: Double] = [:]
    /// How much each new speed reading counts against the running average.
    static let smoothing = 0.4

    public init() {}

    /// Nil when nothing is downloading.
    public mutating func update(_ samples: [PartialSample], at now: Date) -> DownloadProgress? {
        let names = Set(samples.map(\.name))
        last = last.filter { names.contains($0.key) }
        speeds = speeds.filter { names.contains($0.key) }
        guard !samples.isEmpty else { return nil }

        for sample in samples {
            if let previous = last[sample.name] {
                let seconds = now.timeIntervalSince(previous.at)
                if seconds > 0.2 {
                    let speed = max(0, Double(sample.bytesSoFar - previous.bytes) / seconds)
                    speeds[sample.name] = speeds[sample.name].map { $0 + Self.smoothing * (speed - $0) } ?? speed
                    last[sample.name] = (sample.bytesSoFar, now)
                }
            } else {
                last[sample.name] = (sample.bytesSoFar, now)
            }
        }

        let totals = samples.map(\.totalBytes)
        let allTotalsKnown = totals.allSatisfy { $0 != nil }
        let knownSpeeds = samples.compactMap { speeds[$0.name] }
        let newest = samples.max { $0.bytesSoFar < $1.bytesSoFar } ?? samples[0]
        return DownloadProgress(
            fileName: DownloadDetector.finalName(ofPartial: newest.name),
            count: samples.count,
            bytesSoFar: samples.reduce(0) { $0 + $1.bytesSoFar },
            totalBytes: allTotalsKnown ? totals.reduce(0) { $0 + ($1 ?? 0) } : nil,
            bytesPerSecond: knownSpeeds.count == samples.count ? knownSpeeds.reduce(0, +) : nil,
            partialName: newest.name
        )
    }
}
