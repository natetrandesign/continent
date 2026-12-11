import AppKit
import ContinentCore
import SwiftUI

/// The open island's sections, in rail order.
enum IslandPage: CaseIterable {
    case tray
    case agents
    case murmur
    case shelf
    case music
    /// No tab: opened from the Notes card, the menu bar or the shortcut.
    case notes
}

@MainActor
@Observable
final class IslandModel {
    let layout: IslandLayout
    let settings: AppSettings
    /// Shared by every display's island.
    let shelf: ShelfServices
    var page: IslandPage = .tray
    /// Shared by every display's island.
    let activities: ActivityCenter
    let nowPlaying: NowPlayingStore
    var isExpanded = false
    var isDropTargeted = false
    /// The pinned folder a file drag is over, if any.
    var dropTargetFolder: URL?
    var errorMessage: String?
    /// Pinned folder tiles in SwiftUI global coordinates, for drops SwiftUI doesn't route.
    var pinnedTileFrames: [URL: CGRect] = [:]
    /// Tray item tiles in SwiftUI global coordinates, keyed by item id, for reordering.
    var itemTileFrames: [String: CGRect] = [:]

    init(layout: IslandLayout, settings: AppSettings, shelf: ShelfServices, activities: ActivityCenter, nowPlaying: NowPlayingStore) {
        self.layout = layout
        self.settings = settings
        self.shelf = shelf
        self.activities = activities
        self.nowPlaying = nowPlaying
    }
}

/// What the island's views can ask the app to do.
struct IslandActions {
    var pinFolder: () -> Void
    var openSettings: () -> Void
    var showError: (String) -> Void
    var media: (MediaController.Command, MediaSource) -> Void
    var showPage: (IslandPage) -> Void = { _ in }
    /// Notes needs the keyboard. Asked for only while it shows.
    var allowTyping: (Bool) -> Void = { _ in }
}

/// Owns one display's island window and decides when it opens and closes.
@MainActor
final class IslandController {
    enum PointerEvent {
        case moved
        case dragged(carryingFiles: Bool)
        case pressed
        case released
    }

    let screenFrame: CGRect
    private let layout: IslandLayout
    private let model: IslandModel
    private let store: TrayStore
    private let settings: AppSettings
    private let panel: IslandPanel
    private var pendingExpand: DispatchWorkItem?
    private var pendingCollapse: DispatchWorkItem?
    /// A press that began inside the open island (dragging a file out, opening a menu).
    private var pressStartedInside = false
    /// Opened from the menu bar: stay open until the pointer visits, or a click lands outside.
    private var heldOpen = false
    /// Menus of Continent's that are open (a tile's context menu). The first pointer move
    /// resets `pressStartedInside`, so this is what keeps the island under an open menu.
    private var openMenus = 0
    private var menuObservers: [NSObjectProtocol] = []

    /// The closed island as drawn right now (it grows for activities), plus a margin.
    /// Where files dragged in from Photos, Mail and similar apps are saved.
    private let receivedFilesFolder: URL

    private var hotZone: CGRect {
        IslandMetrics.collapsedRect(for: layout, presentation: CollapsedPresentation(model.activities.current))
            .insetBy(dx: -6, dy: -6)
    }
    private var openZone: CGRect { layout.expandedRect.insetBy(dx: -12, dy: -12) }

