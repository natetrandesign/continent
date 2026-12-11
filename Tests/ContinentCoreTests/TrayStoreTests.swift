import Foundation
import Testing
@testable import ContinentCore

@MainActor
struct TrayStoreTests {
    let folder: URL
    let defaults: UserDefaults
    let suiteName: String

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("continent-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        suiteName = "continent-tests-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    @Test func addsNewestFilesFirstAndSkipsDuplicates() throws {
        let store = TrayStore(defaults: defaults)
        let a = try makeFile("a.txt")
        let b = try makeFile("b.txt")
        #expect(store.add([a]).isEmpty)
        #expect(store.add([b, a]).isEmpty)
        #expect(store.items.map(\.url.lastPathComponent) == ["b.txt", "a.txt"])
    }

    @Test func reportsWhatEachAddPutInTheTray() throws {
        let store = TrayStore(defaults: defaults)
        let a = try makeFile("a.txt")
        let b = try makeFile("b.txt")
        var reported: [[String]] = []
        store.onAdd = { reported.append($0.map(\.url.lastPathComponent)) }
        store.add([a])
        store.add([a])  // already there: nothing added, nothing reported
        store.add([b])
        #expect(reported == [["a.txt"], ["b.txt"]])
        #expect(store.addedAt[store.items[0].id] != nil)
    }

    @Test func reportsMissingFilesAndNonFileURLs() throws {
        let store = TrayStore(defaults: defaults)
        let gone = folder.appendingPathComponent("gone.txt")
        let web = try #require(URL(string: "https://example.com/file.txt"))
        let errors = store.add([gone, web])
        #expect(errors == [.missing("gone.txt"), .notAFile("https://example.com/file.txt")])
        #expect(store.items.isEmpty)
    }

    @Test func traySurvivesARelaunch() throws {
        let a = try makeFile("a.txt")
        let first = TrayStore(defaults: defaults)
        first.add([a])
        try first.pin(folder)

        let second = TrayStore(defaults: defaults)
        #expect(second.items.map(\.url.path) == [a.standardizedFileURL.path])
        #expect(second.pinnedFolders.map(\.path) == [folder.standardizedFileURL.path])
    }

    @Test func pinningAFileThrows() throws {
        let store = TrayStore(defaults: defaults)
        let a = try makeFile("a.txt")
        #expect(throws: TrayError.notAFolder("a.txt")) { try store.pin(a) }
        #expect(store.pinnedFolders.isEmpty)
    }

    @Test func pinningTwiceKeepsOneEntry() throws {
        let store = TrayStore(defaults: defaults)
        try store.pin(folder)
        try store.pin(folder)
        #expect(store.pinnedFolders.count == 1)
        store.unpin(folder)
        #expect(store.pinnedFolders.isEmpty)
    }

    @Test func pruneDropsDeletedFiles() throws {
        let store = TrayStore(defaults: defaults)
        let a = try makeFile("a.txt")
        let b = try makeFile("b.txt")
        store.add([a, b])
        try FileManager.default.removeItem(at: a)
        #expect(store.pruneMissing() == ["a.txt"])
        #expect(store.items.map(\.url.lastPathComponent) == ["b.txt"])
    }

    @Test func pruneKeepsThingsOnDisconnectedDisks() throws {
        let offline = "/Volumes/Continent test disk \(UUID().uuidString)"
        defaults.set(["\(offline)/Shoot/raw.cr3"], forKey: TrayStore.Keys.items)
        defaults.set(["\(offline)/Clients"], forKey: TrayStore.Keys.pinnedFolders)
        let store = TrayStore(defaults: defaults)
        let gone = try makeFile("gone.txt")
        store.add([gone])
        try FileManager.default.removeItem(at: gone)

        #expect(store.pruneMissing() == ["gone.txt"])
        #expect(store.items.map(\.url.path) == ["\(offline)/Shoot/raw.cr3"])
        #expect(store.pinnedFolders.map(\.path) == ["\(offline)/Clients"])
        #expect(store.isOnDisconnectedVolume(URL(fileURLWithPath: "\(offline)/Clients")))
    }

    @Test func volumeRootOnlyForOtherDisks() {
        #expect(TrayStore.volumeRoot(of: URL(fileURLWithPath: "/Users/me/a.txt")) == nil)
        #expect(TrayStore.volumeRoot(of: URL(fileURLWithPath: "/Volumes/T7/x/y.mov"))?.path == "/Volumes/T7")
        #expect(TrayStore.volumeRoot(of: URL(fileURLWithPath: "/Volumes")) == nil)
    }

    @Test func removeAndClear() throws {
        let store = TrayStore(defaults: defaults)
        store.add([try makeFile("a.txt"), try makeFile("b.txt")])
        store.remove(store.items[0])
        #expect(store.items.count == 1)
        store.clear()
        #expect(store.items.isEmpty)
        #expect(TrayStore(defaults: defaults).items.isEmpty)
    }
}
