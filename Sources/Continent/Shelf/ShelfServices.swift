import AppKit
import ContinentCore
import Darwin
import EventKit
import IOKit.pwr_mgt
import Observation

/// A repeating main-thread timer that can be started and stopped.
@MainActor
final class Ticker {
    private var timer: Timer?
    private let interval: TimeInterval
    private let tick: @MainActor () -> Void

    init(every interval: TimeInterval, _ tick: @escaping @MainActor () -> Void) {
        self.interval = interval
        self.tick = tick
    }

    var isRunning: Bool { timer != nil }

    func start(fireNow: Bool = true) {
        guard timer == nil else { return }
        if fireNow { tick() }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - Clipboard

/// Watches the clipboard for copied text while the Clipboard widget is on the shelf.
/// History stays in memory: it's gone when Continent quits.
@MainActor
@Observable
final class ClipboardWatcher {
    private(set) var history = ClipboardHistory()
    @ObservationIgnored private var lastChangeCount = NSPasteboard.general.changeCount
    @ObservationIgnored private lazy var ticker = Ticker(every: 0.5) { [weak self] in self?.check() }

    func setActive(_ active: Bool) {
        if active {
            lastChangeCount = NSPasteboard.general.changeCount
            ticker.start(fireNow: false)
        } else {
            ticker.stop()
            history.clear()
        }
    }

    private func check() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        let types = pasteboard.types?.map(\.rawValue) ?? []
        guard ClipboardHistory.shouldRecord(types: types), let text = pasteboard.string(forType: .string) else { return }
        history.record(text, at: .now)
    }

    /// Puts an entry back on the clipboard; it moves to the top of the history.
    func copy(_ entry: ClipboardEntry) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(entry.text, forType: .string)
        history.record(entry.text, at: .now)
        lastChangeCount = pasteboard.changeCount
    }

    func remove(_ entry: ClipboardEntry) { history.remove(entry.id) }
    func clear() { history.clear() }
}

// MARK: - System stats

@MainActor
@Observable
final class SystemStatsMonitor {
    struct Reading: Equatable {
        var cpu: Double = 0
        var memory: MemoryUsage?
        var diskFree: Int64 = 0
        var diskTotal: Int64 = 0
        var download: Double = 0
        var upload: Double = 0
    }

    private(set) var reading = Reading()
    private(set) var cpuHistory = SampleHistory(capacity: 30)
    private(set) var downloadHistory = SampleHistory(capacity: 30)
    private(set) var errorMessage: String?

    @ObservationIgnored private var lastTicks: [CPUTicks]?
    @ObservationIgnored private var lastBytes: (received: UInt64, sent: UInt64, at: Date)?
    @ObservationIgnored private lazy var ticker = Ticker(every: 2) { [weak self] in self?.sample() }

    func setActive(_ active: Bool) {
        if active {
            ticker.start()
        } else {
            ticker.stop()
            lastTicks = nil
            lastBytes = nil
        }
    }

    private func sample() {
        do {
            let ticks = try Self.cpuTicks()
            if let lastTicks, let usage = SystemStatsMath.cpuUsage(from: lastTicks, to: ticks) {
                reading.cpu = usage
                cpuHistory.append(usage)
            }
            lastTicks = ticks

            reading.memory = try Self.memoryUsage()

            let volume = try URL(fileURLWithPath: "/").resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
            ])
            reading.diskFree = volume.volumeAvailableCapacityForImportantUsage ?? 0
            reading.diskTotal = Int64(volume.volumeTotalCapacity ?? 0)

            let bytes = try Self.networkBytes()
            let now = Date()
            if let last = lastBytes {
                let seconds = now.timeIntervalSince(last.at)
                if let down = SystemStatsMath.rate(from: last.received, to: bytes.received, seconds: seconds),
                   let up = SystemStatsMath.rate(from: last.sent, to: bytes.sent, seconds: seconds) {
                    reading.download = down
                    reading.upload = up
                    downloadHistory.append(down)
                }
            }
            lastBytes = (bytes.received, bytes.sent, now)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    struct StatsError: LocalizedError {
        let errorDescription: String?
    }

