import Foundation
import SQLite3
import Testing
@testable import ContinentCore

@Suite struct AIUsageTests {
    private let now = Date(timeIntervalSince1970: 1_796_948_000)

    @Test func chatGPTUsageParses() throws {
        // Same shape as the live response on 2026-12-10, with made-up values.
        let json = """
            {"plan_type": "plus", "rate_limit": {"allowed": true, "limit_reached": false,
              "primary_window": {"used_percent": 18, "limit_window_seconds": 18000, "reset_after_seconds": 9644, "reset_at": 1796957425},
              "secondary_window": {"used_percent": 51, "limit_window_seconds": 604800, "reset_after_seconds": 98055, "reset_at": 1797045836}},
             "rate_limit_reset_credits": {"applicable_available_count": 0, "available_count": 2},
             "credits": {"has_credits": false, "balance": "0"}}
            """
        let usage = try ChatGPTUsageAPI.parse(Data(json.utf8), fetchedAt: now)
        #expect(usage.provider == .chatGPT)
        #expect(usage.plan == "Plus")
        #expect(usage.resetCredits == 2)
        #expect(usage.windows == [
            UsageWindow(label: "5 hours", usedPercent: 18, resetsAt: Date(timeIntervalSince1970: 1_796_957_425)),
            UsageWindow(label: "Week", usedPercent: 51, resetsAt: Date(timeIntervalSince1970: 1_797_045_836)),
        ])
        #expect(usage.windows[0].leftPercent == 82)
    }

    @Test func chatGPTWithoutLimitsIsAnError() {
        #expect(throws: AIUsageError.badResponse(.chatGPT, "no rate_limit")) {
            try ChatGPTUsageAPI.parse(Data(#"{"plan_type": "free"}"#.utf8), fetchedAt: now)
        }
        #expect(throws: AIUsageError.badResponse(.chatGPT, "no limit windows")) {
            try ChatGPTUsageAPI.parse(Data(#"{"rate_limit": {"primary_window": null}}"#.utf8), fetchedAt: now)
        }
        #expect(throws: AIUsageError.badResponse(.chatGPT, "not JSON")) {
            try ChatGPTUsageAPI.parse(Data("<html>".utf8), fetchedAt: now)
        }
    }

    @Test func claudeUsageParses() throws {
        let json = """
            {"five_hour": {"utilization": 37.0, "resets_at": "2026-12-10T23:00:00.123456+00:00"},
             "seven_day": {"utilization": 12.5, "resets_at": "2026-12-14T08:00:00Z"},
             "seven_day_opus": null}
            """
        let usage = try ClaudeUsageAPI.parse(Data(json.utf8), plan: "Pro", fetchedAt: now)
        #expect(usage.plan == "Pro")
        #expect(usage.windows.map(\.label) == ["5 hours", "Week"])
        #expect(usage.windows.map(\.usedPercent) == [37, 12.5])
        let fiveHourReset = try #require(usage.windows[0].resetsAt)
        #expect(abs(fiveHourReset.timeIntervalSince(ISO8601DateFormatter().date(from: "2026-12-10T23:00:00Z")!) - 0.123) < 0.001)
        #expect(usage.windows[1].resetsAt == ISO8601DateFormatter().date(from: "2026-12-14T08:00:00Z"))
    }

    @Test func claudeWithoutWindowsNamesWhatCame() {
        #expect(throws: AIUsageError.badResponse(.claude, "no five_hour or seven_day in error, type")) {
            try ClaudeUsageAPI.parse(Data(#"{"type": "error", "error": {}}"#.utf8), plan: nil, fetchedAt: now)
        }
    }

    @Test func claudeCredentials() throws {
        let future = (now.timeIntervalSince1970 + 3600) * 1000
        let good = #"{"claudeAiOauth": {"accessToken": "tok", "expiresAt": \#(future), "subscriptionType": "max"}, "mcpOAuth": {}}"#
        #expect(try ClaudeUsageAPI.credentials(fromKeychainItem: Data(good.utf8), now: now)
            == .init(accessToken: "tok", plan: "Max", expiresAt: Date(timeIntervalSince1970: future / 1000)))

        // What a signed-out Claude Code leaves behind: the item stays, the token is cleared.
        let cleared = #"{"claudeAiOauth": {"accessToken": "", "expiresAt": 0, "refreshToken": ""}}"#
        #expect(throws: AIUsageError.signedOut(.claude)) {
            try ClaudeUsageAPI.credentials(fromKeychainItem: Data(cleared.utf8), now: now)
        }
        let past = (now.timeIntervalSince1970 - 60) * 1000
        let expired = #"{"claudeAiOauth": {"accessToken": "tok", "expiresAt": \#(past)}}"#
        #expect(throws: AIUsageError.expired(.claude)) {
            try ClaudeUsageAPI.credentials(fromKeychainItem: Data(expired.utf8), now: now)
        }
        #expect(throws: AIUsageError.signedOut(.claude)) {
            try ClaudeUsageAPI.credentials(fromKeychainItem: Data(#"{"mcpOAuth": {}}"#.utf8), now: now)
        }
    }

    @Test func claudeKeychainItemFromSecurityTool() throws {
        #expect(ClaudeUsageAPI.securityToolArguments == ["find-generic-password", "-s", "Claude Code-credentials", "-w"])
        // security -w ends the password with a newline.
        let item = try ClaudeUsageAPI.keychainItem(
            securityOutput: Data(#"{"claudeAiOauth": {}}\#n"#.utf8), status: 0, errorOutput: "")
        #expect(item == Data(#"{"claudeAiOauth": {}}"#.utf8))

        #expect(throws: AIUsageError.signedOut(.claude)) {
            try ClaudeUsageAPI.keychainItem(
                securityOutput: Data(), status: 44,
                errorOutput: "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain.\n")
        }
        #expect(throws: AIUsageError.keychain("security: User interaction is not allowed.")) {
            try ClaudeUsageAPI.keychainItem(
                securityOutput: Data(), status: 36, errorOutput: "security: User interaction is not allowed.\n")
        }
        #expect(throws: AIUsageError.keychain("security exited with 1")) {
            try ClaudeUsageAPI.keychainItem(securityOutput: Data(), status: 1, errorOutput: "")
        }
        #expect(throws: AIUsageError.signedOut(.claude)) {
            try ClaudeUsageAPI.keychainItem(securityOutput: Data("\n".utf8), status: 0, errorOutput: "")
        }
    }

    /// The shape the live endpoint answered with on 2026-12-12: many more keys than before, most
    /// of them null, alongside the two windows Continent reads.
    @Test func claudeUsageParsesTheCurrentResponse() throws {
        let json = """
            {"five_hour": {"utilization": 6.0, "utilization_precise": 6.12, "resets_at": "2026-12-13T08:00:00.000000+00:00",
                           "limit_dollars": null, "used_dollars": null, "remaining_dollars": null, "locked_reason": null},
             "seven_day": {"utilization": 41.0, "utilization_precise": 40.9, "resets_at": "2026-12-16T00:00:00+00:00",
                           "limit_dollars": null, "used_dollars": null, "remaining_dollars": null, "locked_reason": null},
             "seven_day_opus": null, "seven_day_sonnet": null, "pace": null,
             "extra_usage": {"is_enabled": false, "monthly_limit": null},
             "limits": [{"kind": "session", "group": "session", "percent": 6, "severity": "normal"}],
             "meter": {"show_from": 0.5, "warning": 0.8, "critical": 0.95},
             "member_dashboard_available": false}
            """
        let usage = try ClaudeUsageAPI.parse(Data(json.utf8), plan: "Pro", fetchedAt: now)
        #expect(usage.windows.map(\.label) == ["5 hours", "Week"])
        #expect(usage.windows.map(\.usedPercent) == [6, 41])
        #expect(usage.windows.allSatisfy { $0.resetsAt != nil })
    }

    @Test func claudeRequestCarriesTokenAndBeta() {
        let request = ClaudeUsageAPI.request(.init(accessToken: "tok", plan: nil))
        #expect(request.url == ClaudeUsageAPI.url)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "oauth-2025-04-20")
    }

    @Test func chatGPTCredentials() throws {
        let auth = #"{"auth_mode": "chatgpt", "OPENAI_API_KEY": null, "tokens": {"access_token": "tok", "account_id": "acct"}}"#
        let credentials = try ChatGPTUsageAPI.credentials(fromAuthFile: Data(auth.utf8))
        #expect(credentials == .init(accessToken: "tok", accountID: "acct"))
        let request = ChatGPTUsageAPI.request(credentials)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(request.value(forHTTPHeaderField: "ChatGPT-Account-Id") == "acct")

        // An API-key-only login has no ChatGPT plan to read.
        #expect(throws: AIUsageError.signedOut(.chatGPT)) {
            try ChatGPTUsageAPI.credentials(fromAuthFile: Data(#"{"OPENAI_API_KEY": "sk-x"}"#.utf8))
        }
    }

    @Test func windowLabels() {
        #expect(UsageWindow.label(forSeconds: 18_000) == "5 hours")
        #expect(UsageWindow.label(forSeconds: 3600) == "1 hour")
        #expect(UsageWindow.label(forSeconds: 604_800) == "Week")
        #expect(UsageWindow.label(forSeconds: 86_400) == "Day")
        #expect(UsageWindow.label(forSeconds: 259_200) == "3 days")
    }

    @Test func leftPercentStaysInRange() {
        #expect(UsageWindow(label: "", usedPercent: 120, resetsAt: nil).leftPercent == 0)
        #expect(UsageWindow(label: "", usedPercent: -5, resetsAt: nil).leftPercent == 100)
    }
}