    init(
        layout: IslandLayout,
        screenFrame: CGRect,
        store: TrayStore,
        settings: AppSettings,
        shelf: ShelfServices,
        activities: ActivityCenter,
        nowPlaying: NowPlayingStore,
        receivedFilesFolder: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads", isDirectory: true),
        openSettings: @escaping () -> Void
    ) {
        self.receivedFilesFolder = receivedFilesFolder
        self.layout = layout
        self.screenFrame = screenFrame
        self.store = store
        self.settings = settings
        self.model = IslandModel(layout: layout, settings: settings, shelf: shelf, activities: activities, nowPlaying: nowPlaying)
        self.panel = IslandPanel(frame: layout.windowFrame)

        let actions = IslandActions(
            pinFolder: { [weak self] in self?.pinFolder() },
            openSettings: { [weak self] in
                self?.collapse()
                openSettings()
            },
            showError: { [weak self] message in self?.model.errorMessage = message },
            media: { [weak self] command, source in
                do {
                    try MediaController.send(command, to: source)
                } catch {
                    self?.model.errorMessage = error.localizedDescription
                }
            },
            showPage: { [weak self] page in self?.model.page = page },
            allowTyping: { [weak self] allow in self?.setTyping(allow) }
        )
        let host = IslandHostingView(rootView: IslandRootView(model: model, store: store, actions: actions))
        host.acceptDrops(target: self)
        // Keep SwiftUI from resizing the window; the island animates inside a fixed window.
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(layout.windowFrame, display: true)
        panel.orderFrontRegardless()

        let center = NotificationCenter.default
        menuObservers = [
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuTrackingChanged(began: true) }
            },
            center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.menuTrackingChanged(began: false) }
            },
        ]
    }

    func showError(_ message: String) {
        model.errorMessage = message
    }

    /// Opens the island on a page, from the menu bar or the keyboard shortcut.
    func show(_ page: IslandPage) {
        model.page = page
        expand(heldOpen: true)
    }

    var isExpanded: Bool { model.isExpanded }

    func close() {
        menuObservers.forEach(NotificationCenter.default.removeObserver)
        menuObservers = []
        cancelPending()
        panel.orderOut(nil)
        panel.close()
    }

    func isPointerOver(_ point: CGPoint) -> Bool {
        model.isExpanded ? openZone.contains(point) : hotZone.contains(point)
    }

    func handle(_ event: PointerEvent, at point: CGPoint) {
        switch event {
        case .pressed:
            if model.isExpanded {
                pressStartedInside = openZone.contains(point)
                if !pressStartedInside { collapse() }
            } else if hotZone.contains(point) {
                openOnHeadsUpSection()
                expand()
            }
            return
        case .released, .moved:
            // Mouse-moved only fires with the button up, so any press has ended.
            pressStartedInside = false
        case .dragged:
            break
        }

        if model.isExpanded {
            if openZone.contains(point) {
                heldOpen = false
                cancelCollapse()
            } else if !pressStartedInside && !heldOpen && !model.isDropTargeted && openMenus == 0 {
                scheduleCollapse()
            }
            return
        }

        guard hotZone.contains(point) else {
            cancelExpand()
            return
        }
        openOnHeadsUpSection()
        switch event {
        case .dragged(let carryingFiles) where carryingFiles:
            expand()
        case .moved:
            scheduleExpand()
        default:
            break
        }
    }

    /// A heads-up about a section opens the island on that section.
    private func openOnHeadsUpSection() {
        guard !model.isDropTargeted, let current = model.activities.current else { return }
        // A download opens on the tray, where its row has Reveal and Open, even mid-download.
        if current.kind == .download {
            model.page = .tray
            return
        }
        guard current.isTransient else { return }
        switch current.kind {
        case .trayAdded, .download: model.page = .tray
        case .pasteFailed: model.page = .murmur
        default: break
        }
    }

    func expand(heldOpen: Bool = false) {
        cancelPending()
        self.heldOpen = heldOpen
        guard !model.isExpanded else { return }
        let dropped = store.pruneMissing()
        if !dropped.isEmpty {
            model.errorMessage = "Removed from the tray because they were moved or deleted: "
                + dropped.joined(separator: ", ")
        }
        withAnimation(IslandStyle.spring) { model.isExpanded = true }
    }

    /// Lets the island take keystrokes, for Notes.
    private func setTyping(_ allow: Bool) {
        guard panel.acceptsTyping != allow else { return }
        panel.acceptsTyping = allow
        if allow {
            guard model.isExpanded else { return }
            NSApp.activate()
            panel.makeKey()
        } else if panel.isKeyWindow {
            panel.resignKey()
            FocusReturn.giveBack()
        }
    }

    func collapse() {
        cancelPending()
        setTyping(false)
        heldOpen = false
        pressStartedInside = false
        guard model.isExpanded else { return }
        withAnimation(IslandStyle.spring) { model.isExpanded = false }
        // Covers drags that reached the island and were then dropped elsewhere.
        FocusReturn.giveBack()
    }

    // MARK: Timing

    private func scheduleExpand() {
        guard pendingExpand == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingExpand = nil
            if self.hotZone.contains(NSEvent.mouseLocation) { self.expand() }
        }
        pendingExpand = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.hoverDelay, execute: work)
    }

    private func scheduleCollapse() {
        guard pendingCollapse == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingCollapse = nil
            if !self.openZone.contains(NSEvent.mouseLocation) { self.collapse() }
        }
        pendingCollapse = work
        DispatchQueue.main.asyncAfter(deadline: .now() + IslandStyle.collapseDelay, execute: work)
    }

    private func cancelExpand() {
        pendingExpand?.cancel()
        pendingExpand = nil
    }

    private func cancelCollapse() {
        pendingCollapse?.cancel()
        pendingCollapse = nil
    }

    private func cancelPending() {
        cancelExpand()
        cancelCollapse()
    }

    private func menuTrackingChanged(began: Bool) {
        openMenus = max(0, openMenus + (began ? 1 : -1))
        if openMenus > 0 {
            cancelCollapse()
        } else if model.isExpanded && !heldOpen && !openZone.contains(NSEvent.mouseLocation) {
            scheduleCollapse()
        }
    }

    // MARK: Actions

    private func addToTray(_ urls: [URL]) {
        // A file drag reaching the island can make Continent the active app.
        FocusReturn.giveBack()
        let errors = store.add(urls)
        if !errors.isEmpty {
            model.errorMessage = errors.compactMap(\.errorDescription).joined(separator: " ")
        }
    }

    private func receive(_ receivers: [NSFilePromiseReceiver], into folder: URL, addToTray: Bool) {
        FocusReturn.giveBack()
        PromiseDrop.receive(receivers, into: folder) { [weak self] files, failures in
            guard let self else { return }
            if addToTray { self.addToTray(files) }
            if !failures.isEmpty {
                self.model.errorMessage = failures.joined(separator: " ")
            }
        }
    }

    private func copy(_ urls: [URL], into folder: URL) {
        FocusReturn.giveBack()
        Task { @MainActor [weak self] in
            let result = await Task.detached {
                let result = FileTransfer.copy(urls, into: folder)
                result.copied.forEach(SavedByContinent.shared.note)
                return result
            }.value
            guard let self, !result.failures.isEmpty else { return }
            self.model.errorMessage = result.failures.map(\.message).joined(separator: " ")
        }
    }

    private func pinFolder() {
        collapse()
        if let message = FolderPicker.pickAndPin(into: store) {
            model.errorMessage = message
            expand(heldOpen: true)
        }
    }
}

