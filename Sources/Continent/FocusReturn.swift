import AppKit

/// Gives keyboard focus back to the app the user was in.
///
/// The island is a non-activating panel, but a few things still make Continent the active
/// app: a file drag reaching the island, the folder picker, an alert. Without this, the
/// user's next keystrokes would go to Continent instead of the app they were working in.
@MainActor
enum FocusReturn {
    private static var lastOtherApp: NSRunningApplication?
    private static var observer: NSObjectProtocol?

    /// Starts remembering the most recent app that wasn't Continent.
    static func start() {
        guard observer == nil else { return }
        let me = NSRunningApplication.current
        if let front = NSWorkspace.shared.frontmostApplication, front != me {
            lastOtherApp = front
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app, app != me { lastOtherApp = app }
            }
        }
    }

    /// Reactivates the previous app if Continent is active with nothing of its own open.
    /// Leaves focus alone while Settings, an alert or a file picker is showing.
    static func giveBack() {
        guard NSApp.isActive, NSApp.modalWindow == nil else { return }
        let ownWindowOpen = NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
        guard !ownWindowOpen, let app = lastOtherApp, !app.isTerminated else { return }
        app.activate()
    }
}
