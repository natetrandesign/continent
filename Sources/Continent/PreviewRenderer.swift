#if DEBUG
import AppKit
import ContinentCore
import SwiftUI

/// Debug builds only: `Continent --render-previews <folder>` writes PNGs of the island's
/// states and exits. Used to check the look without a notch or screen-recording access.
@MainActor
enum PreviewRenderer {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-previews"), flag + 1 < args.count else { return }
        let output = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
        do {
            try render(to: output)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Preview render failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func render(to output: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let samples = output.appendingPathComponent("samples", isDirectory: true)
        try fm.createDirectory(at: samples, withIntermediateDirectories: true)
        let files = ["Contact sheet.pdf", "IMG_2041.jpg", "Shot list v3.docx", "Booth overlay.png", "Notes.txt"]
        for name in files {
            try Data("sample".utf8).write(to: samples.appendingPathComponent(name))
        }
        let folder = samples.appendingPathComponent("Client deliveries", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let notched = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            safeAreaTop: 32, auxiliaryLeftWidth: 662, auxiliaryRightWidth: 662
        )
        let plain = NotchGeometry.layout(
            screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1410),
            safeAreaTop: 0, auxiliaryLeftWidth: nil, auxiliaryRightWidth: nil
        )

        let emptyStore = TrayStore(defaults: try scratchDefaults())
        let fullStore = TrayStore(defaults: try scratchDefaults())
        fullStore.add(files.reversed().map { samples.appendingPathComponent($0) })
        try fullStore.pin(folder)

        try write(plain, expanded: false, store: emptyStore, to: output.appendingPathComponent("1-no-notch-collapsed.png"))
        try write(plain, expanded: true, store: emptyStore, to: output.appendingPathComponent("2-no-notch-empty.png"))
        try write(notched, expanded: true, store: fullStore, to: output.appendingPathComponent("3-notch-tray.png"))
        try write(notched, expanded: true, store: fullStore, error: "Shot list v3.docx no longer exists.",
                  to: output.appendingPathComponent("4-notch-error.png"))
        try writeTiles(store: fullStore, to: output.appendingPathComponent("5-tiles.png"))

        // Phase 2: live activities.
        let track = NowPlayingInfo(
            title: "Nocturne in E-flat", artist: "Night Office", album: "Evening",
            isPlaying: true, duration: 245, source: .music, artwork: try sampleArtwork()
        )
        let playing = ActivityCenter(autoExpire: false)
        playing.post(.nowPlaying(track))
        let nowPlaying = NowPlayingStore()
        nowPlaying.current = track
        let playerSettings = AppSettings(defaults: try scratchDefaults())
        try save(
            FloatingPlayerView(store: nowPlaying, settings: playerSettings, send: { _, _ in },
                               openSettings: {}, close: {}),
            to: output.appendingPathComponent("floating-player-playing.png")
        )
        try save(
            FloatingPlayerView(store: NowPlayingStore(), settings: playerSettings, send: { _, _ in },
                               openSettings: {}, close: {}),
            to: output.appendingPathComponent("floating-player-empty.png")
        )

        try write(notched, expanded: false, store: emptyStore, activities: playing, nowPlaying: nowPlaying,
                  to: output.appendingPathComponent("6-notch-now-playing.png"))
        try write(plain, expanded: false, store: emptyStore, activities: playing, nowPlaying: nowPlaying,
                  to: output.appendingPathComponent("7-no-notch-now-playing.png"))
        try write(notched, expanded: true, store: emptyStore, activities: playing, nowPlaying: nowPlaying,
                  to: output.appendingPathComponent("8-notch-tray-with-player.png"))

        let headsUps: [(String, ActivityContent)] = [
            ("9-volume", .volume(level: 0.62, muted: false)),
            ("10-download", .download(fileName: "Stella Booth contract signed.pdf", byteCount: 2_480_000, folderName: "Downloads")),
            ("11-battery-low", .batteryLow(percent: 9)),
            ("12-charging", .charging(percent: 41)),
        ]
        for (name, content) in headsUps {
            let center = ActivityCenter(autoExpire: false)
            center.post(.nowPlaying(track))
            center.post(content, duration: 5)
            try write(notched, expanded: false, store: emptyStore, activities: center, nowPlaying: nowPlaying,
                      to: output.appendingPathComponent("\(name).png"))
        }
    }

    private static let previewActions = IslandActions(
        pinFolder: {}, openSettings: {},
        showError: { _ in }, media: { _, _ in }
    )

    /// A warm gradient standing in for album art.
    private static func sampleArtwork() throws -> Data {
        let image = NSImage(size: NSSize(width: 120, height: 120), flipped: false) { rect in
            NSGradient(colors: [
                NSColor(red: 0.90, green: 0.78, blue: 0.43, alpha: 1),
                NSColor(red: 0.85, green: 0.22, blue: 0.17, alpha: 1),
                NSColor(red: 0.04, green: 0.05, blue: 0.14, alpha: 1),
            ])?.draw(in: rect, angle: -60)
            return true
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }

    /// The renderer can't draw ScrollView contents, so tiles get their own image.
    private static func writeTiles(store: TrayStore, to url: URL) throws {
        let actions = previewActions
        let view = HStack(spacing: 8) {
            ForEach(store.items) { item in
                TrayTile(url: item.url, kind: .file, onRemove: {}, actions: actions, store: store)
            }
        }
        .padding(IslandStyle.contentPadding)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        try save(view, to: url)
    }

    private static func scratchDefaults() throws -> UserDefaults {
        guard let defaults = UserDefaults(suiteName: "continent-preview-\(UUID().uuidString)") else {
            throw CocoaError(.featureUnsupported)
        }
        return defaults
    }

    private static func write(
        _ layout: IslandLayout,
        expanded: Bool,
        store: TrayStore,
        error: String? = nil,
        activities: ActivityCenter? = nil,
        nowPlaying: NowPlayingStore? = nil,
        to url: URL
    ) throws {
        let settings = AppSettings(defaults: try scratchDefaults())
        let model = IslandModel(
            layout: layout,
            settings: settings,
            shelf: ShelfServices(settings: settings),
            activities: activities ?? ActivityCenter(autoExpire: false),
            nowPlaying: nowPlaying ?? NowPlayingStore()
        )
        model.isExpanded = expanded
        model.errorMessage = error
        let actions = previewActions
        // Grey backdrop standing in for a desktop, so the black island is visible.
        let view = ZStack(alignment: .top) {
            Color(red: 0.42, green: 0.45, blue: 0.52)
            Color.black.frame(height: layout.topBarHeight)
                .opacity(layout.hasNotch ? 0 : 0.25)
            IslandRootView(model: model, store: store, actions: actions)
        }
        .frame(width: layout.windowFrame.width + 80, height: layout.windowFrame.height + 20)
        .environment(\.colorScheme, .dark)

        try save(view, to: url)
    }

    private static func save(_ view: some View, to url: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }
}
#endif