extension IslandController: IslandDropTarget {
    private func pinnedFolder(at point: CGPoint) -> URL? {
        model.pinnedTileFrames.first { $0.value.contains(point) }?.key
    }

    func dragMoved(at point: CGPoint) -> Bool {
        let mouse = NSEvent.mouseLocation
        // Closed: only the notch itself takes the drag. Open: the whole island does.
        let over = model.isExpanded ? openZone.contains(mouse) : hotZone.contains(mouse)
        if over != model.isDropTargeted {
            model.isDropTargeted = over
            if over {
                // Files go to the tray, so show it.
                model.page = .tray
                expand()
            }
        }
        let folder = over && model.isExpanded ? pinnedFolder(at: point) : nil
        if folder != model.dropTargetFolder { model.dropTargetFolder = folder }
        return over
    }

    func dragEnded() {
        if model.isDropTargeted { model.isDropTargeted = false }
        if model.dropTargetFolder != nil { model.dropTargetFolder = nil }
    }

    func dropFiles(_ urls: [URL], at point: CGPoint) -> Bool {
        let ids = urls.map(\.standardizedFileURL.path)
        let inTray = Set(store.items.map(\.id))
        if let folder = pinnedFolder(at: point) {
            copy(urls, into: folder)
        } else if !ids.isEmpty && ids.allSatisfy(inTray.contains) {
            // Tiles dragged back onto the tray: move them to where they were dropped.
            // Rows run top to bottom, so the order follows the drop's height.
            let midpoints = store.items.map { Double(model.itemTileFrames[$0.id]?.midY ?? -.infinity) }
            store.move(ids, toSlot: TrayOrder.slot(forDropAt: Double(point.y), tileMidpoints: midpoints))
        } else {
            addToTray(urls)
        }
        return true
    }

    func dropPromises(_ receivers: [NSFilePromiseReceiver], at point: CGPoint) -> Bool {
        // On a pinned folder: save there. Anywhere else on the island: Downloads, then the tray.
        if let folder = pinnedFolder(at: point) {
            receive(receivers, into: folder, addToTray: false)
        } else {
            receive(receivers, into: receivedFilesFolder, addToTray: true)
        }
        return true
    }
}

/// Borderless, non-activating window that sits above the menu bar on every Space.
final class IslandPanel: NSPanel {
    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Clear and non-opaque: clicks on fully transparent pixels fall through to the
        // windows below. Don't set ignoresMouseEvents, or that behavior is lost.
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
    }

    /// Key only while Notes is open. Otherwise never: a key panel
    /// takes the user's keystrokes even while their own app stays frontmost (a file drag
    /// reaching the island used to do this). Buttons, menus and drops all work without it.
    var acceptsTyping = false
    override var canBecomeKey: Bool { acceptsTyping }
    override var canBecomeMain: Bool { false }

    // AppKit normally pushes windows below the menu bar. The island has to sit in it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
enum FolderPicker {
    /// Shows a folder picker and pins the choices. Returns an error message, or nil.
    static func pickAndPin(into store: TrayStore) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Pin"
        panel.message = "Pinned folders stay in the tray. Files dropped on them are copied in."
        NSApp.activate()
        defer { FocusReturn.giveBack() }
        guard panel.runModal() == .OK else { return nil }

        var messages: [String] = []
        for url in panel.urls {
            do {
                try store.pin(url)
            } catch {
                messages.append(error.localizedDescription)
            }
        }
        return messages.isEmpty ? nil : messages.joined(separator: " ")
    }

    /// Shows a folder picker and tracks the choices. Returns an error message, or nil.
    static func pickAndTrack(into settings: AppSettings) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Track"
        panel.message = "New files in tracked folders are added to the tray as they arrive."
        NSApp.activate()
        guard panel.runModal() == .OK else { return nil }

        var messages: [String] = []
        for url in panel.urls {
            do {
                try settings.track(url)
            } catch {
                messages.append(error.localizedDescription)
            }
        }
        return messages.isEmpty ? nil : messages.joined(separator: " ")
    }
}
