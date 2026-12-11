import AppKit
import ContinentCore

/// Runs file actions for the tray off the main thread and remembers which files are busy,
/// so their tiles can show it.
@MainActor
@Observable
final class FileActionRunner {
    static let shared = FileActionRunner()

    /// File path to what's happening to it ("Zipping").
    private(set) var busy: [String: String] = [:]

    func progress(for url: URL) -> String? {
        busy[url.standardizedFileURL.path]
    }

    /// Runs `action` and puts the new file at the front of the tray.
    func run(_ action: FileAction, on url: URL, store: TrayStore, report: @escaping (String) -> Void) {
        let key = url.standardizedFileURL.path
        guard busy[key] == nil else { return }
        busy[key] = action.progressTitle
        Task.detached(priority: .userInitiated) {
            let result = Result { try FileActions.perform(action, on: url) }
            await MainActor.run {
                self.busy[key] = nil
                switch result {
                case .success(let output):
                    for error in store.add([output]) { report(error.localizedDescription) }
                case .failure(let error):
                    report(error.localizedDescription)
                }
            }
        }
    }

    /// Asks for a new name and renames the file in place.
    func rename(_ url: URL, store: TrayStore, report: (String) -> Void) {
        guard let proposed = RenamePrompt.ask(for: url) else { return }
        do {
            let renamed = try FileActions.rename(url, to: proposed)
            store.replace(url, with: renamed)
        } catch {
            report(error.localizedDescription)
        }
    }
}

/// A small dialog with the file's name, the part before the extension selected (as in Finder).
@MainActor
enum RenamePrompt {
    static func ask(for url: URL) -> String? {
        let alert = NSAlert()
        alert.messageText = "Rename \"\(url.lastPathComponent)\""
        alert.informativeText = "The file is renamed where it is."
        alert.icon = NSWorkspace.shared.icon(forFile: url.path)
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")

        let name = url.lastPathComponent as NSString
        let baseLength = name.pathExtension.isEmpty || url.hasDirectoryPath
            ? name.length
            : (name.deletingPathExtension as NSString).length
        let field = SelectingTextField(string: url.lastPathComponent)
        field.initialSelection = NSRange(location: 0, length: baseLength)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        field.lineBreakMode = .byTruncatingMiddle
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        NSApp.activate()
        defer { FocusReturn.giveBack() }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
}

/// Selects part of its text when it first gets focus, instead of all of it.
private final class SelectingTextField: NSTextField {
    var initialSelection: NSRange?

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let initialSelection {
            currentEditor()?.selectedRange = initialSelection
            self.initialSelection = nil
        }
        return true
    }
}
