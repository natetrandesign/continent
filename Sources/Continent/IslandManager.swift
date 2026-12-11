import AppKit
import ContinentCore

/// One island per display. Watches the pointer system-wide and tells each island where it is.
///
/// Mouse-move and drag monitors don't need Accessibility permission (only keyboard monitors do).
@MainActor
final class IslandManager {
    private let store: TrayStore
    private let settings: AppSettings
    private let activities: ActivityCenter
    private let nowPlaying: NowPlayingStore
    private let shelf: ShelfServices
    private let openSettings: () -> Void
    private var controllers: [IslandController] = []
    private var monitors: [Any] = []
    /// Drag pasteboard change count at the last mouse-down. A file drag writes to the
    /// drag pasteboard after it starts, so a changed count means "this drag carries data".
    private var dragChangeCountAtPress = NSPasteboard(name: .drag).changeCount

    init(
        store: TrayStore,
        settings: AppSettings,
        activities: ActivityCenter,
        nowPlaying: NowPlayingStore,
        shelf: ShelfServices,
        openSettings: @escaping () -> Void
    ) {
        self.shelf = shelf
        self.store = store
        self.settings = settings
        self.activities = activities
        self.nowPlaying = nowPlaying
        self.openSettings = openSettings
        installMonitors()
        FocusReturn.start()
    }

    func rebuild() {
        controllers.forEach { $0.close() }
        controllers = NSScreen.screens.compactMap { screen in
            let layout = Self.layout(for: screen)
            if !layout.hasNotch && !settings.showOnDisplaysWithoutNotch { return nil }
            return IslandController(
                layout: layout,
                screenFrame: screen.frame,
                store: store,
                settings: settings,
                shelf: shelf,
                activities: activities,
                nowPlaying: nowPlaying,
                openSettings: openSettings
            )
        }
    }

    /// True while any display's island is open.
    var isAnyOpen: Bool { controllers.contains { $0.isExpanded } }

    /// Shows a message in every island. Errors from background monitors land here.
    func showError(_ message: String) {
        controllers.forEach { $0.showError(message) }
    }

    /// Opens the island on the display with the menu bar, or on any display that has one.
    /// Returns false when no display has an island.
    @discardableResult
    func showOnPrimaryDisplay(_ page: IslandPage) -> Bool {
        let primary = NSScreen.screens.first
        guard let target = controllers.first(where: { $0.screenFrame == primary?.frame }) ?? controllers.first else {
            return false
        }
        target.show(page)
        return true
    }

    static func layout(for screen: NSScreen) -> IslandLayout {
        NotchGeometry.layout(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
            auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width
        )
    }

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown,
        ]
        // Events going to other apps.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        // Events going to Continent's own windows.
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func handle(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        let pointerEvent: IslandController.PointerEvent
        switch event.type {
        case .mouseMoved:
            pointerEvent = .moved
        case .leftMouseDragged:
            let pasteboard = NSPasteboard(name: .drag)
            // Real files (Finder) or promised ones (Photos, Mail).
            let carriesFiles = pasteboard.changeCount != dragChangeCountAtPress
                && PromiseDrop.carriesFiles(pasteboard.types)
            pointerEvent = .dragged(carryingFiles: carriesFiles)
        case .leftMouseDown, .rightMouseDown:
            dragChangeCountAtPress = NSPasteboard(name: .drag).changeCount
            pointerEvent = .pressed
        case .leftMouseUp:
            pointerEvent = .released
        default:
            return
        }
        controllers.forEach { $0.handle(pointerEvent, at: point) }
        // A heads-up stays while the pointer rests on any island.
        activities.hold(controllers.contains { $0.isPointerOver(point) })
    }
}
