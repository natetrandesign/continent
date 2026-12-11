import Foundation

/// A note: one Markdown file in the notes folder.
public struct NoteFile: Identifiable, Equatable, Sendable {
    public var url: URL
    public var title: String
    /// The first lines after the title, for the shelf card.
    public var preview: String
    public var modified: Date

    public var id: URL { url }

    public init(url: URL, title: String, preview: String, modified: Date) {
        self.url = url
        self.title = title
        self.preview = preview
        self.modified = modified
    }
}

public enum NotesError: LocalizedError, Equatable {
    case folderUnavailable(String)
    case unreadable(String, String)
    case unwritable(String, String)

    public var errorDescription: String? {
        switch self {
        case .folderUnavailable(let detail): "Can't use the notes folder: \(detail)"
        case .unreadable(let name, let detail): "Couldn't read \(name): \(detail)"
        case .unwritable(let name, let detail): "Couldn't save \(name): \(detail)"
        }
    }
}

/// Notes are plain `.md` files in one folder, so Obsidian and any editor can read them.
/// Continent writes a note only when its text changes, and writes the whole file atomically.
public struct NotesStore: Sendable {
    public let folder: URL

    public static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Continent/Notes", isDirectory: true)
    }

    public init(folder: URL) {
        self.folder = folder
    }

    /// All notes, most recently edited first. Creates the folder if it's missing.
    public func list() throws -> [NoteFile] {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw NotesError.folderUnavailable(error.localizedDescription)
        }
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        } catch {
            throw NotesError.folderUnavailable(error.localizedDescription)
        }
        var notes: [NoteFile] = []
        for url in urls where url.pathExtension.lowercased() == "md" {
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true else { continue }
            let text = try read(url)
            let (title, preview) = Self.titleAndPreview(of: text, fallback: url.deletingPathExtension().lastPathComponent)
            notes.append(NoteFile(url: url, title: title, preview: preview, modified: values?.contentModificationDate ?? .distantPast))
        }
        return notes.sorted { $0.modified > $1.modified }
    }

    public func read(_ url: URL) throws -> String {
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw NotesError.unreadable(url.lastPathComponent, error.localizedDescription)
        }
    }

    public func write(_ text: String, to url: URL) throws {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw NotesError.unwritable(url.lastPathComponent, error.localizedDescription)
        }
    }

    /// Makes an empty note named after the moment it was made, never replacing a file.
    public func create(at date: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = "Note \(formatter.string(from: date))"
        var url = folder.appendingPathComponent(base + ".md")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(number).md")
            number += 1
        }
        try write("", to: url)
        return url
    }

    /// Moves a note to the Trash, so it can be put back.
    public func trash(_ url: URL) throws {
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            throw NotesError.unwritable(url.lastPathComponent, error.localizedDescription)
        }
    }

    /// The first non-empty line without its heading marks, and the next two lines.
    public static func titleAndPreview(of text: String, fallback: String) -> (String, String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else { return (fallback, "") }
        let title = first.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        let preview = lines.dropFirst().prefix(2).joined(separator: " ")
        return (title.isEmpty ? fallback : title, preview)
    }
}
