import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import ContinentCore

/// Runs the real actions on files in a fresh temporary folder.
struct FileActionsTests {
    let folder: URL
    let fileManager = FileManager.default

    init() throws {
        folder = fileManager.temporaryDirectory.appendingPathComponent("continent-actions-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A smooth gradient with fine grain, like a photo: lossless formats store it poorly,
    /// lossy ones well.
    private func makeImage(_ name: String, type: UTType, alpha: Bool = false, size: Int = 400) throws -> URL {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let context = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space, bitmapInfo: info))
        let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: size * size * 4)
        var generator = SystemRandomNumberGenerator()
        for y in 0..<size {
            for x in 0..<size {
                let grain = Double.random(in: -12...12, using: &generator)
                let red = Double(x) / Double(size) * 220 + 20 + grain
                let green = Double(y) / Double(size) * 200 + 30 + grain
                let blue = 140 + 60 * sin(Double(x + y) / 40) + grain
                let opacity: Double = alpha && x < size / 3 ? 0 : 1
                let offset = (y * size + x) * 4
                pixels[offset] = UInt8(max(0, min(255, red * opacity)))
                pixels[offset + 1] = UInt8(max(0, min(255, green * opacity)))
                pixels[offset + 2] = UInt8(max(0, min(255, blue * opacity)))
                pixels[offset + 3] = UInt8(opacity * 255)
            }
        }
        let image = try #require(context.makeImage())
        let url = folder.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private func imageType(_ url: URL) -> UTType? {
        CGImageSourceCreateWithURL(url as CFURL, nil)
            .flatMap(CGImageSourceGetType)
            .flatMap { UTType($0 as String) }
    }

    private func size(_ url: URL) throws -> Int64 {
        try fileManager.attributesOfItem(atPath: url.path)[.size] as? Int64 ?? 0
    }

    // MARK: Availability

    @Test func actionsMatchTheFileType() throws {
        let text = try write("notes.txt", "hi")
        #expect(FileActions.available(for: text) == [.zip])

        let png = try makeImage("shot.png", type: .png, size: 8)
        #expect(FileActions.available(for: png) == [.zip, .compressImage, .convertImage(.jpeg), .convertImage(.heic)])

        let zip = try write("bundle.zip", "")
        #expect(FileActions.available(for: zip) == [.unzip])

        let pdf = try write("doc.pdf", "")
        #expect(FileActions.available(for: pdf) == [.zip, .compressPDF])
    }

