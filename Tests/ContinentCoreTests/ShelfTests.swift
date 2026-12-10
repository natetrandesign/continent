import Foundation
import Testing
@testable import ContinentCore

struct ShelfLayoutTests {
    @Test func storedListSkipsUnknownAndRepeatedNames() {
        let layout = ShelfLayout(storedNames: ["weather", "notes-from-the-future", "clipboard", "weather"])
        #expect(layout.widgets == [.weather, .clipboard])
        #expect(layout.storedNames == ["weather", "clipboard"])
    }

    @Test func addRemoveAndMove() {
        var layout = ShelfLayout([.clipboard, .weather])
        layout.add(.timer)
        layout.add(.timer)
        #expect(layout.widgets == [.clipboard, .weather, .timer])
        #expect(!layout.available.contains(.timer))

        layout.move(.timer, by: -1)
        #expect(layout.widgets == [.clipboard, .timer, .weather])
        layout.move(.clipboard, by: -1)
        layout.move(.weather, by: 1)
        #expect(layout.widgets == [.clipboard, .timer, .weather])

        layout.remove(.clipboard)
        #expect(layout.widgets == [.timer, .weather])
        #expect(layout.available.first == .clipboard)
    }

    @Test @MainActor func settingsKeepTheShelf() {
        let defaults = UserDefaults(suiteName: "ShelfLayoutTests-\(UUID())")!
        let settings = AppSettings(defaults: defaults)
        #expect(settings.shelf == .default)
        settings.shelf.remove(.weather)
        settings.weatherPlace = WeatherPlace(name: "Lyon", detail: "France", latitude: 45.76, longitude: 4.84)
        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.shelf.contains(.weather))
        #expect(reloaded.weatherPlace?.name == "Lyon")
    }
}

struct ClipboardHistoryTests {
    let now = Date(timeIntervalSince1970: 1_000)

    @Test func newestFirstNoRepeatsCapped() {
        var history = ClipboardHistory(limit: 3)
        for text in ["one", "two", "three", "two", "four"] { history.record(text, at: now) }
        #expect(history.entries.map(\.text) == ["four", "two", "three"])
    }

    @Test func ignoresBlankAndCutsHugeText() {
        var history = ClipboardHistory()
        history.record("  \n ", at: now)
        #expect(history.entries.isEmpty)
        history.record(String(repeating: "x", count: ClipboardHistory.maxCharacters + 50), at: now)
        #expect(history.entries.first?.text.count == ClipboardHistory.maxCharacters)
    }

    @Test func skipsPasswordManagerCopies() {
        #expect(ClipboardHistory.shouldRecord(types: ["public.utf8-plain-text"]))
        #expect(!ClipboardHistory.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
    }
}

struct SystemStatsMathTests {
    @Test func cpuUsageAcrossCores() {
        let old = [CPUTicks(user: 10, system: 10, idle: 80, nice: 0), CPUTicks(user: 0, system: 0, idle: 100, nice: 0)]
        let new = [CPUTicks(user: 40, system: 20, idle: 140, nice: 0), CPUTicks(user: 0, system: 0, idle: 200, nice: 0)]
        // Busy 40 of 200 ticks.
        #expect(SystemStatsMath.cpuUsage(from: old, to: new) == 0.2)
        #expect(SystemStatsMath.cpuUsage(from: old, to: Array(new.prefix(1))) == nil)
    }

    @Test func networkRate() {
        #expect(SystemStatsMath.rate(from: 1_000, to: 3_000, seconds: 2) == 1_000)
        #expect(SystemStatsMath.rate(from: 3_000, to: 1_000, seconds: 2) == nil)
        #expect(SystemStatsMath.formatRate(340_400) == "340 KB/s")
        #expect(SystemStatsMath.formatRate(1_260_000) == "1.3 MB/s")
    }

