import AppKit

// Top-level code runs on the main thread; tell the compiler so.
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
