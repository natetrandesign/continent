import Foundation
import SQLite3

/// One dictation from Murmur's history.
public struct MurmurDictation: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var createdAt: Date?
    public var text: String
    /// The app the words were pasted into.
    public var targetApp: String?
    /// Murmur's own status, such as "pasted" or "paste_failed".
    public var status: String?

    public init(id: Int64, createdAt: Date?, text: String, targetApp: String?, status: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.text = text
        self.targetApp = targetApp
        self.status = status
    }

    public static let pasteFailedStatus = "paste_failed"

    /// Murmur couldn't paste it into the app.
    public var pasteFailed: Bool { status == Self.pasteFailedStatus }

    /// Failed pastes newer than `lastSeenID`, oldest first. Nil `lastSeenID` means the history
    /// was just read for the first time: nothing counts as new.
    public static func newPasteFailures(in rows: [MurmurDictation], after lastSeenID: Int64?) -> [MurmurDictation] {
        guard let lastSeenID else { return [] }
        return rows.filter { $0.id > lastSeenID && $0.pasteFailed }.sorted { $0.id < $1.id }
    }
}

public enum MurmurHistoryError: LocalizedError, Equatable, Sendable {
    case notInstalled
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled: "Murmur's history isn't on this Mac yet. Dictate something with Murmur first."
        case .unreadable(let detail): "Couldn't read Murmur's history: \(detail)"
        }
    }
}

/// Reads Murmur's transcript history straight from its SQLite file, query-only. Continent never
/// writes to it. Dictations Murmur filtered out as phantoms are skipped, as Murmur's own
/// history window does.
public struct MurmurHistory: Sendable {
    public let database: URL

    public static var defaultDatabase: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Murmur/history.sqlite3")
    }

    public init(database: URL = MurmurHistory.defaultDatabase) {
        self.database = database
    }

    /// Changes whenever Murmur commits (new dictation, status change, delete). Cheap: file stamps only.
    /// Uses stat() directly: URL resource values are cached and would never change.
    public func changeToken() -> String {
        [database.path, database.path + "-wal"].map { path in
            var info = stat()
            guard stat(path, &info) == 0 else { return "-" }  // the WAL comes and goes with checkpoints
            return "\(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec):\(info.st_size)"
        }.joined(separator: "|")
    }

    /// How many dictations the history window would list.
    public func count() throws -> Int {
        let db = try open()
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        let query = "SELECT COUNT(*) FROM dictations WHERE status != 'filtered' AND text != ''"
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else {
            throw MurmurHistoryError.unreadable(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw MurmurHistoryError.unreadable(String(cString: sqlite3_errmsg(db)))
        }
        return Int(sqlite3_column_int64(statement, 0))
    }

    /// Murmur keeps the history in WAL mode and closes it after each write, which removes the
    /// -wal and -shm files. A SQLITE_OPEN_READONLY connection can't recreate them and fails with
    /// "unable to open database file", so open read-write (never create) and make the connection
    /// query-only: SQLite then refuses any change to the data.
    private func open() throws -> OpaquePointer {
        guard FileManager.default.fileExists(atPath: database.path) else { throw MurmurHistoryError.notInstalled }
        var db: OpaquePointer?
        guard sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "can't open"
            sqlite3_close(db)
            throw MurmurHistoryError.unreadable(message)
        }
        // Apple's SQLite keeps the WAL file after the last close; remove it, as Murmur does.
        var persistWAL: Int32 = 0
        sqlite3_file_control(db, "main", SQLITE_FCNTL_PERSIST_WAL, &persistWAL)
        guard sqlite3_exec(db, "PRAGMA query_only = ON", nil, nil, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(db))
            sqlite3_close(db)
            throw MurmurHistoryError.unreadable(message)
        }
        sqlite3_busy_timeout(db, 2000)
        return db
    }

    /// Newest first. `search` matches anywhere in the text, ignoring case.
    public func recent(limit: Int, search: String = "") throws -> [MurmurDictation] {
        let db = try open()
        defer { sqlite3_close(db) }

        let query = """
            SELECT id, created_at, text, target_app, status FROM dictations
            WHERE status != 'filtered' AND text != '' AND (?1 = '' OR text LIKE '%' || ?1 || '%')
            ORDER BY id DESC LIMIT ?2
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else {
            throw MurmurHistoryError.unreadable(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, search.trimmingCharacters(in: .whitespaces), -1, transient)
        sqlite3_bind_int(statement, 2, Int32(limit))

        var rows: [MurmurDictation] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw MurmurHistoryError.unreadable(String(cString: sqlite3_errmsg(db))) }
            rows.append(MurmurDictation(
                id: sqlite3_column_int64(statement, 0),
                createdAt: Self.text(statement, 1).flatMap(Self.parseDate),
                text: Self.text(statement, 2) ?? "",
                targetApp: Self.text(statement, 3),
                status: Self.text(statement, 4)
            ))
        }
        return rows
    }

    private static func text(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }

    /// Murmur stores local time without a zone: "2026-12-10T16:05:10".
    static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: text)
    }
}
