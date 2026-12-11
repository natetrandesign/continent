import Foundation
import SQLite3

/// One dictation from Murmur's history.
public struct MurmurDictation: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var createdAt: Date?
    public var text: String
    /// The app the words were pasted into.
    public var targetApp: String?

    public init(id: Int64, createdAt: Date?, text: String, targetApp: String?) {
        self.id = id
        self.createdAt = createdAt
        self.text = text
        self.targetApp = targetApp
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

/// Reads Murmur's transcript history straight from its SQLite file, read-only. Continent never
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

    /// Newest first. `search` matches anywhere in the text, ignoring case.
    public func recent(limit: Int, search: String = "") throws -> [MurmurDictation] {
        guard FileManager.default.fileExists(atPath: database.path) else { throw MurmurHistoryError.notInstalled }
        var db: OpaquePointer?
        guard sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "can't open"
            sqlite3_close(db)
            throw MurmurHistoryError.unreadable(message)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 2000)

        let query = """
            SELECT id, created_at, text, target_app FROM dictations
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
                targetApp: Self.text(statement, 3)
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