    @Test func refusesActionsThatDontApply() throws {
        let text = try write("notes.txt", "hi")
        #expect(throws: FileActionError.unsupported(name: "notes.txt", action: "Unzip")) {
            try FileActions.perform(.unzip, on: text)
        }
    }

    // MARK: ZIP

    @Test func zipAndUnzipAFolderRoundTrips() throws {
        let source = folder.appendingPathComponent("Photos", isDirectory: true)
        try fileManager.createDirectory(at: source, withIntermediateDirectories: true)
        try "one".write(to: source.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "two".write(to: source.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)

        let zip = try FileActions.perform(.zip, on: source)
        #expect(zip.lastPathComponent == "Photos.zip")

        // The folder is still there, so the single item inside comes out as "Photos 2".
        let unzipped = try FileActions.perform(.unzip, on: zip)
        #expect(unzipped.lastPathComponent == "Photos 2")
        #expect(try String(contentsOf: unzipped.appendingPathComponent("b.txt"), encoding: .utf8) == "two")
        #expect(try fileManager.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".") }.isEmpty)
    }

    @Test func zipAFileStoresJustTheFile() throws {
        let file = try write("report.txt", "contents")
        let zip = try FileActions.perform(.zip, on: file)
        try fileManager.moveItem(at: file, to: folder.appendingPathComponent("original.txt"))
        let unzipped = try FileActions.perform(.unzip, on: zip)
        #expect(unzipped.lastPathComponent == "report.txt")
        #expect(try String(contentsOf: unzipped, encoding: .utf8) == "contents")
    }

    @Test @MainActor func replaceWorksThroughPrivateTmp() throws {
        let dir = URL(fileURLWithPath: "/private/tmp/continent-replace-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: dir) }
        let photo = dir.appendingPathComponent("photo.jpg")
        try Data([1]).write(to: photo)
        let store = TrayStore(defaults: try #require(UserDefaults(suiteName: "continent-replace-\(UUID().uuidString)")))
        store.add([photo])
        let renamed = try FileActions.rename(photo, to: "sunset.jpg")
        store.replace(photo, with: renamed)
        #expect(store.items.map(\.url.lastPathComponent) == ["sunset.jpg"])
    }

    @Test func zipNeverOverwrites() throws {
        let file = try write("report.pdf", "x")
        let first = try FileActions.perform(.zip, on: file)
        #expect(SavedByContinent.shared.consume(first))
        let second = try FileActions.perform(.zip, on: file)
        #expect(first.lastPathComponent == "report.pdf.zip")
        #expect(second.lastPathComponent == "report.pdf 2.zip")
    }

    @Test func unzipWithSeveralItemsMakesAFolder() throws {
        let a = try write("a.txt", "a")
        let b = try write("b.txt", "b")
        let archive = folder.appendingPathComponent("pair.zip")
        try FileActions.runTool("/usr/bin/zip", ["-j", "-q", archive.path, a.path, b.path])

        let unzipped = try FileActions.perform(.unzip, on: archive)
        #expect(unzipped.lastPathComponent == "pair")
        #expect(Set(try fileManager.contentsOfDirectory(atPath: unzipped.path)) == ["a.txt", "b.txt"])
    }

    @Test func unzipReportsABrokenArchive() throws {
        let archive = try write("broken.zip", "not a zip")
        #expect {
            try FileActions.perform(.unzip, on: archive)
        } throws: { error in
            if case .toolFailed(let tool, _) = error as? FileActionError { return tool == "ditto" }
            return false
        }
    }

    // MARK: Images

    @Test func compressesAJPEGAsJPEG() throws {
        let original = try makeImage("photo.jpg", type: .jpeg)
        let smaller = try FileActions.perform(.compressImage, on: original)
        #expect(smaller.lastPathComponent == "photo compressed.jpg")
        #expect(imageType(smaller) == .jpeg)
        #expect(try size(smaller) < size(original))
    }

    @Test func compressesATransparentPNGAsHEIC() throws {
        let original = try makeImage("logo.png", type: .png, alpha: true)
        let smaller = try FileActions.perform(.compressImage, on: original)
        #expect(smaller.pathExtension == "heic")
        #expect(imageType(smaller) == .heic)
    }

    @Test func refusesToKeepALargerResult() throws {
        // A one-color image is already tiny as PNG; JPEG can't beat it.
        let url = folder.appendingPathComponent("flat.png")
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))

        #expect(throws: FileActionError.notSmaller("flat.png")) {
            try FileActions.perform(.compressImage, on: url)
        }
        // Nothing left behind, not even the hidden partial file.
        #expect(try fileManager.contentsOfDirectory(atPath: folder.path) == ["flat.png"])
    }

    @Test func convertsBetweenFormats() throws {
        let png = try makeImage("shot.png", type: .png, alpha: true, size: 16)
        let jpeg = try FileActions.perform(.convertImage(.jpeg), on: png)
        #expect(jpeg.lastPathComponent == "shot.jpg")
        #expect(imageType(jpeg) == .jpeg)

        let heic = try FileActions.perform(.convertImage(.heic), on: jpeg)
        #expect(heic.lastPathComponent == "shot.heic")
        #expect(imageType(heic) == .heic)

        let back = try FileActions.perform(.convertImage(.png), on: heic)
        #expect(back.lastPathComponent == "shot 2.png")
        #expect(imageType(back) == .png)
    }

    // MARK: PDF

    @Test func compressesAPDFWithALargeImage() throws {
        let image = try makeImage("page.png", type: .png, size: 1200)
        let pdf = folder.appendingPathComponent("scan.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(pdf as CFURL, mediaBox: &box, nil))
        let source = try #require(CGImageSourceCreateWithURL(image as CFURL, nil))
        let cgImage = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        context.beginPDFPage(nil)
        context.draw(cgImage, in: box)
        context.endPDFPage()
        context.closePDF()

        let smaller = try FileActions.perform(.compressPDF, on: pdf)
        #expect(smaller.lastPathComponent == "scan compressed.pdf")
        #expect(try size(smaller) < size(pdf))
        #expect(PDFDocument(url: smaller)?.pageCount == 1)
    }

    // MARK: Rename

    @Test func renameChecksTheName() throws {
        let file = try write("draft.txt", "x")
        #expect(throws: FileActionError.self) { try FileActions.rename(file, to: "  ") }
        #expect(throws: FileActionError.self) { try FileActions.rename(file, to: "a/b.txt") }
        #expect(throws: FileActionError.self) { try FileActions.rename(file, to: ".hidden") }
        #expect(fileManager.fileExists(atPath: file.path))
    }

    @Test func renameNeverReplacesAnotherFile() throws {
        let file = try write("draft.txt", "mine")
        _ = try write("final.txt", "theirs")
        #expect(throws: FileActionError.nameTaken("final.txt")) { try FileActions.rename(file, to: "final.txt") }
        #expect(try String(contentsOf: folder.appendingPathComponent("final.txt"), encoding: .utf8) == "theirs")
    }

    @Test func renameMovesTheFileAndAllowsCaseChanges() throws {
        let file = try write("draft.txt", "x")
        let renamed = try FileActions.rename(file, to: " final.txt ")
        #expect(renamed.lastPathComponent == "final.txt")
        #expect(!fileManager.fileExists(atPath: file.path))

        let recased = try FileActions.rename(renamed, to: "Final.txt")
        #expect(try fileManager.contentsOfDirectory(atPath: folder.path) == ["Final.txt"])
        #expect(recased.lastPathComponent == "Final.txt")
    }
}

