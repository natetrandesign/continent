import AppKit

// Top-level code runs on the main thread; tell the compiler so.
// Claude Code runs this binary as a hook: forward the event and exit, with no app or UI.
if CommandLine.arguments.contains("--claude-hook") {
    AgentHookClient.run()
}

MainActor.assumeIsolated {
    #if DEBUG
    PreviewRenderer.runIfRequested()
    #endif
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // Menu bar app: no Dock icon, no main menu.
    app.setActivationPolicy(.accessory)
    app.run()
}