@Suite struct MurmurHistoryTests {
    /// Builds a database with Murmur's schema.
    private func database(_ rows: [(created: String, text: String, app: String?, status: String)]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("history.sqlite3")
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let schema = """
            CREATE TABLE dictations (id INTEGER PRIMARY KEY AUTOINCREMENT, created_at TEXT NOT NULL,
              text TEXT NOT NULL, duration_s REAL NOT NULL, transcribe_s REAL, model TEXT NOT NULL,
              target_app TEXT, status TEXT NOT NULL, audio_path TEXT, raw_text TEXT, style TEXT);
            """
        #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)
        for row in rows {
            let app = row.app.map { "'\($0)'" } ?? "NULL"
            let insert = "INSERT INTO dictations (created_at, text, duration_s, model, target_app, status) VALUES ('\(row.created)', '\(row.text)', 1.0, 'm', \(app), '\(row.status)')"
            #expect(sqlite3_exec(db, insert, nil, nil, nil) == SQLITE_OK)
        }
        return url
    }

    @Test func newestFirstAndSkipsFiltered() throws {
        let url = try database([
            ("2026-12-10T09:00:00", "first note", "Notes", "pasted"),
            ("2026-12-10T09:01:00", "phantom", "Notes", "filtered"),
            ("2026-12-10T09:02:00", "Second Note", nil, "paste_failed"),
            ("2026-12-10T09:03:00", "", "Mail", "pasted"),
        ])
        let rows = try MurmurHistory(database: url).recent(limit: 10)
        #expect(rows.map(\.text) == ["Second Note", "first note"])
        #expect(rows[0].targetApp == nil)
        #expect(rows[1].targetApp == "Notes")
        let expected = DateComponents(calendar: .current, timeZone: .current, year: 2026, month: 12, day: 10, hour: 9, minute: 2).date
        #expect(rows[0].createdAt == expected)
    }

