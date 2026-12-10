import AppKit

/// Drags a tray file out of the island as a reference to the original.
///
/// SwiftUI's `onDrag` with `NSItemProvider(contentsOf:)` hands receivers a copy of the
/// file in `~/Library/Caches/com.apple.SwiftUI.Drag-…`, made before the drop. That is slow
/// for big files, leaves copies behind, and makes apps that reference files in place point
/// at the cache. An AppKit dragging session that writes the `NSURL` puts the real path on
/// the pasteboard instead.
@MainActor
enum FileDragOut {
    enum Failure: LocalizedError {
        case noMouseEvent

        var errorDescription: String? {
            "Couldn't start the drag. Try again."
        }
    }

    private static let source = FileDragSource()
    private static let iconSize: CGFloat = 44

    /// Starts a drag of `url` from the mouse event being handled right now.
    static func begin(_ url: URL) throws {
        guard let event = NSApp.currentEvent,
              event.type == .leftMouseDragged || event.type == .leftMouseDown,
              let view = event.window?.contentView
        else { throw Failure.noMouseEvent }

        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let point = view.convert(event.locationInWindow, from: nil)
        let frame = NSRect(
            x: point.x - iconSize / 2, y: point.y - iconSize / 2,
            width: iconSize, height: iconSize
        )
        item.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: url.path))
        view.beginDraggingSession(with: [item], event: event, source: source)
    }
}

final class FileDragSource: NSObject, NSDraggingSource {
    /// Copy or link only. Offering move (or generic, which Finder treats as move on the same
    /// volume) would let a drop into Finder take the original out of its folder.
    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        [.copy, .link]
    }
}
