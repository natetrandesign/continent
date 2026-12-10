import Foundation

/// CPU time counters for one core, in scheduler ticks.
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    var busy: UInt64 { user + system + nice }
    var total: UInt64 { busy + idle }
}

/// Page counts from the kernel's VM statistics (`host_statistics64`, `HOST_VM_INFO64`).
public struct MemoryPages: Equatable, Sendable {
    public var free: UInt64
    /// File-backed pages: cached files that can be dropped and read back.
    public var fileBacked: UInt64
    public var purgeable: UInt64
    /// Anonymous pages: memory apps allocated.
    public var anonymous: UInt64
    public var wired: UInt64
    /// Pages holding compressed memory.
    public var compressed: UInt64

    public init(free: UInt64, fileBacked: UInt64, purgeable: UInt64, anonymous: UInt64, wired: UInt64, compressed: UInt64) {
        self.free = free
        self.fileBacked = fileBacked
        self.purgeable = purgeable
        self.anonymous = anonymous
        self.wired = wired
        self.compressed = compressed
    }
}

/// Memory in bytes, split the way Activity Monitor's Memory tab splits it.
public struct MemoryUsage: Equatable, Sendable {
    public var total: UInt64
    /// "Memory Used": everything except free memory and cached files.
    public var used: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cachedFiles: UInt64

    /// Activity Monitor's Memory Used is physical memory minus free pages minus cached files
    /// (file-backed plus purgeable pages). Checked against Activity Monitor on macOS 27: within
    /// 0.1 GB. Summing app, wired and compressed instead comes out about 1 GB low.
    public init(pages: MemoryPages, pageSize: UInt64, total: UInt64) {
        let cached = (pages.fileBacked + pages.purgeable) * pageSize
        let free = pages.free * pageSize
        self.total = total
        self.cachedFiles = cached
        self.used = total > cached + free ? total - cached - free : 0
        self.app = pages.anonymous > pages.purgeable ? (pages.anonymous - pages.purgeable) * pageSize : 0
        self.wired = pages.wired * pageSize
        self.compressed = pages.compressed * pageSize
    }
}

public enum SystemStatsMath {
    /// Share of time all cores were busy between two readings, 0...1.
    /// Returns nil when the readings don't line up (core count changed, counters went back).
    public static func cpuUsage(from old: [CPUTicks], to new: [CPUTicks]) -> Double? {
        guard old.count == new.count, !new.isEmpty else { return nil }
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for (a, b) in zip(old, new) {
            guard b.busy >= a.busy, b.total >= a.total else { return nil }
            busy += b.busy - a.busy
            total += b.total - a.total
        }
        guard total > 0 else { return 0 }
        return Double(busy) / Double(total)
    }

    /// Bytes per second between two cumulative byte counts. Nil if the counter went back
    /// (an interface reset) or no time passed.
    public static func rate(from old: UInt64, to new: UInt64, seconds: TimeInterval) -> Double? {
        guard new >= old, seconds > 0 else { return nil }
        return Double(new - old) / seconds
    }

    /// "1.2 MB/s", "340 KB/s", "0 KB/s".
    public static func formatRate(_ bytesPerSecond: Double) -> String {
        let kb = bytesPerSecond / 1000
        if kb < 1000 { return "\(Int(kb.rounded())) KB/s" }
        return String(format: "%.1f MB/s", kb / 1000)
    }
}

/// The last `capacity` samples, oldest first. Feeds the small graphs.
public struct SampleHistory: Equatable, Sendable {
    public let capacity: Int
    public private(set) var values: [Double] = []

    public init(capacity: Int) {
        precondition(capacity > 0, "SampleHistory needs room for at least one sample")
        self.capacity = capacity
    }

    public mutating func append(_ value: Double) {
        values.append(value)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}
