import AppKit
import ContinentCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let store = TrayStore()
    private let settings = AppSettings()
    private let activities = ActivityCenter()
    private let nowPlaying = NowPlayingStore()
    private var shelf: ShelfServices!
    private var islands: IslandManager!
    private var monitors: ActivityMonitors!
    private var trackedFolders: TrackedFolders!
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController!
    private lazy var floatingPlayer = FloatingPlayerController(
        store: nowPlaying, settings: settings, openSettings: { [weak self] in self?.showSettings() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        shelf = ShelfServices(settings: settings, activities: activities)
        islands = IslandManager(
            store: store,
            settings: settings,
            activities: activities,
            nowPlaying: nowPlaying,
            shelf: shelf,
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
        trackedFolders = TrackedFolders(settings: settings, store: store, reportError: { [weak self] message in
            NSLog("Continent: \(message)")
            self?.islands.showError(message)
        })
        settingsWindow = SettingsWindowController(
            settings: settings,
            store: store,
            shelf: shelf,
            onDisplaysChanged: { [weak self] in self?.islands.rebuild() },
            onActivitiesChanged: { [weak self] in self?.monitors.apply() }
        )
        islands.rebuild()
        postHeadsUps()
        monitors.apply()
        trackedFolders.start()
        shelf.apply()
        setUpStatusItem()
        do {
            try HotKeys.registerShelfShortcut { [weak self] in self?.showShelf() }
        } catch {
            NSLog("Continent: \(error.localizedDescription)")
            islands.showError(error.localizedDescription)
        }
        do {
            try HotKeys.registerNewNoteShortcut { [weak self] in self?.newNote() }
        } catch {
            NSLog("Continent: \(error.localizedDescription)")
            islands.showError(error.localizedDescription)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        if CommandLine.arguments.contains("--show-floating-player") {
            floatingPlayer.show()
        }
    }

    /// Heads-ups in the closed island for the tray, AI plan limits and Murmur.
    private func postHeadsUps() {
        store.onAdd = { [weak self] added in
            // An open island already shows the new rows.
            guard let self, let first = added.first, !self.islands.isAnyOpen else { return }
            self.activities.post(.trayAdded(firstName: first.url.lastPathComponent, count: added.count), duration: 4)
        }
        shelf.aiUsage.onLoaded = { [weak self] usages in
            guard let self else { return }
            let lows = usages.compactMap { usage in usage.lowWindow.map { (usage.provider, $0.leftPercent) } }
            if let lowest = lows.min(by: { $0.1 < $1.1 }) {
                self.activities.post(.usageLow(provider: lowest.0, leftPercent: Int(lowest.1.rounded())))
            } else {
                self.activities.dismiss(.usageLow)
            }
        }
        shelf.murmur.onPasteFailed = { [weak self] dictation in
            self?.activities.post(.pasteFailed(text: dictation.text), duration: 8)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        floatingPlayer.show()
        return false
    }

    @objc private func screensChanged() {
        islands.rebuild()
        floatingPlayer.restoreVisiblePosition()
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
        let shelfItem = item("Show shelf", #selector(showShelf), key: "v")
        shelfItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(shelfItem)
        let noteItem = item("New note", #selector(newNote), key: "n")
        noteItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(noteItem)
        menu.addItem(item("Show floating player", #selector(toggleFloatingPlayer)))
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
        show(.tray)
    }

    @objc private func showShelf() {
        show(.shelf)
    }

    @objc private func newNote() {
        shelf.notes.newNote()
        show(.notes)
    }

    @objc private func toggleFloatingPlayer() {
        if floatingPlayer.isVisible {
            floatingPlayer.hide()
        } else {
            floatingPlayer.show()
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleFloatingPlayer) {
            menuItem.title = floatingPlayer.isVisible ? "Hide floating player" : "Show floating player"
        }
        return true
    }

    private func show(_ page: IslandPage) {
        guard !islands.showOnPrimaryDisplay(page) else { return }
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
        islands.showOnPrimaryDisplay(page)
    }

    @objc func showSettings() {
        settingsWindow.show()
    }

    @objc private func clearTray() {
        store.clear()
    }
}
