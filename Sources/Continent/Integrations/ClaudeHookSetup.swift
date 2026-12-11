import AppKit
import ContinentCore
import Foundation

/// Adds or removes Continent's hooks in ~/.claude/settings.json, only when the user clicks.
/// Shows exactly what changes first, and backs the file up before writing.
@MainActor
enum ClaudeHookSetup {
    static var executable: String? { Bundle.main.executablePath }

    static func isInstalled() -> Bool {
        guard let data = try? Data(contentsOf: ClaudeHookInstaller.settingsURL),
              let settings = try? ClaudeHookInstaller.parse(data) else { return false }
        return ClaudeHookInstaller.isInstalled(in: settings)
    }

    /// Returns an error message, or nil when done or cancelled.
    static func install() -> String? {
        guard let executable else { return "Couldn't find Continent's own executable." }
        if let reason = ClaudeHookInstaller.refusalReason(executable: executable) { return reason }
        let command = ClaudeHookInstaller.command(executable: executable)
        let events = (ClaudeHookInstaller.toolEvents + ClaudeHookInstaller.otherEvents).joined(separator: ", ")
        let alert = NSAlert()
        alert.messageText = "Add Continent's hooks to Claude Code?"
        alert.informativeText = """
            This adds one command hook to ~/.claude/settings.json for each of these events: \(events).

            Command: \(command)

            Your other settings and hooks stay as they are. A backup of the file is saved next to it first. \
            If Continent isn't running, the hook does nothing. Approvals unanswered after \
            \(ClaudeHookInstaller.permissionTimeout) seconds go back to the terminal.

            If you move Continent.app, add the hooks again so the path stays right.
            """
        alert.addButton(withTitle: "Add Hooks")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return rewrite { ClaudeHookInstaller.installing(into: $0, executable: executable) }
    }

    static func remove() -> String? {
        rewrite { ClaudeHookInstaller.removing(from: $0) }
    }

    private static func rewrite(_ change: ([String: Any]) -> [String: Any]) -> String? {
        let url = ClaudeHookInstaller.settingsURL
        let fm = FileManager.default
        do {
            let exists = fm.fileExists(atPath: url.path)
            let data = exists ? try Data(contentsOf: url) : Data()
            let settings = try ClaudeHookInstaller.parse(data)
            if exists {
                let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
                    .replacingOccurrences(of: ":", with: "")
                let backup = url.deletingLastPathComponent().appendingPathComponent("settings.json.continent-backup-\(stamp)")
                try data.write(to: backup, options: .withoutOverwriting)
            } else {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            try ClaudeHookInstaller.encode(change(settings)).write(to: url, options: .atomic)
            return nil
        } catch {
            return "Couldn't update ~/.claude/settings.json: \(error.localizedDescription)"
        }
    }
}
