import Foundation

/// One Claude Code hook call, as Continent's hook command forwards it.
public struct AgentHookEvent: Sendable, Equatable {
    public var sessionID: String
    public var eventName: String
    public var cwd: String
    public var toolName: String?
    /// The tool's arguments, re-encoded as JSON so the event stays Sendable.
    public var toolInputJSON: Data?
    public var notificationType: String?
    public var message: String?
    /// The app the agent runs in (Terminal, iTerm, VS Code), when the hook could tell.
    public var hostBundleID: String?
    /// True when the tool failed (PostToolUseFailure).
    public var failed: Bool

    public init(sessionID: String, eventName: String, cwd: String, toolName: String? = nil, toolInputJSON: Data? = nil,
                notificationType: String? = nil, message: String? = nil, hostBundleID: String? = nil, failed: Bool = false) {
        self.sessionID = sessionID
        self.eventName = eventName
        self.cwd = cwd
        self.toolName = toolName
        self.toolInputJSON = toolInputJSON
        self.notificationType = notificationType
        self.message = message
        self.hostBundleID = hostBundleID
        self.failed = failed
    }

    /// Parses the JSON Claude Code writes to a hook's standard input, plus the
    /// `continent_host_bundle_id` field Continent's hook command adds.
    public static func parse(_ data: Data) throws -> AgentHookEvent {
        guard let object = try? JSONSerialization.jsonObject(with: data), let json = object as? [String: Any] else {
            throw AgentHookError.malformed("not a JSON object")
        }
        guard let session = json["session_id"] as? String, let event = json["hook_event_name"] as? String else {
            throw AgentHookError.malformed("missing session_id or hook_event_name")
        }
        let input = json["tool_input"].flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        return AgentHookEvent(
            sessionID: session,
            eventName: event,
            cwd: json["cwd"] as? String ?? "",
            toolName: json["tool_name"] as? String,
            toolInputJSON: input,
            notificationType: json["notification_type"] as? String,
            message: json["message"] as? String,
            hostBundleID: json["continent_host_bundle_id"] as? String,
            failed: event == "PostToolUseFailure"
        )
    }

    public var toolInput: [String: Any] {
        guard let toolInputJSON, let object = try? JSONSerialization.jsonObject(with: toolInputJSON) else { return [:] }
        return object as? [String: Any] ?? [:]
    }

    /// The argument that says what the tool is doing: a command, a file, a pattern, a URL.
    public var toolDetail: String {
        let input = toolInput
        for key in ["command", "file_path", "notebook_path", "path", "pattern", "url", "query", "description", "prompt"] {
            if let value = input[key] as? String, !value.isEmpty { return value }
        }
        return ""
    }

    /// The project's folder name.
    public var project: String {
        cwd.isEmpty ? "Claude Code" : (cwd as NSString).lastPathComponent
    }

    /// Lines added and removed by a file edit. Counted from the edit itself, never guessed.
    public var lineChanges: (added: Int, removed: Int) {
        let input = toolInput
        func lines(_ text: Any?) -> Int {
            guard let text = text as? String, !text.isEmpty else { return 0 }
            return text.split(separator: "\n", omittingEmptySubsequences: false).count
        }
        switch toolName {
        case "Edit":
            return (lines(input["new_string"]), lines(input["old_string"]))
        case "MultiEdit":
            let edits = input["edits"] as? [[String: Any]] ?? []
            return edits.reduce((0, 0)) { ($0.0 + lines($1["new_string"]), $0.1 + lines($1["old_string"])) }
        case "Write":
            return (lines(input["content"]), 0)
        default:
            return (0, 0)
        }
    }
}

public enum AgentHookError: LocalizedError, Equatable {
    case malformed(String)
    case settingsUnreadable(String)

    public var errorDescription: String? {
        switch self {
        case .malformed(let detail): "Claude Code sent a hook event Continent couldn't read: \(detail)"
        case .settingsUnreadable(let detail): "Couldn't read Claude Code's settings: \(detail)"
        }
    }
}

