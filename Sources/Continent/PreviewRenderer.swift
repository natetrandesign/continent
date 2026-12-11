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
        // Four files and a folder: five rows, the most that show without scrolling
        // (the renderer can't draw a ScrollView).
        fullStore.add(files.prefix(2).reversed().map { samples.appendingPathComponent($0) })
        try fullStore.pin(folder)

        try write(plain, expanded: false, store: emptyStore, to: output.appendingPathComponent("1-no-notch-collapsed.png"))
        try write(plain, expanded: true, store: emptyStore, to: output.appendingPathComponent("2-no-notch-empty.png"))
        try write(notched, expanded: true, store: fullStore, to: output.appendingPathComponent("3-notch-tray.png"))
        try write(notched, expanded: true, store: fullStore, error: "Shot list v3.docx no longer exists.",
                  to: output.appendingPathComponent("4-notch-error.png"))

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

        // Direction B: the other sections and the colored heads-ups.
        try writeSections(notched, store: fullStore, to: output)
        try write(notched, expanded: true, store: fullStore, activities: playing, nowPlaying: nowPlaying,
                  page: .music, to: output.appendingPathComponent("18-notch-music.png"))
        try write(notched, expanded: true, store: fullStore, page: .music,
                  to: output.appendingPathComponent("19-notch-music-empty.png"))
        ShelfView.drawsWithoutScrolling = true
        try write(notched, expanded: true, store: fullStore, page: .shelf,
                  to: output.appendingPathComponent("20-notch-shelf.png"))
        ShelfView.drawsWithoutScrolling = false
    }

    private static func writeSections(_ layout: IslandLayout, store: TrayStore, to output: URL) throws {
        let settings = AppSettings(defaults: try scratchDefaults())
        let shelf = ShelfServices(settings: settings)
        let now = Date()
        shelf.aiUsage.showForPreview([
            ProviderUsage(provider: .claude, plan: "Max", windows: [
                UsageWindow(label: "5 hours", usedPercent: 84, resetsAt: now.addingTimeInterval(3 * 3600 + 40 * 60)),
                UsageWindow(label: "Week", usedPercent: 11, resetsAt: now.addingTimeInterval(4 * 86_400)),
            ], fetchedAt: now),
            ProviderUsage(provider: .chatGPT, plan: "Plus", windows: [
                UsageWindow(label: "5 hours", usedPercent: 18, resetsAt: now.addingTimeInterval(2 * 3600)),
                UsageWindow(label: "Week", usedPercent: 51, resetsAt: now.addingTimeInterval(5 * 86_400)),
            ], fetchedAt: now),
        ], updated: now.addingTimeInterval(-120))
        let minute: TimeInterval = 60
        shelf.murmur.showForPreview([
            MurmurDictation(id: 5, createdAt: now.addingTimeInterval(-2 * minute),
                            text: "Dr. Taylor.", targetApp: "ChatGPT", status: MurmurDictation.pasteFailedStatus),
            MurmurDictation(id: 4, createdAt: now.addingTimeInterval(-9 * minute),
                            text: "Move the overlay proof to Friday and send the client the new strip.",
                            targetApp: "Mail", status: "pasted"),
            MurmurDictation(id: 3, createdAt: now.addingTimeInterval(-31 * minute),
                            text: "Rows stay 28 points, the rail lines up with them.", targetApp: "Claude", status: "pasted"),
            MurmurDictation(id: 2, createdAt: now.addingTimeInterval(-64 * minute),
                            text: "Book the venue walkthrough for Tuesday at four.", targetApp: "Notes", status: "pasted"),
            MurmurDictation(id: 1, createdAt: now.addingTimeInterval(-90 * minute),
                            text: "Testing the audio.", targetApp: "Claude", status: "pasted"),
        ], total: 103)
        try write(layout, expanded: true, store: store, page: .agents, shelf: shelf, settings: settings,
                  to: output.appendingPathComponent("13-notch-agents.png"))
        try write(layout, expanded: true, store: store, page: .murmur, shelf: shelf, settings: settings,
                  to: output.appendingPathComponent("14-notch-murmur.png"))
        // The shelf cards that are off by default, with the sample data above.
        settings.shelf = ShelfLayout([.timer, .stayAwake, .aiUsage, .murmur])
        ShelfView.drawsWithoutScrolling = true
        try write(layout, expanded: true, store: store, page: .shelf, shelf: shelf, settings: settings,
                  to: output.appendingPathComponent("21-notch-shelf-optional.png"))
        settings.shelf = ShelfLayout([.murmur, .stats])
        try write(layout, expanded: true, store: store, page: .shelf, shelf: shelf, settings: settings,
                  to: output.appendingPathComponent("22-notch-shelf-optional-2.png"))
        ShelfView.drawsWithoutScrolling = false

        let headsUps: [(String, ActivityContent)] = [
            ("15-tray-added", .trayAdded(firstName: "Contact sheet.pdf", count: 1)),
            ("16-usage-low", .usageLow(provider: .claude, leftPercent: 16)),
            ("17-paste-failed", .pasteFailed(text: "Dr. Taylor.")),
        ]
        for (name, content) in headsUps {
            let center = ActivityCenter(autoExpire: false)
            center.post(content, duration: content.kind == .usageLow ? nil : 5)
            try write(layout, expanded: false, store: store, activities: center,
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
        page: IslandPage = .tray,
        shelf: ShelfServices? = nil,
        settings: AppSettings? = nil,
        to url: URL
    ) throws {
        let settings = try settings ?? AppSettings(defaults: scratchDefaults())
        let model = IslandModel(
            layout: layout,
            settings: settings,
            shelf: shelf ?? ShelfServices(settings: settings),
            activities: activities ?? ActivityCenter(autoExpire: false),
            nowPlaying: nowPlaying ?? NowPlayingStore()
        )
        model.isExpanded = expanded
        model.page = page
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
