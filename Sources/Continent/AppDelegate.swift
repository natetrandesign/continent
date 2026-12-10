import AppKit
import ContinentCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = TrayStore()
    private let settings = AppSettings()
    private let activities = ActivityCenter()
    private let nowPlaying = NowPlayingStore()
    private var islands: IslandManager!
    private var monitors: ActivityMonitors!
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        islands = IslandManager(
            store: store,
            settings: settings,
            activities: activities,
            nowPlaying: nowPlaying,
            openSettings: { [weak self] in self?.showSettings() }
        )
        monitors = ActivityMonitors(
            settings: settings,
            activities: activities,
            nowPlaying: nowPlaying,
            reportError: { [weak self] message in
                NSLog("Continent: \(message)")
                self?.islands.showError(message)
            }
        )
        settingsWindow = SettingsWindowController(
            settings: settings,
            store: store,
            onDisplaysChanged: { [weak self] in self?.islands.rebuild() },
            onActivitiesChanged: { [weak self] in self?.monitors.apply() }
        )
        islands.rebuild()
        monitors.apply()
        setUpStatusItem()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func screensChanged() {
        islands.rebuild()
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "Continent"
        ) else {
            fatalError("SF Symbol rectangle.topthird.inset.filled is missing on this macOS version")
        }
        statusItem.button?.image = image

        let menu = NSMenu()
        menu.addItem(item("Show tray", #selector(showTray)))
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Clear tray", #selector(clearTray)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: "Quit Continent",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showTray() {
        guard !islands.showTrayOnPrimaryDisplay() else { return }
        // Only happens when no display has a notch and notch-less islands are turned off.
        let alert = NSAlert()
        alert.messageText = "No island to show"
        alert.informativeText = "None of your displays has a notch, and the island is turned off for displays without one. You can turn it on here or in Settings."
        alert.addButton(withTitle: "Turn On")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else {
            FocusReturn.giveBack()
            return
        }
        settings.showOnDisplaysWithoutNotch = true
        islands.rebuild()
        islands.showTrayOnPrimaryDisplay()
    }

    @objc func showSettings() {
        settingsWindow.show()
    }

    @objc private func clearTray() {
        store.clear()
    }
}