/// One Claude Code session as the island shows it.
public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum State: String, Equatable, Sendable {
        case working, waitingForApproval, waitingForInput, finished, failed
    }

    public struct Step: Equatable, Sendable {
        public var tool: String
        public var detail: String
        public var at: Date
    }

    public var id: String
    public var project: String
    public var state: State
    public var tool: String?
    public var detail: String
    public var linesAdded: Int
    public var linesRemoved: Int
    public var steps: [Step]
    public var startedAt: Date
    public var updatedAt: Date
    public var hostBundleID: String?

    public static let maximumSteps = 6
}

/// Follows Claude Code sessions from their hook events.
public struct AgentSessionTracker: Sendable {
    public private(set) var sessions: [String: AgentSession] = [:]
    /// Finished sessions drop off after this long.
    public static let finishedLifetime: TimeInterval = 120

    public init() {}

    public mutating func apply(_ event: AgentHookEvent, at now: Date) {
        if event.eventName == "SessionEnd" {
            sessions[event.sessionID] = nil
            return
        }
        var session = sessions[event.sessionID] ?? AgentSession(
            id: event.sessionID, project: event.project, state: .working, tool: nil, detail: "",
            linesAdded: 0, linesRemoved: 0, steps: [], startedAt: now, updatedAt: now, hostBundleID: event.hostBundleID
        )
        session.updatedAt = now
        if let host = event.hostBundleID { session.hostBundleID = host }
        if !event.cwd.isEmpty { session.project = event.project }

        switch event.eventName {
        case "SessionStart":
            session.state = .waitingForInput
        case "UserPromptSubmit":
            session.state = .working
            session.tool = nil
            session.detail = ""
        case "PreToolUse":
            session.state = .working
            session.tool = event.toolName
            session.detail = event.toolDetail
        case "PermissionRequest":
            session.state = .waitingForApproval
            session.tool = event.toolName
            session.detail = event.toolDetail
        case "PostToolUse", "PostToolUseFailure":
            session.state = event.failed ? .failed : .working
            let changes = event.lineChanges
            session.linesAdded += changes.added
            session.linesRemoved += changes.removed
            if let tool = event.toolName {
                session.steps.append(.init(tool: tool, detail: event.toolDetail, at: now))
                session.steps = Array(session.steps.suffix(AgentSession.maximumSteps))
            }
        case "Notification":
            if event.notificationType == "idle_prompt" { session.state = .waitingForInput }
        case "Stop":
            session.state = .finished
            session.tool = nil
        case "StopFailure":
            session.state = .failed
        default:
            break
        }
        sessions[event.sessionID] = session
    }

    /// The user answered a permission request in the island.
    public mutating func resolveApproval(sessionID: String, at now: Date) {
        guard var session = sessions[sessionID], session.state == .waitingForApproval else { return }
        session.state = .working
        session.updatedAt = now
        sessions[sessionID] = session
    }

    public mutating func dropStale(at now: Date) {
        sessions = sessions.filter { _, session in
            switch session.state {
            case .finished, .failed, .waitingForInput:
                return now.timeIntervalSince(session.updatedAt) < Self.finishedLifetime
            case .working, .waitingForApproval:
                // A session that went quiet for an hour was most likely closed without SessionEnd.
                return now.timeIntervalSince(session.updatedAt) < 3600
            }
        }
    }

    /// Newest first.
    public var ordered: [AgentSession] {
        sessions.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// What the closed island shows, or nil when there's nothing worth a seat.
    public var summary: AgentSummary? {
        let all = ordered
        guard let newest = all.first else { return nil }
        let state: AgentSummary.State
        if all.contains(where: { $0.state == .waitingForApproval }) {
            state = .waiting
        } else if all.contains(where: { $0.state == .working }) {
            state = .working
        } else if newest.state == .failed {
            state = .failed
        } else if newest.state == .finished {
            state = .finished
        } else {
            return nil
        }
        return AgentSummary(count: all.count, state: state, project: newest.project)
    }
}

/// The answer Continent prints for a PermissionRequest hook.
public enum AgentDecision: Equatable, Sendable {
    case allow
    case deny(reason: String)

