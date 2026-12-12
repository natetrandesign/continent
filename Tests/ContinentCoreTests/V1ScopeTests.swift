import Foundation
import Testing
@testable import ContinentCore

@MainActor
struct SeatTests {
    final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1000) }

    func center(_ clock: Clock) -> ActivityCenter {
        ActivityCenter(now: { clock.now }, autoExpire: false)
    }

    let song = NowPlayingInfo(title: "A", artist: "B", album: "C", isPlaying: true, duration: 200, source: .music)

    @Test func twoActivitiesSitTogetherByRank() {
        let clock = Clock()
        let center = center(clock)
        center.post(.nowPlaying(song))
        center.post(.downloadProgress(DownloadProgress(fileName: "x.zip", count: 1, bytesSoFar: 10, totalBytes: 100, bytesPerSecond: nil)))
        #expect(center.seats.map(\.kind) == [.download, .nowPlaying])
        #expect(CollapsedPresentation(seats: center.seats) == .dual)
    }

    @Test func headphonesBumpTheDownloadAndTheDownloadComesBack() {
        let clock = Clock()
        let center = center(clock)
        center.post(.nowPlaying(song))
        center.post(.downloadProgress(DownloadProgress(fileName: "x", count: 1, bytesSoFar: 1, totalBytes: nil, bytesPerSecond: nil)))
        center.post(.headphones(HeadphoneBattery(name: "AirPods", model: .airPods, main: 80)), duration: 5)
        #expect(center.seats.map(\.kind) == [.headphones, .download])
        clock.now = clock.now.addingTimeInterval(6)
        center.expire()
        #expect(center.seats.map(\.kind) == [.download, .nowPlaying])
    }

    @Test func singleActivitiesKeepTheirShape() {
        let clock = Clock()
        let center = center(clock)
        center.post(.downloadProgress(DownloadProgress(fileName: "x", count: 1, bytesSoFar: 1, totalBytes: nil, bytesPerSecond: nil)))
        #expect(CollapsedPresentation(seats: center.seats) == .wings)
        center.post(.download(fileName: "x", byteCount: 1, folderName: "Downloads"), duration: 2)
        #expect(CollapsedPresentation(seats: center.seats) == .statusWings)
        center.post(.charging(percent: 40), duration: 3)
        #expect(CollapsedPresentation(center.current) == .statusWings)
    }

    @Test func holdingPausesTheCountdown() {
        let clock = Clock()
        let center = center(clock)
        center.post(.batteryFull, duration: 3)
        center.hold(true)
        clock.now = clock.now.addingTimeInterval(10)
        center.expire()
        #expect(center.current?.kind == .battery)
        center.hold(false)
        center.expire()
        #expect(center.current?.kind == .battery)
        clock.now = clock.now.addingTimeInterval(4)
        center.expire()
        #expect(center.current == nil)
    }
}

struct BatteryFullTests {
    @Test func fullFiresOnceAndResetsBelow95() {
        var policy = BatteryAlertPolicy()
        #expect(policy.evaluate(BatteryReading(percent: 90, onBattery: false)) == nil)
        #expect(policy.evaluate(BatteryReading(percent: 99, onBattery: false)) == nil)
        #expect(policy.evaluate(BatteryReading(percent: 100, onBattery: false)) == .full)
        #expect(policy.evaluate(BatteryReading(percent: 99, onBattery: false)) == nil)
        #expect(policy.evaluate(BatteryReading(percent: 100, onBattery: false)) == nil)
        #expect(policy.evaluate(BatteryReading(percent: 95, onBattery: false)) == nil)
        #expect(policy.evaluate(BatteryReading(percent: 100, onBattery: false)) == .full)
    }

    @Test func launchingAtFullSaysNothing() {
        var policy = BatteryAlertPolicy()
        #expect(policy.evaluate(BatteryReading(percent: 100, onBattery: false)) == nil)
        #expect(policy.evaluate(BatteryReading(percent: 100, onBattery: false)) == nil)
    }
}

