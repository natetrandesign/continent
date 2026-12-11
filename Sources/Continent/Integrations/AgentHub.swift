import AppKit
import ContinentCore
import Foundation
import Observation

/// Where Continent listens for its Claude Code hook command. Only this user can open it.
enum AgentSocket {
    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Continent/agents.sock")
    }

    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in bytes.enumerated() { buffer[index] = byte }
        }
        return address
    }
}

/// Runs when Claude Code calls `Continent --claude-hook`: forwards the hook event to the running
/// app and, for a permission request, prints the answer given in the island. If Continent isn't
/// running, it prints nothing and Claude Code carries on as if there were no hook.
enum AgentHookClient {
    static func run() -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard var json = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else {
            FileHandle.standardError.write(Data("Continent: the hook input wasn't JSON.\n".utf8))
            exit(1)
        }
        // The app the agent runs in, so clicking its row can bring that window forward.
        if let host = ProcessInfo.processInfo.environment["__CFBundleIdentifier"] {
            json["continent_host_bundle_id"] = host
        }
        let event = json["hook_event_name"] as? String
        guard let payload = try? JSONSerialization.data(withJSONObject: json) else { exit(1) }

        let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketFD >= 0, var address = AgentSocket.address(AgentSocket.url.path) else { exit(0) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(socketFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        // Not running: no opinion.
        guard connected == 0 else { exit(0) }
        var message = payload
        message.append(0x0A)
        _ = message.withUnsafeBytes { write(socketFD, $0.baseAddress, $0.count) }
        shutdown(socketFD, SHUT_WR)
        guard event == "PermissionRequest" else {
            close(socketFD)
            exit(0)
        }
        var answer = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(socketFD, &buffer, buffer.count)
            if count <= 0 { break }
            answer.append(buffer, count: count)
        }
        close(socketFD)
        if !answer.isEmpty { FileHandle.standardOutput.write(answer) }
        exit(0)
    }
}

/// Counts connections being read, across the listener queue and the readers.
private final class ConnectionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var open = 0
    let limit: Int

    init(limit: Int) { self.limit = limit }

    func enter() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard open < limit else { return false }
        open += 1
        return true
    }

    func leave() {
        lock.lock(); defer { lock.unlock() }
        open -= 1
    }
}

/// Listens for hook events, keeps the session list, and holds permission requests until they're
/// answered in the island or time out (then Claude Code asks in the terminal as usual).
@MainActor
@Observable
final class AgentHub {
    private(set) var tracker = AgentSessionTracker()
    private(set) var pending: [AgentApprovalRequest] = []
    private(set) var errorMessage: String?
    /// When the newest request appeared, for the misclick guard on its buttons.
    private(set) var pendingShownAt = Date.distantPast

    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private var listenFD: Int32 = -1
    @ObservationIgnored private var listenSource: DispatchSourceRead?
    @ObservationIgnored private var waiting: [String: Int32] = [:]
    @ObservationIgnored private var cleanup: Timer?
    @ObservationIgnored private let queue = DispatchQueue(label: "continent.agents")

    /// Approve and Deny ignore clicks this soon after a request appears.
    static let settleDelay: TimeInterval = 0.6
    /// Any process running as this user can connect, so a flood of connections or huge
    /// messages is refused rather than read.
    static let maximumConnections = 16
    nonisolated static let maximumMessageBytes = 256 * 1024
    /// More waiting approvals than this go straight back to the terminal.
    static let maximumPending = 8
    static let approvalTimeout: TimeInterval = TimeInterval(ClaudeHookInstaller.permissionTimeout)

    var isRunning: Bool { listenSource != nil }
    var sessions: [AgentSession] { tracker.ordered }

    init(activities: ActivityCenter) {
        self.activities = activities
    }

    func setActive(_ active: Bool) {
        active ? start() : stop()
    }

