import Foundation
import ImageIO
import PDFKit
import Quartz
import UniformTypeIdentifiers

/// Image formats a tray image can be converted to.
public enum ImageFormat: String, CaseIterable, Sendable {
    case jpeg, png, heic

    public var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIC"
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .heic: "heic"
        }
    }

    public var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        }
    }
}

/// Something Continent can do to a file in the tray. Every action writes a new file next to
/// the original and leaves the original alone.
public enum FileAction: Equatable, Hashable, Sendable {
    case zip
    case unzip
    case compressImage
    case compressPDF
    case convertImage(ImageFormat)

    public var title: String {
        switch self {
        case .zip: "Compress to ZIP"
        case .unzip: "Unzip"
        case .compressImage: "Make image smaller"
        case .compressPDF: "Make PDF smaller"
        case .convertImage(let format): "Convert to \(format.title)"
        }
    }

    /// Shown while the action runs.
    public var progressTitle: String {
        switch self {
        case .zip: "Zipping"
        case .unzip: "Unzipping"
        case .compressImage, .compressPDF: "Compressing"
        case .convertImage: "Converting"
        }
    }
}

public enum FileActionError: LocalizedError, Equatable, Sendable {
    case unsupported(name: String, action: String)
    case unreadable(String)
    case animated(String)
    case locked(String)
    case notSmaller(String)
    case emptyArchive(String)
    case toolFailed(tool: String, message: String)
    case writeFailed(String)
    case invalidName(String)
    case nameTaken(String)

    public var errorDescription: String? {
        switch self {
        case .unsupported(let name, let action): "\(action) doesn't work on \(name)."
        case .unreadable(let name): "Couldn't read \(name)."
        case .animated(let name): "\(name) is animated. Only still images can be made smaller."
        case .locked(let name): "\(name) is password protected, so it can't be made smaller."
        case .notSmaller(let name): "\(name) is already as small as Continent can make it."
        case .emptyArchive(let name): "\(name) has nothing in it."
        case .toolFailed(let tool, let message): "\(tool) failed: \(message)"
        case .writeFailed(let name): "Couldn't write \(name)."
        case .invalidName(let reason): reason
        case .nameTaken(let name): "There's already something named \(name) in that folder."
        }
    }
}

public enum FileActions {
    public static let imageQuality: Double = 0.6

    // MARK: Which actions apply

    /// The actions that make sense for `url`, in menu order.
    public static func available(for url: URL) -> [FileAction] {
        let type = contentType(of: url)
        var actions: [FileAction] = []
        if type?.conforms(to: .zip) == true {
            actions.append(.unzip)
        } else {
            actions.append(.zip)
        }
        if let type, type.conforms(to: .image), isReadableImage(type) {
            actions.append(.compressImage)
            for format in ImageFormat.allCases where !type.conforms(to: format.type) {
                actions.append(.convertImage(format))
            }
        }
        if type?.conforms(to: .pdf) == true {
            actions.append(.compressPDF)
        }
        return actions
    }

    static func contentType(of url: URL) -> UTType? {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType { return type }
        return UTType(filenameExtension: url.pathExtension)
    }

    private static func isReadableImage(_ type: UTType) -> Bool {
        let readable = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
        return readable.contains(type.identifier)
    }

    // MARK: Running

    /// Runs `action` on `url` and returns the new file. Blocks: call it off the main thread.
    public static func perform(_ action: FileAction, on url: URL, fileManager: FileManager = .default) throws -> URL {
        guard available(for: url).contains(action) else {
            throw FileActionError.unsupported(name: url.lastPathComponent, action: action.title)
        }
        switch action {
        case .zip: return try zip(url, fileManager: fileManager)
        case .unzip: return try unzip(url, fileManager: fileManager)
        case .compressImage: return try compressImage(url, fileManager: fileManager)
        case .compressPDF: return try compressPDF(url, fileManager: fileManager)
        case .convertImage(let format): return try convertImage(url, to: format, fileManager: fileManager)
        }
    }

    /// A name next to `url` that doesn't clash with anything there.
    static func sibling(of url: URL, named name: String, fileManager: FileManager) -> URL {
        FileTransfer.uniqueDestination(for: name, in: url.deletingLastPathComponent()) {
            fileManager.fileExists(atPath: $0)
        }
    }

    /// "Photo.jpg" becomes "Photo compressed.jpg".
    static func compressedName(for url: URL, fileExtension: String) -> String {
        let base = url.deletingPathExtension().lastPathComponent
        return "\(base) compressed.\(fileExtension)"
    }