struct DownloadProgressTests {
    @Test func firefoxFinalFileWaitsForThePartFileToGo() {
        var detector = DownloadDetector(existing: [])
        let empty = DirectoryEntry(name: "a.zip", byteCount: 0, isDirectory: false)
        let part = DirectoryEntry(name: "a.zip.part", byteCount: 500, isDirectory: false)
        #expect(detector.update([empty, part]).isEmpty)
        let done = DirectoryEntry(name: "a.zip", byteCount: 900, isDirectory: false)
        #expect(detector.update([done]).map(\.name) == ["a.zip"])
        #expect(detector.update([done]).isEmpty)
    }

    @Test func speedAndCombinedTotals() {
        var tracker = DownloadProgressTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        let first = tracker.update([PartialSample(name: "a.zip.download", bytesSoFar: 0, totalBytes: 1000)], at: t0)
        #expect(first?.fileName == "a.zip")
        #expect(first?.bytesPerSecond == nil)
        let second = tracker.update([PartialSample(name: "a.zip.download", bytesSoFar: 500, totalBytes: 1000)], at: t0.addingTimeInterval(1))
        #expect(second?.bytesPerSecond == 500)
        #expect(second?.fraction == 0.5)
        #expect(second?.secondsLeft == 1)
        let both = tracker.update([
            PartialSample(name: "a.zip.download", bytesSoFar: 600, totalBytes: 1000),
            PartialSample(name: "b.crdownload", bytesSoFar: 10, totalBytes: nil),
        ], at: t0.addingTimeInterval(2))
        #expect(both?.count == 2)
        #expect(both?.totalBytes == nil)
        #expect(both?.fraction == nil)
        #expect(tracker.update([], at: t0.addingTimeInterval(3)) == nil)
    }
}

struct HeadphoneTests {
    @Test func readsAirPodsLevels() throws {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro":{"device_batteryLevelCase":"72%","device_batteryLevelLeft":"100%","device_batteryLevelRight":"98%","device_minorType":"Headphones"}},{"MX Master 4":{"device_minorType":"Mouse"}}],"device_not_connected":[{"Old Pods":{"device_batteryLevelLeft":"5%"}}]}]}"#
        let found = try BluetoothBatteryReport.connectedHeadphones(fromSystemProfilerJSON: Data(json.utf8))
        #expect(found == [HeadphoneBattery(name: "AirPods Pro", model: .airPodsPro, left: 100, right: 98, caseLevel: 72)])
        #expect(found.first?.summary == 98)
        #expect(throws: HeadphoneError.self) { try BluetoothBatteryReport.connectedHeadphones(fromSystemProfilerJSON: Data("[]".utf8)) }
    }
}

struct NotesTests {
    @Test func titleSkipsHeadingMarks() {
        let (title, preview) = NotesStore.titleAndPreview(of: "\n# Groceries\neggs\nmilk\nbread", fallback: "x")
        #expect(title == "Groceries")
        #expect(preview == "eggs milk")
        #expect(NotesStore.titleAndPreview(of: "  ", fallback: "Note 1").0 == "Note 1")
    }

    @Test func createWriteList() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = NotesStore(folder: folder)
        let date = Date(timeIntervalSince1970: 0)
        let a = try store.create(at: date)
        let b = try store.create(at: date)
        #expect(a != b)
        try store.write("Plan\nship it", to: b)
        let notes = try store.list()
        #expect(notes.count == 2)
        #expect(notes.contains { $0.title == "Plan" && $0.preview == "ship it" })
    }
}

struct AgentHookTests {
    func event(_ json: String) throws -> AgentHookEvent { try AgentHookEvent.parse(Data(json.utf8)) }