    private func start() {
        guard !isRunning else { return }
        let path = AgentSocket.url.path
        do {
            try FileManager.default.createDirectory(at: AgentSocket.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            errorMessage = "Couldn't make Continent's support folder: \(error.localizedDescription)"
            return
        }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var address = AgentSocket.address(path) else {
            errorMessage = "Couldn't open the agent socket (error \(errno))."
            return
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            errorMessage = "Couldn't listen for Claude Code (error \(errno))."
            close(fd)
            return
        }
        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        let gate = ConnectionGate(limit: Self.maximumConnections)
        source.setEventHandler { [weak self] in
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            guard gate.enter() else {
                close(client)
                return
            }
            Self.readMessage(client) { data in
                gate.leave()
                Task { @MainActor in
                    guard let data else {
                        close(client)
                        self?.errorMessage = "Ignored a Claude Code hook message over \(Self.maximumMessageBytes / 1024) KB."
                        return
                    }
                    self?.received(data, from: client)
                }
            }
        }
        source.setCancelHandler {
            close(fd)
            unlink(path)
        }
        source.resume()
        listenSource = source
        errorMessage = nil
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tidy() }
        }
        RunLoop.main.add(timer, forMode: .common)
        cleanup = timer
    }

    private func stop() {
        listenSource?.cancel()
        listenSource = nil
        cleanup?.invalidate()
        cleanup = nil
        for fd in waiting.values { close(fd) }
        waiting = [:]
        pending = []
        tracker = AgentSessionTracker()
        activities.dismiss(.agentApproval)
        activities.dismiss(.agentRunning)
    }

    /// Reads until the hook command closes its side. Off the main thread. Delivers nil for a
    /// message over the size limit.
    nonisolated private static func readMessage(_ fd: Int32, then deliver: @escaping @Sendable (Data?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var timeout = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = read(fd, &buffer, buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
                if data.count > maximumMessageBytes {
                    deliver(nil)
                    return
                }
            }
            deliver(data)
        }
    }

    private func received(_ data: Data, from client: Int32) {
        let event: AgentHookEvent
        do {
            event = try AgentHookEvent.parse(data)
        } catch {
            errorMessage = error.localizedDescription
            close(client)
            return
        }
        tracker.apply(event, at: Date())
        if event.eventName == "PermissionRequest" && pending.count >= Self.maximumPending {
            // Too many waiting: let Claude Code ask in the terminal.
            close(client)
        } else if event.eventName == "PermissionRequest" {
            let request = AgentApprovalRequest(
                id: UUID().uuidString, sessionID: event.sessionID, agent: "Claude Code",
                project: event.project, toolName: event.toolName ?? "a tool", detail: event.toolDetail
            )
            waiting[request.id] = client
            pending.append(request)
            pendingShownAt = Date()
            activities.post(.agentApproval(request))
            let id = request.id
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.approvalTimeout) { [weak self] in
                MainActor.assumeIsolated { self?.expire(id) }
            }
        } else {
            close(client)
            // Answered in the terminal instead: a tool ran, or the turn ended.
            if ["PostToolUse", "PostToolUseFailure", "Stop", "UserPromptSubmit", "SessionEnd"].contains(event.eventName) {
                for request in pending where request.sessionID == event.sessionID { expire(request.id) }
            }
        }
        publishSummary()
    }

    /// Approve or deny from the island. Ignored during the settle delay after a request appears.
    func decide(_ id: String, _ decision: AgentDecision) {
        guard Date().timeIntervalSince(pendingShownAt) >= Self.settleDelay else { return }
        guard let fd = waiting.removeValue(forKey: id), let request = pending.first(where: { $0.id == id }) else { return }
        let output = decision.hookOutput
        _ = output.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        close(fd)
        pending.removeAll { $0.id == id }
        tracker.resolveApproval(sessionID: request.sessionID, at: Date())
        publishSummary()
    }

    /// No answer in time: hand the question back to the terminal.
    private func expire(_ id: String) {
        if let fd = waiting.removeValue(forKey: id) { close(fd) }
        pending.removeAll { $0.id == id }
        publishSummary()
    }

    private func tidy() {
        tracker.dropStale(at: Date())
        publishSummary()
    }

    private func publishSummary() {
        if let request = pending.last {
            activities.post(.agentApproval(request))
        } else {
            activities.dismiss(.agentApproval)
        }
        if let summary = tracker.summary {
            activities.post(.agentRunning(summary))
        } else {
            activities.dismiss(.agentRunning)
        }
    }

    #if DEBUG
    func showForPreview(events: [AgentHookEvent], pending: [AgentApprovalRequest]) {
        let start = Date()
        for (index, event) in events.enumerated() { tracker.apply(event, at: start.addingTimeInterval(Double(index))) }
        self.pending = pending
    }
    #endif

    /// Brings forward the app the session runs in (Terminal, iTerm, an editor).
    func showHost(of session: AgentSession) {
        guard let id = session.hostBundleID,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return }
        app.activate()
    }
}