    /// Writes a result under a hidden name and moves it into place when it's complete, so
    /// folder watchers never see a half-written file. Notes it as Continent's own first.
    static func produce(_ destination: URL, fileManager: FileManager, _ write: (URL) throws -> Void) throws {
        let partial = destination.deletingLastPathComponent()
            .appendingPathComponent(".continent-\(UUID().uuidString)-\(destination.lastPathComponent)")
        do {
            try write(partial)
            SavedByContinent.shared.note(destination)
            try fileManager.moveItem(at: partial, to: destination)
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }

    // MARK: ZIP

    /// Same as Finder's Compress: "Report.pdf" becomes "Report.pdf.zip", "Photos" becomes "Photos.zip".
    static func zip(_ url: URL, fileManager: FileManager) throws -> URL {
        let destination = sibling(of: url, named: url.lastPathComponent + ".zip", fileManager: fileManager)
        // --keepParent stores a folder under its own name. On a single file it would store the
        // file inside its parent folder instead, so it's only for folders.
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let arguments = ["-c", "-k", "--sequesterRsrc"] + (isFolder ? ["--keepParent"] : []) + [url.path]
        try produce(destination, fileManager: fileManager) { partial in
            try runTool("/usr/bin/ditto", arguments + [partial.path])
        }
        return destination
    }

    /// Like Archive Utility: one item inside comes out on its own, several come out in a
    /// folder named after the archive.
    static func unzip(_ url: URL, fileManager: FileManager) throws -> URL {
        let folder = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        // Hidden, so folder watchers skip it while it fills.
        let staging = folder.appendingPathComponent(".\(base)-unzipping-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }

        try runTool("/usr/bin/ditto", ["-x", "-k", url.path, staging.path])
        let contents = try fileManager.contentsOfDirectory(atPath: staging.path)
            .filter { $0 != "__MACOSX" && $0 != ".DS_Store" }

        switch contents.count {
        case 0:
            throw FileActionError.emptyArchive(url.lastPathComponent)
        case 1:
            let only = staging.appendingPathComponent(contents[0])
            let destination = sibling(of: url, named: contents[0], fileManager: fileManager)
            SavedByContinent.shared.note(destination)
            try fileManager.moveItem(at: only, to: destination)
            return destination
        default:
            let destination = sibling(of: url, named: base, fileManager: fileManager)
            try? fileManager.removeItem(at: staging.appendingPathComponent("__MACOSX"))
            SavedByContinent.shared.note(destination)
            try fileManager.moveItem(at: staging, to: destination)
            return destination
        }
    }

    static func runTool(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (path as NSString).lastPathComponent
            throw FileActionError.toolFailed(tool: name, message: message.isEmpty ? "exit code \(process.terminationStatus)" : message)
        }
    }

    // MARK: Images

    private static func imageSource(_ url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetType(source) != nil
        else { throw FileActionError.unreadable(url.lastPathComponent) }
        return source
    }

    private static func hasAlpha(_ source: CGImageSource) -> Bool {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyHasAlpha] as? Bool ?? false
    }

    /// Re-encodes at lower quality. JPEG and HEIC stay in their format; anything else becomes
    /// JPEG, or HEIC when it has transparency. Fails, writing nothing, if the result isn't smaller.
    static func compressImage(_ url: URL, fileManager: FileManager) throws -> URL {
        let source = try imageSource(url)
        guard CGImageSourceGetCount(source) == 1 else { throw FileActionError.animated(url.lastPathComponent) }
        let sourceType = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        let format: ImageFormat
        if sourceType?.conforms(to: .jpeg) == true {
            format = .jpeg
        } else if sourceType?.conforms(to: .heic) == true {
            format = .heic
        } else {
            format = hasAlpha(source) ? .heic : .jpeg
        }
        let destination = sibling(of: url, named: compressedName(for: url, fileExtension: format.fileExtension), fileManager: fileManager)
        try produce(destination, fileManager: fileManager) { partial in
            try write(source, to: partial, format: format, quality: imageQuality)
            try checkSmaller(partial, than: url, fileManager: fileManager)
        }
        return destination
    }

    /// Converts to `format` under the same name. Transparency becomes white in JPEG.
    static func convertImage(_ url: URL, to format: ImageFormat, fileManager: FileManager) throws -> URL {
        let source = try imageSource(url)
        let base = url.deletingPathExtension().lastPathComponent
        let destination = sibling(of: url, named: "\(base).\(format.fileExtension)", fileManager: fileManager)
        try produce(destination, fileManager: fileManager) { partial in
            try write(source, to: partial, format: format, quality: format == .png ? nil : 0.9)
        }
        return destination
    }