    @Test func readsStatusAndCount() throws {
        let url = try database([
            ("2026-12-10T09:00:00", "first note", "Notes", "pasted"),
            ("2026-12-10T09:01:00", "phantom", "Notes", "filtered"),
            ("2026-12-10T09:02:00", "Dr. Taylor.", "ChatGPT", "paste_failed"),
        ])
        let history = MurmurHistory(database: url)
        let rows = try history.recent(limit: 10)
        #expect(rows.map(\.status) == ["paste_failed", "pasted"])
        #expect(rows[0].pasteFailed)
        #expect(!rows[1].pasteFailed)
        // Filtered and empty rows aren't counted, as in the history window.
        #expect(try history.count() == 2)
    }

    @Test func searchAndLimit() throws {
        let url = try database([
            ("2026-12-10T09:00:00", "first note", "Notes", "pasted"),
            ("2026-12-10T09:02:00", "Second Note", nil, "pasted"),
            ("2026-12-10T09:03:00", "something else", nil, "pasted"),
        ])
        let history = MurmurHistory(database: url)
        #expect(try history.recent(limit: 10, search: " note ").map(\.text) == ["Second Note", "first note"])
        #expect(try history.recent(limit: 1).map(\.text) == ["something else"])
        #expect(try history.recent(limit: 10, search: "100%").isEmpty)
    }