    private static func cpuTicks() throws -> [CPUTicks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else {
            throw StatsError(errorDescription: "Couldn't read CPU load (kernel error \(result)).")
        }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(cpuCount)).map { cpu in
            let base = cpu * Int(CPU_STATE_MAX)
            func value(_ state: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(state)])) }
            return CPUTicks(user: value(CPU_STATE_USER), system: value(CPU_STATE_SYSTEM), idle: value(CPU_STATE_IDLE), nice: value(CPU_STATE_NICE))
        }
    }

    /// Memory split the way Activity Monitor's Memory tab shows it.
    private static func memoryUsage() throws -> MemoryUsage {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw StatsError(errorDescription: "Couldn't read memory use (kernel error \(result)).")
        }
        let pages = MemoryPages(
            free: UInt64(stats.free_count),
            fileBacked: UInt64(stats.external_page_count),
            purgeable: UInt64(stats.purgeable_count),
            anonymous: UInt64(stats.internal_page_count),
            wired: UInt64(stats.wire_count),
            compressed: UInt64(stats.compressor_page_count)
        )
        return MemoryUsage(pages: pages, pageSize: UInt64(vm_kernel_page_size), total: ProcessInfo.processInfo.physicalMemory)
    }

    /// Bytes received and sent on all network interfaces except loopback, since boot.
    private static func networkBytes() throws -> (received: UInt64, sent: UInt64) {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else {
            throw StatsError(errorDescription: "Couldn't read network counters: \(String(cString: strerror(errno))).")
        }
        defer { freeifaddrs(first) }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  entry.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            received += UInt64(data.pointee.ifi_ibytes)
            sent += UInt64(data.pointee.ifi_obytes)
        }
        return (received, sent)
    }
}

// MARK: - Calendar and Reminders

@MainActor
@Observable
final class CalendarFeed {
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date?
        let isAllDay: Bool
        let color: NSColor
    }

    private(set) var events: [Item] = []
    private(set) var reminders: [Item] = []
    private(set) var eventAccess = EKEventStore.authorizationStatus(for: .event)
    private(set) var reminderAccess = EKEventStore.authorizationStatus(for: .reminder)
    private(set) var errorMessage: String?

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?

    var needsAccess: Bool { eventAccess == .notDetermined || reminderAccess == .notDetermined }
    var accessDenied: Bool { eventAccess == .denied || eventAccess == .restricted }

    func setActive(_ active: Bool) {
        if active {
            guard observer == nil else { return }
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
            reload()
        } else if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
    }

    /// Asks macOS for Calendar and Reminders access. Called from a button, never on its own.
    func requestAccess() {
        Task {
            do {
                if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                    _ = try await store.requestFullAccessToEvents()
                }
                if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
                    _ = try await store.requestFullAccessToReminders()
                }
                errorMessage = nil
            } catch {
                errorMessage = "Couldn't ask for Calendar access: \(error.localizedDescription)"
            }
            reload()
        }
    }

    func reload() {
        eventAccess = EKEventStore.authorizationStatus(for: .event)
        reminderAccess = EKEventStore.authorizationStatus(for: .reminder)
        let calendar = Calendar.current
        let now = Date()
        guard let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) else { return }

        if eventAccess == .fullAccess {
            let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
            events = store.events(matching: predicate)
                .sorted { $0.startDate < $1.startDate }
                .prefix(4)
                .map { Item(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Untitled", start: $0.startDate, isAllDay: $0.isAllDay, color: $0.calendar?.color ?? .systemBlue) }
        } else {
            events = []
        }

        guard reminderAccess == .fullAccess else {
            reminders = []
            return
        }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] found in
            let items = (found ?? [])
                .sorted { ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture) }
                .prefix(4)
                .map { Item(id: $0.calendarItemIdentifier, title: $0.title ?? "Untitled", start: $0.dueDateComponents?.date, isAllDay: $0.dueDateComponents?.hour == nil, color: $0.calendar?.color ?? .systemOrange) }
            DispatchQueue.main.async { self?.reminders = Array(items) }
        }
    }
}

// MARK: - Weather

@MainActor
@Observable
final class WeatherFeed {
    private(set) var report: WeatherReport?
    private(set) var errorMessage: String?
    private(set) var isLoading = false
    /// True while showing the last saved forecast because a refresh failed.
    private(set) var isStale = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var activeMinutes: Int?

    init(settings: AppSettings) {
        self.settings = settings
        // Shown until the first refresh, and if it fails (offline at launch).
        report = settings.weatherCache
        isStale = report != nil
    }

    func setActive(_ active: Bool) {
        guard active else {
            timer?.invalidate()
            timer = nil
            activeMinutes = nil
            return
        }
        // Restart the timer when the refresh setting changes.
        guard activeMinutes != settings.weatherRefreshMinutes else { return }
        timer?.invalidate()
        activeMinutes = settings.weatherRefreshMinutes
        let timer = Timer(timeInterval: TimeInterval(settings.weatherRefreshMinutes * 60), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func refresh() {
        guard let place = settings.weatherPlace else {
            report = nil
            return
        }
        let url = OpenMeteo.forecastURL(for: place, unit: settings.temperatureUnit)
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                let data = try await Self.fetch(url)
                let fresh = try OpenMeteo.parseForecast(data, fetchedAt: .now)
                report = fresh
                settings.weatherCache = fresh
                isStale = false
                errorMessage = nil
            } catch {
                isStale = report != nil
                errorMessage = "Couldn't get the weather: \(error.localizedDescription)"
            }
        }
    }