    @Test func tracksASession() throws {
        var tracker = AgentSessionTracker()
        let t = Date(timeIntervalSince1970: 0)
        tracker.apply(try event(#"{"session_id":"s","hook_event_name":"UserPromptSubmit","cwd":"/x/continent"}"#), at: t)
        tracker.apply(try event(#"{"session_id":"s","hook_event_name":"PreToolUse","cwd":"/x/continent","tool_name":"Bash","tool_input":{"command":"swift test"}}"#), at: t)
        #expect(tracker.sessions["s"]?.detail == "swift test")
        #expect(tracker.summary == AgentSummary(count: 1, state: .working, project: "continent"))
        tracker.apply(try event(#"{"session_id":"s","hook_event_name":"PostToolUse","cwd":"/x/continent","tool_name":"Edit","tool_input":{"file_path":"/a","old_string":"a\nb","new_string":"a\nb\nc"}}"#), at: t)
        #expect(tracker.sessions["s"]?.linesAdded == 3)
        #expect(tracker.sessions["s"]?.linesRemoved == 2)
        tracker.apply(try event(#"{"session_id":"s","hook_event_name":"PermissionRequest","cwd":"/x/continent","tool_name":"Bash","tool_input":{"command":"rm -rf build"}}"#), at: t)
        #expect(tracker.summary?.state == .waiting)
        tracker.resolveApproval(sessionID: "s", at: t)
        tracker.apply(try event(#"{"session_id":"s","hook_event_name":"Stop","cwd":"/x/continent"}"#), at: t)
        #expect(tracker.summary?.state == .finished)
        tracker.dropStale(at: t.addingTimeInterval(AgentSessionTracker.finishedLifetime + 1))
        #expect(tracker.summary == nil)
        #expect(throws: AgentHookError.self) { try event(#"{"cwd":"/"}"#) }
    }

    @Test func decisionOutput() throws {
        let allow = try JSONSerialization.jsonObject(with: AgentDecision.allow.hookOutput) as? [String: Any]
        let output = allow?["hookSpecificOutput"] as? [String: Any]
        #expect(output?["hookEventName"] as? String == "PermissionRequest")
        #expect((output?["decision"] as? [String: Any])?["behavior"] as? String == "allow")
        let deny = String(decoding: AgentDecision.deny(reason: "No").hookOutput, as: UTF8.self)
        #expect(deny.contains(#""behavior":"deny""#))
        #expect(deny.contains(#""message":"No""#))
    }

    @Test func installerKeepsOtherHooksAndRemovesOnlyItsOwn() throws {
        let original: [String: Any] = [
            "model": "opus",
            "hooks": ["PreToolUse": [["matcher": "Bash", "hooks": [["type": "command", "command": "guard.sh"]]]]],
        ]
        let installed = ClaudeHookInstaller.installing(into: original, executable: "/Applications/Continent.app/Contents/MacOS/Continent")
        #expect(ClaudeHookInstaller.isInstalled(in: installed))
        let pre = (installed["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]
        #expect(pre?.count == 2)
        let again = ClaudeHookInstaller.installing(into: installed, executable: "/x")
        #expect(((again["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]])?.count == 2)
        let removed = ClaudeHookInstaller.removing(from: installed)
        #expect(!ClaudeHookInstaller.isInstalled(in: removed))
        #expect(removed["model"] as? String == "opus")
        let kept = (removed["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]
        #expect(kept?.count == 1)
        #expect((removed["hooks"] as? [String: Any])?["Stop"] == nil)
        #expect(ClaudeHookInstaller.removing(from: ["hooks": ["Stop": [["hooks": [["type": "command", "command": "x --claude-hook"]]]]]])["hooks"] == nil)
    }
}

struct ForecastTests {
    @Test func hoursStartAtTheCurrentHour() throws {
        let hours = (0..<30).map { String(format: "\"2026-12-10T%02d:00\"", $0 % 24) }
        let json = """
            {"utc_offset_seconds":-28800,
             "current":{"time":"2026-12-10T15:15","temperature_2m":58,"weather_code":1,"is_day":1},
             "hourly":{"time":[\(hours.prefix(24).joined(separator: ","))],"temperature_2m":[\(Array(repeating: "50", count: 24).joined(separator: ","))],"weather_code":[\(Array(repeating: "3", count: 24).joined(separator: ","))],"is_day":[\(Array(repeating: "1", count: 24).joined(separator: ","))]},
             "daily":{"time":["2026-12-10","2026-12-11"],"temperature_2m_max":[60,61],"temperature_2m_min":[40,41],"weather_code":[1,61]}}
            """
        let report = try OpenMeteo.parseForecast(Data(json.utf8), fetchedAt: .now)
        #expect(report.hours.count == 9)
        #expect(report.hours.first?.time == OpenMeteo.localDate("2026-12-10T15:00", utcOffset: -28800))
        #expect(report.days.map(\.code) == [1, 61])
        let decoded = try JSONDecoder().decode(WeatherReport.self, from: JSONEncoder().encode(report))
        #expect(decoded == report)
    }
}

@Suite struct HookPathTests {
    @Test func refusesBuildFolders() {
        let home = "/Users/me"
        #expect(ClaudeHookInstaller.refusalReason(
            executable: "/Users/me/Developer/continent/build/Continent.app/Contents/MacOS/Continent", home: home) != nil)
        #expect(ClaudeHookInstaller.refusalReason(
            executable: "/Users/me/Developer/continent/.build/debug/Continent", home: home) != nil)
        #expect(ClaudeHookInstaller.refusalReason(
            executable: "/Applications/../Users/me/Downloads/Continent.app/Contents/MacOS/Continent", home: home) != nil)
    }

    @Test func allowsApplicationsFolders() {
        #expect(ClaudeHookInstaller.refusalReason(
            executable: "/Applications/Continent.app/Contents/MacOS/Continent", home: "/Users/me") == nil)
        #expect(ClaudeHookInstaller.refusalReason(
            executable: "/Users/me/Applications/Continent.app/Contents/MacOS/Continent", home: "/Users/me") == nil)
    }
}

@Suite struct AccentColorTests {
    @Test func normalizesHex() {
        #expect(AccentColor.normalized("e6c76e") == "#E6C76E")
        #expect(AccentColor.normalized(" #0a84ff ") == "#0A84FF")
        #expect(AccentColor.normalized("#12345") == nil)
        #expect(AccentColor.normalized("#GGGGGG") == nil)
    }

    @Test func components() throws {
        let rgb = try #require(AccentColor.components("#FF0080"))
        #expect(rgb.red == 1 && rgb.green == 0 && abs(rgb.blue - 128.0 / 255) < 0.0001)
    }
}

@Suite struct MarkdownStyleTests {
    private func kinds(_ text: String, _ substring: String) -> [MarkdownSpan.Kind] {
        let range = (text as NSString).range(of: substring)
        return MarkdownStyler.spans(in: text).filter { $0.range == range }.map(\.kind)
    }

    @Test func firstLineIsTheTitleUnlessItsAHeading() {
        #expect(kinds("Load-in\nbody", "Load-in") == [.title])
        let spans = MarkdownStyler.spans(in: "## Plan\nbody")
        #expect(spans.contains(MarkdownSpan(NSRange(location: 0, length: 7), .heading(level: 2))))
        #expect(spans.contains(MarkdownSpan(NSRange(location: 0, length: 3), .marker)))
        #expect(!spans.contains { $0.kind == .title })
    }

    @Test func boldItalicAndMarkers() {
        let text = "T\nmake it **gold** and *quiet*"
        #expect(kinds(text, "**gold**") == [.bold])
        #expect(kinds(text, "*quiet*") == [.italic])
        #expect(MarkdownStyler.spans(in: text).filter { $0.kind == .marker }.count == 4)
    }

    @Test func checklistsAndBullets() {
        let text = "T\n- [x] backdrop\n- [ ] stands\n- props"
        #expect(kinds(text, "backdrop") == [.done])
        #expect(kinds(text, "stands").isEmpty)
        #expect(kinds(text, "- [x] ") == [.marker])
        let bullet = NSRange(location: (text as NSString).range(of: "- props").location, length: 2)
        #expect(MarkdownStyler.spans(in: text).contains(MarkdownSpan(bullet, .marker)))
    }

    @Test func emptyAndTrailingNewline() {
        #expect(MarkdownStyler.spans(in: "").isEmpty)
        #expect(kinds("Title\n", "Title") == [.title])
    }

    @Test func lastLineWithoutNewlineEnds() {
        // Regression: this used to loop forever.
        #expect(kinds("a\n**b**", "**b**") == [.bold])
    }
}

@Suite struct TemperatureBandTests {
    @Test func bandsInFahrenheit() {
        #expect(TemperatureBand(20, unit: .fahrenheit) == .freezing)
        #expect(TemperatureBand(45, unit: .fahrenheit) == .cold)
        #expect(TemperatureBand(60, unit: .fahrenheit) == .mild)
        #expect(TemperatureBand(75, unit: .fahrenheit) == .warm)
        #expect(TemperatureBand(95, unit: .fahrenheit) == .hot)
    }

    @Test func celsiusConvertsFirst() {
        #expect(TemperatureBand(0, unit: .celsius) == .freezing)
        #expect(TemperatureBand(16, unit: .celsius) == .mild)
        #expect(TemperatureBand(30, unit: .celsius) == .hot)
    }
}
