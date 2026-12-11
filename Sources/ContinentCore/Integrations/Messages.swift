import Foundation
import SQLite3

/// One row from the Messages app's database.
public struct MessageRow: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var chatGUID: String
    /// The other person's phone number or email. Nil for messages you sent.
    public var handle: String?
    public var text: String?
    public var isFromMe: Bool
    public var date: Date
    public var hasAttachments: Bool
    /// Non-zero for tapbacks and other reactions to an earlier message.
    public var associatedType: Int
    public var groupName: String?
    public var isGroup: Bool

    public init(id: Int64, chatGUID: String, handle: String?, text: String?, isFromMe: Bool, date: Date,
                hasAttachments: Bool, associatedType: Int = 0, groupName: String? = nil, isGroup: Bool = false) {
        self.id = id
        self.chatGUID = chatGUID
        self.handle = handle
        self.text = text
        self.isFromMe = isFromMe
        self.date = date
        self.hasAttachments = hasAttachments
        self.associatedType = associatedType
        self.groupName = groupName
        self.isGroup = isGroup
    }

    public var isReaction: Bool { associatedType != 0 }

    /// What the island shows for the message body.
    public var displayText: String {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return hasAttachments ? "Attachment" : "Message"
    }
}

public enum MessagesError: LocalizedError, Equatable {
    /// macOS blocks the database until Continent has Full Disk Access.
    case needsFullDiskAccess
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .needsFullDiskAccess:
            "Continent needs Full Disk Access to read new messages. Turn it on in System Settings, Privacy & Security, Full Disk Access."
        case .unreadable(let detail): "Couldn't read Messages: \(detail)"
        }
    }
}

/// Reads the Messages app's database (`~/Library/Messages/chat.db`) read-only. Continent never
/// writes to it, never keeps message text anywhere, and never logs it.
public struct MessagesDatabase: Sendable {
    public let url: URL

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages/chat.db")
    }

    public init(url: URL = MessagesDatabase.defaultURL) {
        self.url = url
    }

    /// The newest message's row number, to start watching from.
    public func latestRowID() throws -> Int64 {
        try withDatabase { db in
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT IFNULL(MAX(ROWID), 0) FROM message", -1, &statement, nil) == SQLITE_OK else {
                throw MessagesError.unreadable(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(statement) }
            guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
            return sqlite3_column_int64(statement, 0)
        }
    }

    /// Messages newer than `rowID`, oldest first, at most `limit`.
    public func messages(after rowID: Int64, limit: Int = 50) throws -> [MessageRow] {
        try query(where: "m.ROWID > ?1", bind: { sqlite3_bind_int64($0, 1, rowID) }, order: "m.ROWID ASC", limit: limit)
    }

    /// The last `count` messages of a chat, oldest first, reactions left out.
    public func thread(chatGUID: String, count: Int = 3) throws -> [MessageRow] {
        let rows = try query(
            where: "c.guid = ?1 AND m.associated_message_type = 0",
            bind: { statement in
                _ = chatGUID.withCString { sqlite3_bind_text(statement, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            },
            order: "m.ROWID DESC",
            limit: count
        )
        return rows.reversed()
    }

    private func query(where condition: String, bind: (OpaquePointer?) -> Void, order: String, limit: Int) throws -> [MessageRow] {
        try withDatabase { db in
            let sql = """
                SELECT m.ROWID, c.guid, h.id, m.text, m.attributedBody, m.is_from_me, m.date,
                       m.cache_has_attachments, m.associated_message_type, c.display_name, c.style
                FROM message m
                JOIN chat_message_join cmj ON cmj.message_id = m.ROWID
                JOIN chat c ON c.ROWID = cmj.chat_id
                LEFT JOIN handle h ON h.ROWID = m.handle_id
                WHERE \(condition)
                ORDER BY \(order)
                LIMIT \(max(1, limit))
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                throw MessagesError.unreadable(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(statement) }
            bind(statement)
            var rows: [MessageRow] = []
            while true {
                let step = sqlite3_step(statement)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else { throw MessagesError.unreadable(String(cString: sqlite3_errmsg(db))) }
                let text = Self.string(statement, 3) ?? Self.blob(statement, 4).flatMap(Self.decodeAttributedBody)
                let style = sqlite3_column_int(statement, 10)
                rows.append(MessageRow(
                    id: sqlite3_column_int64(statement, 0),
                    chatGUID: Self.string(statement, 1) ?? "",
                    handle: Self.string(statement, 2),
                    text: text,
                    isFromMe: sqlite3_column_int(statement, 5) != 0,
                    date: Self.appleDate(sqlite3_column_int64(statement, 6)),
                    hasAttachments: sqlite3_column_int(statement, 7) != 0,
                    associatedType: Int(sqlite3_column_int(statement, 8)),
                    groupName: Self.string(statement, 9).flatMap { $0.isEmpty ? nil : $0 },
                    // Messages marks group chats with style 43, one-to-one chats with 45.
                    isGroup: style == 43
                ))
            }
            return rows
        }
    }

    private func withDatabase<T>(_ body: (OpaquePointer?) throws -> T) throws -> T {
        var db: OpaquePointer?
        let opened = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard opened == SQLITE_OK else {
            // SQLITE_AUTH from the OS privacy check, or a plain "unable to open".
            if opened == SQLITE_AUTH || opened == SQLITE_CANTOPEN || opened == SQLITE_PERM {
                if FileManager.default.fileExists(atPath: url.path) { throw MessagesError.needsFullDiskAccess }
            }
            throw MessagesError.unreadable(db.map { String(cString: sqlite3_errmsg($0)) } ?? "error \(opened)")
        }
        sqlite3_busy_timeout(db, 500)
        return try body(db)
    }

    private static func string(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: pointer)
    }

    private static func blob(_ statement: OpaquePointer?, _ column: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(statement, column) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }

    /// Messages stores dates as nanoseconds since 2001-01-01 (older databases: seconds).
    public static func appleDate(_ raw: Int64) -> Date {
        let seconds = raw > 1_000_000_000_000 ? Double(raw) / 1_000_000_000 : Double(raw)
        return Date(timeIntervalSinceReferenceDate: seconds)
    }

    /// Recent macOS versions leave `text` empty and keep the words in `attributedBody`,
    /// an NSAttributedString in the old NSArchiver format.
    public static func decodeAttributedBody(_ data: Data) -> String? {
        guard !data.isEmpty, let object = NSUnarchiver.unarchiveObject(with: data) else { return nil }
        if let attributed = object as? NSAttributedString { return attributed.string }
        if let string = object as? String { return string }
        return nil
    }
}

/// Finds a sign-in code in a message, for a one-click copy.
public enum VerificationCode {
    /// A 4 to 8 digit number in a message that mentions a code. Nil otherwise.
    public static func find(in text: String) -> String? {
        let lowered = text.lowercased()
        let mentionsCode = ["code", "verification", "passcode", "one-time", "otp", "2fa", "pin"].contains { lowered.contains($0) }
        guard mentionsCode else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\d-])(\d{4,8}|\d{3}[- ]\d{3})(?![\d-])"#) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), let found = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return text[found].filter(\.isNumber)
    }
}