    /// Murmur keeps its history in WAL mode and closes its connection after each write, which
    /// removes the -wal and -shm files. The history must still read then, without Murmur open.
    @Test func readsWALHistoryAfterMurmurClosesIt() throws {
        let url = try database([("2026-12-10T09:00:00", "first note", "Notes", "pasted")])
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "PRAGMA journal_mode=WAL", nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_exec(db, "INSERT INTO dictations (created_at, text, duration_s, model, status) VALUES ('2026-12-10T09:05:00', 'Second Note', 1, 'm', 'pasted')", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        // Apple's SQLite keeps an emptied WAL on close; Murmur's Python SQLite removes both files.
        try? FileManager.default.removeItem(atPath: url.path + "-wal")
        try? FileManager.default.removeItem(atPath: url.path + "-shm")

        let history = MurmurHistory(database: url)
        let before = try Data(contentsOf: url)
        #expect(try history.recent(limit: 10).map(\.text) == ["Second Note", "first note"])
        #expect(try history.count() == 2)
        // Reading leaves Murmur's file as it was.
        #expect(try Data(contentsOf: url) == before)
        #expect(!FileManager.default.fileExists(atPath: url.path + "-wal"))
    }

    @Test func missingDatabase() {
        let history = MurmurHistory(database: URL(fileURLWithPath: "/nonexistent/history.sqlite3"))
        #expect(throws: MurmurHistoryError.notInstalled) { try history.recent(limit: 5) }
    }

    @Test func changeTokenMovesWhenMurmurWrites() throws {
        let url = try database([("2026-12-10T09:00:00", "one", nil, "pasted")])
        let history = MurmurHistory(database: url)
        let before = history.changeToken()
        var db: OpaquePointer?
        sqlite3_open(url.path, &db)
        sqlite3_exec(db, "INSERT INTO dictations (created_at, text, duration_s, model, status) VALUES ('2026-12-10T09:05:00', 'two more words', 1, 'm', 'pasted')", nil, nil, nil)
        sqlite3_close(db)
        #expect(history.changeToken() != before)
    }
}

struct UsageLevelTests {
    @Test func bandsMatchTheColorRule() {
        #expect(UsageLevel(leftPercent: 100) == .plenty)
        #expect(UsageLevel(leftPercent: 50) == .plenty)
        #expect(UsageLevel(leftPercent: 49.9) == .getting)
        #expect(UsageLevel(leftPercent: 20) == .getting)
        #expect(UsageLevel(leftPercent: 19.9) == .low)
        #expect(UsageLevel(leftPercent: 0) == .low)
    }

    @Test func lowWindowIsTheLeastLeftUnderTwentyPercent() {
        let usage = ProviderUsage(provider: .claude, plan: nil, windows: [
            UsageWindow(label: "5 hours", usedPercent: 84, resetsAt: nil),
            UsageWindow(label: "Week", usedPercent: 95, resetsAt: nil),
            UsageWindow(label: "Opus", usedPercent: 10, resetsAt: nil),
        ], fetchedAt: .now)
        #expect(usage.lowWindow?.label == "Week")

        let fine = ProviderUsage(provider: .chatGPT, plan: nil, windows: [
            UsageWindow(label: "5 hours", usedPercent: 80, resetsAt: nil),
        ], fetchedAt: .now)
        #expect(fine.lowWindow == nil)
    }
}

struct PasteFailureTests {
    private func row(_ id: Int64, _ status: String) -> MurmurDictation {
        MurmurDictation(id: id, createdAt: nil, text: "t\(id)", targetApp: nil, status: status)
    }

    @Test func firstReadReportsNothing() {
        let rows = [row(2, "paste_failed"), row(1, "pasted")]
        #expect(MurmurDictation.newPasteFailures(in: rows, after: nil).isEmpty)
    }

    @Test func reportsOnlyNewerFailuresOldestFirst() {
        let rows = [row(5, "paste_failed"), row(4, "pasted"), row(3, "paste_failed"), row(2, "paste_failed")]
        #expect(MurmurDictation.newPasteFailures(in: rows, after: 2).map(\.id) == [3, 5])
        #expect(MurmurDictation.newPasteFailures(in: rows, after: 5).isEmpty)
    }
}
