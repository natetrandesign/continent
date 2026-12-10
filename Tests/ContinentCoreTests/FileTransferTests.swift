import Foundation
import Testing
@testable import ContinentCore

struct FileTransferTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("continent-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    @Test func numbersNamesLikeFinder() {
        let folder = URL(fileURLWithPath: "/tmp/x", isDirectory: true)
        let taken: Set<String> = ["/tmp/x/Report.pdf", "/tmp/x/Report 2.pdf", "/tmp/x/Notes"]
        let exists: (String) -> Bool = { taken.contains($0) }
        #expect(FileTransfer.uniqueDestination(for: "Report.pdf", in: folder, exists: exists).lastPathComponent == "Report 3.pdf")
        #expect(FileTransfer.uniqueDestination(for: "Notes", in: folder, exists: exists).lastPathComponent == "Notes 2")
        #expect(FileTransfer.uniqueDestination(for: "New.txt", in: folder, exists: exists).lastPathComponent == "New.txt")
    }

    @Test func copiesWithoutOverwriting() throws {
        let source = root.appendingPathComponent("photo.jpg")
        try Data("original".utf8).write(to: source)
        let target = root.appendingPathComponent("Pinned", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: target.appendingPathComponent("photo.jpg"))

        let result = FileTransfer.copy([source], into: target)

        #expect(result.failures.isEmpty)
        #expect(result.copied.map(\.lastPathComponent) == ["photo 2.jpg"])
        let existing = try String(contentsOf: target.appendingPathComponent("photo.jpg"), encoding: .utf8)
        #expect(existing == "existing")
    }

    @Test func refusesToCopyAFolderIntoItself() throws {
        let folder = root.appendingPathComponent("Projects", isDirectory: true)
        let inner = folder.appendingPathComponent("Inner", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)

        let result = FileTransfer.copy([folder], into: inner)

        #expect(result.copied.isEmpty)
        #expect(result.failures.count == 1)
    }

    @Test func reportsEveryFailureAndKeepsGoing() throws {
        let good = root.appendingPathComponent("good.txt")
        try Data("ok".utf8).write(to: good)
        let missing = root.appendingPathComponent("missing.txt")
        let target = root.appendingPathComponent("Out", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let result = FileTransfer.copy([missing, good], into: target)

        #expect(result.copied.map(\.lastPathComponent) == ["good.txt"])
        #expect(result.failures.map(\.source) == [missing])
    }

    @Test func moveInNeverOverwrites() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("continent-move-\(UUID().uuidString)")
        let incoming = root.appendingPathComponent("incoming")
        let downloads = root.appendingPathComponent("Downloads")
        try fm.createDirectory(at: incoming, withIntermediateDirectories: true)
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: downloads.appendingPathComponent("IMG_1.heic"))
        let promised = incoming.appendingPathComponent("IMG_1.heic")
        try Data("new".utf8).write(to: promised)

        let moved = try FileTransfer.moveIn(promised, to: downloads)

        #expect(moved.lastPathComponent == "IMG_1 2.heic")
        #expect(try String(contentsOf: downloads.appendingPathComponent("IMG_1.heic"), encoding: .utf8) == "old")
        #expect(try String(contentsOf: moved, encoding: .utf8) == "new")
        #expect(!fm.fileExists(atPath: promised.path))
    }
}