    /// Writes the first image of `source`, keeping its metadata (orientation, EXIF, color profile).
    private static func write(_ source: CGImageSource, to destination: URL, format: ImageFormat, quality: Double?) throws {
        guard let output = CGImageDestinationCreateWithURL(destination as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw FileActionError.writeFailed(destination.lastPathComponent)
        }
        var options: [CFString: Any] = [:]
        if let quality { options[kCGImageDestinationLossyCompressionQuality] = quality }

        if format == .jpeg && hasAlpha(source) {
            // JPEG has no transparency. Flatten onto white so clear pixels don't turn black.
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let flattened = flattenOnWhite(image)
            else { throw FileActionError.unreadable(destination.lastPathComponent) }
            var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
            properties.merge(options) { _, new in new }
            properties[kCGImagePropertyHasAlpha] = false
            CGImageDestinationAddImage(output, flattened, properties as CFDictionary)
        } else {
            CGImageDestinationAddImageFromSource(output, source, 0, options as CFDictionary)
        }
        guard CGImageDestinationFinalize(output) else {
            throw FileActionError.writeFailed(destination.lastPathComponent)
        }
    }

    private static func flattenOnWhite(_ image: CGImage) -> CGImage? {
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }

    // MARK: PDF

    /// macOS's own "Reduce File Size" filter, the one Preview's Export uses: images become
    /// JPEG at quality 0.7 and 144 dpi.
    static let reduceFileSizeFilter = URL(fileURLWithPath: "/System/Library/Filters/Reduce File Size.qfilter")

    /// Re-saves with macOS's Reduce File Size filter.
    ///
    /// PDFKit's `saveImagesAsJPEGOption` and `optimizeImagesForScreenOption` wrote a
    /// byte-identical file in testing (macOS 27), so they aren't used. The filter goes in
    /// through PDFKit's "QuartzFilter" write option rather than by redrawing pages into a
    /// filtered context, which would drop links, annotations and the outline.
    static func compressPDF(_ url: URL, fileManager: FileManager) throws -> URL {
        guard let document = PDFDocument(url: url) else { throw FileActionError.unreadable(url.lastPathComponent) }
        guard !document.isLocked, !document.isEncrypted else { throw FileActionError.locked(url.lastPathComponent) }
        guard let filter = QuartzFilter(url: reduceFileSizeFilter) else {
            throw FileActionError.toolFailed(tool: "Reduce File Size", message: "macOS's filter is missing from \(reduceFileSizeFilter.path).")
        }
        let destination = sibling(of: url, named: compressedName(for: url, fileExtension: "pdf"), fileManager: fileManager)
        let options = [PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter]
        try produce(destination, fileManager: fileManager) { partial in
            guard document.write(to: partial, withOptions: options) else {
                throw FileActionError.writeFailed(destination.lastPathComponent)
            }
            try checkSmaller(partial, than: url, fileManager: fileManager)
        }
        return destination
    }

    private static func checkSmaller(_ result: URL, than original: URL, fileManager: FileManager) throws {
        let before = try fileManager.attributesOfItem(atPath: original.path)[.size] as? Int64 ?? 0
        let after = try fileManager.attributesOfItem(atPath: result.path)[.size] as? Int64 ?? 0
        if after >= before { throw FileActionError.notSmaller(original.lastPathComponent) }
    }

    // MARK: Rename

    /// Checks a name typed by the user and returns it trimmed.
    public static func validatedName(_ proposed: String) throws -> String {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw FileActionError.invalidName("The name can't be empty.") }
        guard !name.contains("/"), !name.contains(":") else {
            throw FileActionError.invalidName("Names can't contain \"/\" or \":\".")
        }
        guard !name.hasPrefix(".") else {
            throw FileActionError.invalidName("Names that start with a dot are hidden in Finder. Pick another name.")
        }
        guard name.utf8.count <= 255 else { throw FileActionError.invalidName("That name is too long.") }
        return name
    }

    /// Renames in place. Never replaces another file.
    public static func rename(_ url: URL, to proposed: String, fileManager: FileManager = .default) throws -> URL {
        let name = try validatedName(proposed)
        guard name != url.lastPathComponent else { return url }
        let destination = url.deletingLastPathComponent().appendingPathComponent(name)
        // Changing only the case ("report" to "Report") is the same file on a case-insensitive disk.
        let caseOnly = name.lowercased() == url.lastPathComponent.lowercased()
        if caseOnly {
            guard Darwin.rename(url.path, destination.path) == 0 else {
                throw FileActionError.toolFailed(tool: "Rename", message: String(cString: strerror(errno)))
            }
            return destination
        }
        guard !fileManager.fileExists(atPath: destination.path) else { throw FileActionError.nameTaken(name) }
        try fileManager.moveItem(at: url, to: destination)
        return destination
    }
}
