import AppKit
import ContinentCore
import SwiftUI

@MainActor
final class FloatingPlayerController {
    private let store: NowPlayingStore
    private let settings: AppSettings
    private let openSettings: () -> Void
    private var panel: NSPanel?

    init(store: NowPlayingStore, settings: AppSettings, openSettings: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.openSettings = openSettings
    }

    var isVisible: Bool { panel?.isVisible == true }

    func show() {
        guard !isVisible else { return }
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = FloatingPlayerView.size
        let origin = panel?.frame.origin ?? CGPoint(x: visible.maxX - size.width - 24, y: visible.minY + 24)
        let frame = fittedFrame(CGRect(origin: origin, size: size), in: visible)
        let panel = self.panel ?? makePanel(frame: frame)
        let host = NSHostingView(rootView: FloatingPlayerView(
            store: store,
            settings: settings,
            send: MediaController.send,
            openSettings: { [weak self] in
                self?.hide()
                self?.openSettings()
            },
            close: { [weak self] in self?.hide() }
        ))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func restoreVisiblePosition() {
        guard let panel, panel.isVisible,
              let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        panel.setFrame(fittedFrame(panel.frame, in: screen.visibleFrame), display: true)
    }

    private func fittedFrame(_ frame: CGRect, in visible: CGRect) -> CGRect {
        CGRect(x: max(visible.minX, min(frame.minX, visible.maxX - frame.width)),
               y: max(visible.minY, min(frame.minY, visible.maxY - frame.height)),
               width: frame.width, height: frame.height)
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.title = "Continent floating player"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        return panel
    }
}

struct FloatingPlayerView: View {
    static let size = CGSize(width: 420, height: 72)

    let store: NowPlayingStore
    let settings: AppSettings
    let send: @MainActor (MediaController.Command, MediaSource) throws -> Void
    let openSettings: () -> Void
    let close: () -> Void

    @State private var playbackError: String?
    private let padding: CGFloat = 12
    private let radius: CGFloat = 24

    var body: some View {
        HStack(spacing: 10) {
            if settings.showNowPlaying, let track = store.current {
                cover(track.artwork)
                metadata(track)
                Spacer(minLength: 0)
                transport(track)
            } else {
                cover(nil)
                emptyMessage
                Spacer(minLength: 0)
            }
            IslandIconButton(systemName: "xmark", help: "Close floating player", action: close)
        }
        .padding(padding)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(red: 0.072, green: 0.078, blue: 0.098), in: RoundedRectangle(cornerRadius: radius))
        .overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(IslandStyle.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
        .onChange(of: store.current?.title) { playbackError = nil }
        .onChange(of: store.current?.source) { playbackError = nil }
    }

    private func cover(_ data: Data?) -> some View {
        Artwork(data: data, size: 48, cornerRadius: radius - padding)
            .accessibilityHidden(true)
    }

    private var emptyMessage: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(settings.showNowPlaying ? "Nothing playing" : "Now Playing is off")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
            if settings.showNowPlaying {
                Text("Play something in Music or Spotify.")
                    .font(.system(size: 11))
                    .foregroundStyle(IslandStyle.secondaryText)
            } else {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(IslandPillButtonStyle())
            }
        }
    }

    private func metadata(_ track: NowPlayingInfo) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(2)
                .help(track.title)
            if let playbackError {
                Text("Playback control failed")
                    .foregroundStyle(IslandStyle.danger)
                    .help(playbackError)
                    .accessibilityLabel(playbackError)
            } else {
                Text(track.artist.isEmpty ? track.source.displayName : track.artist)
                    .foregroundStyle(IslandStyle.secondaryText)
            }
        }
        .font(.system(size: 11))
        .lineLimit(1)
    }

    private func transport(_ track: NowPlayingInfo) -> some View {
        HStack(spacing: 4) {
            control("backward.fill", label: "Previous track") { perform(.previous, on: track.source) }
            control(track.isPlaying ? "pause.fill" : "play.fill", label: track.isPlaying ? "Pause" : "Play",
                    primary: true) { perform(.playPause, on: track.source) }
            control("forward.fill", label: "Next track") { perform(.next, on: track.source) }
        }
    }

    private func control(_ symbol: String, label: String, primary: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: primary ? 15 : 12, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
                .frame(width: 38, height: 38)
                .background(primary ? IslandStyle.surfaceHover : .clear, in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func perform(_ command: MediaController.Command, on source: MediaSource) {
        do {
            try send(command, source)
            playbackError = nil
        } catch {
            playbackError = error.localizedDescription
        }
    }
}