    static func search(_ name: String) async throws -> [WeatherPlace] {
        let places = try OpenMeteo.parsePlaces(try await fetch(OpenMeteo.searchURL(for: name)))
        guard !places.isEmpty else { throw WeatherError.placeNotFound(name) }
        return places
    }

    private static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw WeatherError.badResponse("HTTP \(code)")
        }
        return data
    }
}

// MARK: - Focus timer

@MainActor
@Observable
final class FocusTimerStore {
    private(set) var timer = FocusTimer()
    /// Redrawn every second while running.
    private(set) var now = Date()
    @ObservationIgnored private lazy var ticker = Ticker(every: 1) { [weak self] in self?.tick() }

    func toggle() {
        if timer.isRunning {
            timer.pause(at: .now)
            ticker.stop()
        } else {
            timer.start(at: .now)
            ticker.start()
        }
    }

    func reset() {
        timer.reset()
        ticker.stop()
        now = .now
    }

    private func tick() {
        now = .now
        if timer.finishIfDue(at: now) != nil {
            ticker.stop()
            guard let sound = NSSound(named: "Glass") else {
                fatalError("The system sound Glass is missing")
            }
            sound.play()
        }
    }
}

// MARK: - Stay awake

/// Keeps the display from sleeping, like `caffeinate -d`, for a while or until turned off.
@MainActor
@Observable
final class StayAwake {
    enum Length: CaseIterable, Identifiable {
        case oneHour, threeHours, untilOff
        var id: Self { self }
        var title: String {
            switch self {
            case .oneHour: "1 hour"
            case .threeHours: "3 hours"
            case .untilOff: "Until off"
            }
        }
        var seconds: TimeInterval? {
            switch self {
            case .oneHour: 3600
            case .threeHours: 3 * 3600
            case .untilOff: nil
            }
        }
    }

    private(set) var isOn = false
    private(set) var until: Date?
    private(set) var errorMessage: String?
    @ObservationIgnored private var assertion: IOPMAssertionID = 0
    @ObservationIgnored private var endTimer: Timer?

    func turnOn(_ length: Length) {
        turnOff()
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Continent: Stay awake" as CFString,
            &assertion
        )
        guard result == kIOReturnSuccess else {
            errorMessage = "macOS refused to keep the Mac awake (error \(result))."
            return
        }
        errorMessage = nil
        isOn = true
        if let seconds = length.seconds {
            until = Date().addingTimeInterval(seconds)
            let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.turnOff() }
            }
            RunLoop.main.add(timer, forMode: .common)
            endTimer = timer
        }
    }

    func turnOff() {
        endTimer?.invalidate()
        endTimer = nil
        until = nil
        guard isOn else { return }
        let result = IOPMAssertionRelease(assertion)
        if result != kIOReturnSuccess {
            errorMessage = "Couldn't let the Mac sleep again (error \(result)). Quit Continent to release it."
        }
        isOn = false
    }
}

// MARK: - All of it

/// Shared by every display's island. Each service runs only while its widget is on the shelf,
/// except AI usage and Murmur: they have their own sections in the open island.
@MainActor
final class ShelfServices {
    let clipboard = ClipboardWatcher()
    let stats = SystemStatsMonitor()
    let calendar = CalendarFeed()
    let weather: WeatherFeed
    let timer = FocusTimerStore()
    let stayAwake = StayAwake()
    let aiUsage = AIUsageFeed()
    let murmur = MurmurFeed()
    let notes: NotesFeed
    let batteries = BatteriesFeed()
    let messages: MessagesFeed
    let agents: AgentHub
    private let settings: AppSettings

    init(settings: AppSettings, activities: ActivityCenter) {
        self.settings = settings
        weather = WeatherFeed(settings: settings)
        notes = NotesFeed(settings: settings)
        messages = MessagesFeed(settings: settings, activities: activities)
        agents = AgentHub(activities: activities)
    }

    /// Call after the shelf layout or a widget setting changes.
    func apply() {
        let shelf = settings.shelf
        clipboard.setActive(shelf.contains(.clipboard))
        stats.setActive(shelf.contains(.stats))
        calendar.setActive(shelf.contains(.calendar))
        weather.setActive(shelf.contains(.weather))
        if !shelf.contains(.timer) { timer.reset() }
        if !shelf.contains(.stayAwake) { stayAwake.turnOff() }
        aiUsage.setActive(true)
        murmur.setActive(true)
        // Notes are also reachable from the menu bar, so their feed always runs.
        notes.setActive(true)
        batteries.setActive(shelf.contains(.batteries))
        messages.setActive(settings.showMessages)
        agents.setActive(settings.showAgents)
    }
}
