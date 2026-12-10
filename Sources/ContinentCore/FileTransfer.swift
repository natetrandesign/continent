import Foundation

public struct TransferFailure: Equatable, Sendable {
    public let source: URL
    public let message: String
}

public struct TransferResult: Equatable, Sendable {
    public var copied: [URL] = []
    public var failures: [TransferFailure] = []
}

/// Copies files into pinned folders. Never overwrites: name clashes get Finder-style
/// numbered names ("Report 2.pdf").
public enum FileTransfer {
    public static func uniqueDestination(
        for fileName: String,
        in folder: URL,
        exists: (String) -> Bool
    ) -> URL {
        let first = folder.appendingPathComponent(fileName)
        if !exists(first.path) { return first }

        let name = fileName as NSString
        let ext = name.pathExtension
        let base = name.deletingPathExtension
        var number = 2
        while true {
            let candidateName = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            let candidate = folder.appendingPathComponent(candidateName)
            if !exists(candidate.path) { return candidate }
            number += 1
        }
    }

    /// Moves a file into `folder` under a name that doesn't clash with anything there.
    /// Used for files another app wrote for us (Photos, Mail), so nothing is overwritten.
    @discardableResult
    public static func moveIn(_ file: URL, to folder: URL, fileManager: FileManager = .default) throws -> URL {
        let destination = uniqueDestination(for: file.lastPathComponent, in: folder) {
            fileManager.fileExists(atPath: $0)
        }
        try fileManager.moveItem(at: file, to: destination)
        return destination
    }

    /// Copies each source into `folder`. Keeps going past failures and reports every one.
    public static func copy(_ sources: [URL], into folder: URL) -> TransferResult {
        let fileManager = FileManager.default
        var result = TransferResult()
        let folderPath = folder.standardizedFileURL.path

        for source in sources {
            let sourcePath = source.standardizedFileURL.path
            if folderPath == sourcePath || folderPath.hasPrefix(sourcePath + "/") {
                result.failures.append(TransferFailure(
                    source: source,
                    message: "\(source.lastPathComponent) can't be copied into itself."
                ))
                continue
            }
            let destination = uniqueDestination(for: source.lastPathComponent, in: folder) {
                fileManager.fileExists(atPath: $0)
            }
            do {
                try fileManager.copyItem(at: source, to: destination)
                result.copied.append(destination)
            } catch {
                result.failures.append(TransferFailure(source: source, message: error.localizedDescription))
            }
        }
        return result
    }
}