    @Test func memoryMatchesActivityMonitor() {
        // A real reading from a 24 GB Mac (16 KB pages). Activity Monitor showed
        // Memory Used 20.54 GB and Cached Files 3.41 GB at the same moment.
        let gib: UInt64 = 1 << 30
        let page: UInt64 = 16_384
        func pages(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * Double(gib) / Double(page)) }
        let usage = MemoryUsage(
            pages: MemoryPages(free: pages(0.15), fileBacked: pages(3.34), purgeable: pages(0.06),
                               anonymous: pages(6.36), wired: pages(4.32), compressed: pages(8.94)),
            pageSize: page, total: 24 * gib
        )
        let used = Double(usage.used) / Double(gib)
        #expect(abs(used - 20.54) < 0.15)
        #expect(abs(Double(usage.cachedFiles) / Double(gib) - 3.41) < 0.02)
        #expect(abs(Double(usage.app) / Double(gib) - 6.30) < 0.02)
    }

    @Test func historyKeepsTheLatest() {
        var history = SampleHistory(capacity: 3)
        [1, 2, 3, 4].forEach { history.append(Double($0)) }
        #expect(history.values == [2, 3, 4])
    }
}

struct FocusTimerTests {
    let start = Date(timeIntervalSince1970: 0)

    @Test func runsPausesAndSwitchesPhase() {
        var timer = FocusTimer(focusLength: 100, restLength: 20)
        timer.start(at: start)
        #expect(timer.remaining(at: start.addingTimeInterval(30)) == 70)
        timer.pause(at: start.addingTimeInterval(30))
        #expect(!timer.isRunning)
        #expect(timer.remaining(at: start.addingTimeInterval(500)) == 70)

        timer.start(at: start.addingTimeInterval(500))
        #expect(timer.finishIfDue(at: start.addingTimeInterval(569)) == nil)
        #expect(timer.finishIfDue(at: start.addingTimeInterval(570)) == .focus)
        #expect(timer.phase == .rest)
        #expect(!timer.isRunning)
        #expect(timer.remaining(at: start) == 20)

        timer.reset()
        #expect(timer.phase == .focus)
        #expect(timer.remaining(at: start) == 100)
        #expect(FocusTimer.format(1499.2) == "25:00")
    }
}

struct WeatherTests {
    @Test func parsesPlaces() throws {
        let json = #"{"results":[{"name":"Springfield","latitude":39.80,"longitude":-89.64,"country":"United States","admin1":"Illinois"},{"name":"Springfield","latitude":37.2,"longitude":-93.3,"country":"United States"}]}"#
        let places = try OpenMeteo.parsePlaces(Data(json.utf8))
        #expect(places.map(\.detail) == ["Illinois, United States", "United States"])
        #expect(try OpenMeteo.parsePlaces(Data(#"{"generationtime_ms":0.5}"#.utf8)).isEmpty)
    }

    @Test func parsesForecast() throws {
        let json = #"{"current":{"time":"2026-12-10T15:00","interval":900,"temperature_2m":58.3,"weather_code":61,"is_day":1},"daily":{"time":["2026-12-10"],"temperature_2m_max":[60.1],"temperature_2m_min":[45.2]}}"#
        let report = try OpenMeteo.parseForecast(Data(json.utf8), fetchedAt: Date(timeIntervalSince1970: 0))
        #expect(report.temperature == 58.3)
        #expect(report.high == 60.1)
        #expect(report.condition.label == "Rain")
        #expect(throws: WeatherError.self) { try OpenMeteo.parseForecast(Data("{}".utf8), fetchedAt: .now) }
    }

    @Test func forecastURLRoundsCoordinates() {
        let place = WeatherPlace(name: "X", detail: "", latitude: 37.339391, longitude: -121.894955)
        let url = OpenMeteo.forecastURL(for: place, unit: .celsius).absoluteString
        #expect(url.contains("latitude=37.34"))
        #expect(url.contains("longitude=-121.89"))
        #expect(url.contains("temperature_unit=celsius"))
    }
}
