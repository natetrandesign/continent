import Foundation
import SQLite3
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

    @Test func aMessageBumpsTheDownloadAndTheDownloadComesBack() {
        let clock = Clock()
        let center = center(clock)
        center.post(.nowPlaying(song))
        center.post(.downloadProgress(DownloadProgress(fileName: "x", count: 1, bytesSoFar: 1, totalBytes: nil, bytesPerSecond: nil)))
        center.post(.message(IncomingMessage(chatGUID: "c", sender: "Dana Lee", preview: "hi", count: 1)), duration: 5)
        #expect(center.seats.map(\.kind) == [.message, .download])
        clock.now = clock.now.addingTimeInterval(6)
        center.expire()
        #expect(center.seats.map(\.kind) == [.download, .nowPlaying])
    }

    @Test func aTrackTitleCardStandsInForTheSong() {
        let clock = Clock()
        let center = center(clock)
        center.post(.nowPlaying(song))
        center.post(.trackChanged(song), duration: 3)
        #expect(center.seats.map(\.kind) == [.trackChanged])
        #expect(CollapsedPresentation(seats: center.seats) == .peek)
    }

    @Test func singleActivitiesKeepTheirShape() {
        let clock = Clock()
        let center = center(clock)
        center.post(.downloadProgress(DownloadProgress(fileName: "x", count: 1, bytesSoFar: 1, totalBytes: nil, bytesPerSecond: nil)))
        #expect(CollapsedPresentation(seats: center.seats) == .wings)
        center.post(.download(fileName: "x", byteCount: 1, folderName: "Downloads"), duration: 4)
        #expect(CollapsedPresentation(seats: center.seats) == .peek)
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

    @Test func initials() {
        #expect(IncomingMessage(chatGUID: "", sender: "Dana Lee", preview: nil, count: 1).initials == "DL")
        #expect(IncomingMessage(chatGUID: "", sender: "+1 555 0100", preview: nil, count: 1).initials == "#")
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

struct MessagesTests {
    func makeDatabase() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".db")
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let schema = """
            CREATE TABLE message (ROWID INTEGER PRIMARY KEY, text TEXT, attributedBody BLOB, handle_id INTEGER,
              is_from_me INTEGER, date INTEGER, cache_has_attachments INTEGER, associated_message_type INTEGER DEFAULT 0);
            CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
            CREATE TABLE chat (ROWID INTEGER PRIMARY KEY, guid TEXT, display_name TEXT, style INTEGER);
            CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
            INSERT INTO handle VALUES (1, '+15550100');
            INSERT INTO chat VALUES (1, 'iMessage;-;+15550100', '', 45);
            INSERT INTO message VALUES (1, 'old', NULL, 1, 0, 700000000000000000, 0, 0);
            INSERT INTO message VALUES (2, 'Your code is 482913', NULL, 1, 0, 700000001000000000, 0, 0);
            INSERT INTO message VALUES (3, NULL, ?, 1, 0, 700000002000000000, 0, 0);
            INSERT INTO message VALUES (4, 'Loved "hi"', NULL, 1, 0, 700000003000000000, 0, 2000);
            INSERT INTO chat_message_join VALUES (1,1),(1,2),(1,3),(1,4);
            """
        let statements = schema.components(separatedBy: ";\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let body = NSArchiver.archivedData(withRootObject: NSAttributedString(string: "from the archive"))
        for sql in statements {
            var statement: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK)
            if sql.contains("?") {
                _ = body.withUnsafeBytes { sqlite3_bind_blob(statement, 1, $0.baseAddress, Int32(body.count), nil) }
            }
            #expect(sqlite3_step(statement) == SQLITE_DONE)
            sqlite3_finalize(statement)
        }
        return url
    }

    @Test func readsNewMessagesAndDecodesArchivedText() throws {
        let url = try makeDatabase()
        defer { try? FileManager.default.removeItem(at: url) }
        let database = MessagesDatabase(url: url)
        #expect(try database.latestRowID() == 4)
        let rows = try database.messages(after: 1)
        #expect(rows.map(\.id) == [2, 3, 4])
        #expect(rows[1].text == "from the archive")
        #expect(rows[2].isReaction)
        #expect(rows[0].handle == "+15550100")
        #expect(rows[0].isGroup == false)
        let thread = try database.thread(chatGUID: "iMessage;-;+15550100", count: 2)
        #expect(thread.map(\.id) == [2, 3])
        #expect(MessagesDatabase.appleDate(700000001000000000).timeIntervalSinceReferenceDate == 700000001)
    }

    @Test func verificationCodes() {
        #expect(VerificationCode.find(in: "Your code is 482913") == "482913")
        #expect(VerificationCode.find(in: "Verification code: 123-456") == "123456")
        #expect(VerificationCode.find(in: "Meet at 1430 by the door") == nil)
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