    public var hookOutput: Data {
        let decision: [String: Any]
        switch self {
        case .allow: decision = ["behavior": "allow"]
        case .deny(let reason): decision = ["behavior": "deny", "message": reason]
        }
        let object: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
}

/// Adds and removes Continent's hooks in Claude Code's settings.json, leaving everything else
/// as it was. Continent's entries are recognized by the `--claude-hook` argument in their command.
public enum ClaudeHookInstaller {
    public static let marker = "--claude-hook"
    /// Events Continent listens to. Tool events take a matcher; the rest don't.
    public static let toolEvents = ["PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest"]
    public static let otherEvents = ["SessionStart", "UserPromptSubmit", "Notification", "Stop", "StopFailure", "SessionEnd"]
    /// Seconds Claude Code lets the permission hook wait for an answer in the island.
    public static let permissionTimeout = 60

    public static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    /// Why hooks shouldn't point at this copy of Continent, or nil when they can. Claude Code
    /// runs the hook on every tool call, so it must be a copy that only changes when the user
    /// installs it: one in an Applications folder, never a build folder a rebuild replaces.
    public static func refusalReason(executable: String, home: String = NSHomeDirectory()) -> String? {
        let path = (executable as NSString).standardizingPath
        let allowed = ["/Applications/", (home as NSString).appendingPathComponent("Applications") + "/"]
        if path.contains("/build/") || path.contains("/.build/") || !allowed.contains(where: path.hasPrefix) {
            return "Move Continent.app to your Applications folder and open it from there, then add the hooks. "
                + "Claude Code runs the hook on every tool call, so it shouldn't point at a copy that a rebuild "
                + "or another app can replace (this one is at \(path))."
        }
        return nil
    }

    public static func command(executable: String) -> String {
        "'\(executable.replacingOccurrences(of: "'", with: "'\\''"))' \(marker)"
    }

    public static func isInstalled(in settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { groups in
            (groups as? [[String: Any]] ?? []).contains(where: isOurs)
        }
    }

    /// The settings with Continent's hooks added (any older copy of them replaced).
    public static func installing(into settings: [String: Any], executable: String) -> [String: Any] {
        var result = removing(from: settings)
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        let command = command(executable: executable)
        for event in toolEvents + otherEvents {
            var handler: [String: Any] = ["type": "command", "command": command]
            if event == "PermissionRequest" { handler["timeout"] = permissionTimeout + 5 }
            var group: [String: Any] = ["hooks": [handler]]
            if toolEvents.contains(event) { group["matcher"] = "*" }
            var groups = hooks[event] as? [[String: Any]] ?? []
            groups.append(group)
            hooks[event] = groups
        }
        result["hooks"] = hooks
        return result
    }

    /// The settings with every Continent hook taken out. Other hooks are kept.
    public static func removing(from settings: [String: Any]) -> [String: Any] {
        var result = settings
        guard var hooks = result["hooks"] as? [String: Any] else { return result }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var kept: [[String: Any]] = []
            for var group in groups {
                let handlers = (group["hooks"] as? [[String: Any]] ?? []).filter { !isOurHandler($0) }
                if handlers.isEmpty && !(group["hooks"] as? [[String: Any]] ?? []).isEmpty { continue }
                group["hooks"] = handlers
                kept.append(group)
            }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        result["hooks"] = hooks.isEmpty ? nil : hooks
        return result
    }

    static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains(where: isOurHandler)
    }

    static func isOurHandler(_ handler: [String: Any]) -> Bool {
        (handler["command"] as? String)?.contains(marker) == true
    }

    public static func parse(_ data: Data) throws -> [String: Any] {
        if data.isEmpty { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data), let settings = object as? [String: Any] else {
            throw AgentHookError.settingsUnreadable("settings.json isn't a JSON object")
        }
        return settings
    }

    public static func encode(_ settings: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
