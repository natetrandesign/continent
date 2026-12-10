import AppKit
import ContinentCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = TrayStore()
    private let settings = AppSettings()
    private var islands: IslandManager!
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        islands = IslandManager(
            store: store,
            settings: settings,
            openSettings: { [weak self] in self?.showSettings() }
        )
        settingsWindow = SettingsWindowController(
            settings: settings,
            store: store,
            onDisplaysChanged: { [weak self] in self?.islands.rebuild() }
        )
        islands.rebuild()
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
        islands.showTrayOnPrimaryDisplay()
    }

    @objc func showSettings() {
        settingsWindow.show()
    }

    @objc private func clearTray() {
        store.clear()
    }
}
