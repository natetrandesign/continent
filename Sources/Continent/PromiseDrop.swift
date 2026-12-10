import AppKit
import ContinentCore
import SwiftUI

/// Drags from Photos, Mail and similar apps carry file promises, not files: the receiver
/// names a folder and the source app writes the file there. SwiftUI's URL drop destinations
/// don't accept them, so the island's hosting view handles these drags itself and passes
/// every other drag on to SwiftUI.
enum PromiseDrop {
    static let types: [NSPasteboard.PasteboardType] = NSFilePromiseReceiver.readableDraggedTypes.map {
        NSPasteboard.PasteboardType($0)
    }

    /// True for any drag that will end up as files in the tray: real or promised.
    static func carriesFiles(_ types: [NSPasteboard.PasteboardType]?) -> Bool {
        guard let types else { return false }
        return types.contains(.fileURL) || types.contains { Self.types.contains($0) }
    }

    /// Asks the source app to write its files, then moves each one into `folder` under a
    /// name that doesn't clash. Calls `completion` on the main actor once every file is in,
    /// with the moved files and one message per file that failed.
    @MainActor
    static func receive(
        _ receivers: [NSFilePromiseReceiver],
        into folder: URL,
        completion: @escaping @MainActor ([URL], [String]) -> Void
    ) {
        let fileManager = FileManager.default
        let staging: URL
        do {
            // A scratch folder on the same disk as the destination, so the final move is a rename.
            staging = try fileManager.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true
            )
        } catch {
            completion([], ["Couldn't save the dropped files: \(error.localizedDescription)"])
            return
        }

        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        let group = DispatchGroup()
        let lock = NSLock()
        var moved: [URL] = []
        var failures: [String] = []

        for receiver in receivers {
            // Modern promises (NSFilePromiseProvider, as Photos uses) learn their file name only
            // while writing, so `fileNames` is empty here and the reader runs once. Older promises
            // list their files up front and the reader runs once per name.
            let expected = max(1, receiver.fileNames.count)
            var remaining = expected
            for _ in 0..<expected { group.enter() }
            receiver.receivePromisedFiles(atDestination: staging, options: [:], operationQueue: queue) { file, error in
                let result: Result<URL, Error> = error.map { .failure($0) } ?? Result {
                    let moved = try FileTransfer.moveIn(file, to: folder)
                    SavedByContinent.shared.note(moved)
                    return moved
                }
                lock.lock()
                switch result {
                case .success(let url): moved.append(url)
                case .failure(let error): failures.append("Couldn't save \(file.lastPathComponent): \(error.localizedDescription)")
                }
                // Never leave the group more times than we entered it.
                let shouldLeave = remaining > 0
                remaining -= 1
                lock.unlock()
                if shouldLeave { group.leave() }
            }
        }

        group.notify(queue: .main) {
            try? fileManager.removeItem(at: staging)
            MainActor.assumeIsolated { completion(moved, failures) }
        }
    }
}

/// Decides what a file drag over the island does.
@MainActor
protocol IslandDropTarget: AnyObject {
    /// The drag moved over the island window. `point` is in SwiftUI global coordinates.
    /// Opens and highlights the island when the drag reaches it; returns whether a drop
    /// here would be accepted.
    func dragMoved(at point: CGPoint) -> Bool
    /// The drag left the window, was cancelled, or was dropped.
    func dragEnded()
    func dropFiles(_ urls: [URL], at point: CGPoint) -> Bool
    func dropPromises(_ receivers: [NSFilePromiseReceiver], at point: CGPoint) -> Bool
}

/// The island's root view, and its only drop target.
///
/// SwiftUI's `dropDestination` views register for any data, so they would swallow promise
/// drags (Photos, Mail) and reject them. Handling every drop here in AppKit keeps Finder files
/// and promised files on one path. SwiftUI only draws the highlight, from the island model.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    private weak var dropTarget: IslandDropTarget?

    func acceptDrops(target: IslandDropTarget) {
        dropTarget = target
        registerForDraggedTypes([.fileURL] + PromiseDrop.types)
    }

    /// Top-left-origin point, matching SwiftUI's global coordinate space.
    private func swiftUIPoint(_ sender: NSDraggingInfo) -> CGPoint {
        var point = convert(sender.draggingLocation, from: nil)
        if !isFlipped { point.y = bounds.height - point.y }
        return point
    }

    private func operation(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let dropTarget, PromiseDrop.carriesFiles(sender.draggingPasteboard.types) else { return [] }
        return dropTarget.dragMoved(at: swiftUIPoint(sender)) ? .copy : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { operation(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { operation(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropTarget?.dragEnded() }
    override func draggingEnded(_ sender: NSDraggingInfo) { dropTarget?.dragEnded() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let dropTarget else { return false }
        let point = swiftUIPoint(sender)
        let pasteboard = sender.draggingPasteboard
        defer { dropTarget.dragEnded() }
        // Promises first. Photos also puts a file URL on the pasteboard, but it points at a
        // low-resolution preview inside the Photos library; the promise delivers the real
        // photo. Finder makes the same choice.
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        if !receivers.isEmpty {
            return dropTarget.dropPromises(receivers, at: point)
        }
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        return dropTarget.dropFiles(urls, at: point)
    }
}