@MainActor
struct TrayOrderTests {
    private func makeStore(_ names: [String]) throws -> (TrayStore, [URL]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("continent-order-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let urls = try names.map { name in
            let url = folder.appendingPathComponent(name)
            try Data().write(to: url)
            return url
        }
        let store = TrayStore(defaults: try #require(UserDefaults(suiteName: "continent-order-\(UUID().uuidString)")))
        store.add(urls)
        return (store, urls)
    }

    private func names(_ store: TrayStore) -> [String] { store.items.map(\.url.lastPathComponent) }

    @Test func dropSlotIsBeforeTheFirstTileRightOfTheDrop() {
        let mids: [Double] = [40, 120, 200]
        #expect(TrayOrder.slot(forDropAt: 10, tileMidpoints: mids) == 0)
        #expect(TrayOrder.slot(forDropAt: 130, tileMidpoints: mids) == 2)
        #expect(TrayOrder.slot(forDropAt: 500, tileMidpoints: mids) == 3)
    }

    @Test func moveToFrontEndAndMiddle() throws {
        let (store, urls) = try makeStore(["a", "b", "c", "d"])
        #expect(names(store) == ["a", "b", "c", "d"])
        store.move([urls[2].standardizedFileURL.path], toSlot: 0)
        #expect(names(store) == ["c", "a", "b", "d"])
        store.move([urls[2].standardizedFileURL.path], toSlot: 4)
        #expect(names(store) == ["a", "b", "d", "c"])
        // Dropping "a" just right of itself (slot 1, before "b") changes nothing.
        store.move([urls[0].standardizedFileURL.path], toSlot: 1)
        #expect(names(store) == ["a", "b", "d", "c"])
        store.move([urls[0].standardizedFileURL.path], toSlot: 3)
        #expect(names(store) == ["b", "d", "a", "c"])
    }

    @Test func orderIsSaved() throws {
        let defaultsName = "continent-order-saved-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(defaultsName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let a = folder.appendingPathComponent("a"), b = folder.appendingPathComponent("b")
        try Data().write(to: a); try Data().write(to: b)
        let store = TrayStore(defaults: defaults)
        store.add([a, b])
        store.move([b.standardizedFileURL.path], toSlot: 0)
        #expect(TrayStore(defaults: defaults).items.map(\.url.lastPathComponent) == ["b", "a"])
    }

    @Test func replaceKeepsThePlace() throws {
        let (store, urls) = try makeStore(["a", "b", "c"])
        let renamed = try FileActions.rename(urls[1], to: "bee")
        store.replace(urls[1], with: renamed)
        #expect(names(store) == ["a", "bee", "c"])
    }

    @Test func settingsKeepTrackedFolders() throws {
        let defaults = try #require(UserDefaults(suiteName: "continent-tracked-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        let folder = FileManager.default.temporaryDirectory
        try settings.track(folder)
        try settings.track(folder)
        #expect(settings.trackedFolders.count == 1)
        #expect(throws: TrayError.self) { try settings.track(folder.appendingPathComponent("nope-\(UUID())")) }
        #expect(AppSettings(defaults: defaults).trackedFolders.map(\.path) == [folder.standardizedFileURL.path])
        settings.untrack(folder)
        #expect(AppSettings(defaults: defaults).trackedFolders.isEmpty)
    }
}
