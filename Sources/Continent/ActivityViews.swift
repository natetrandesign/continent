import AppKit
import ContinentCore
import SwiftUI

/// What the closed island shows for the current activity.
struct CollapsedActivityView: View {
    let activity: LiveActivity
    let layout: IslandLayout

    var body: some View {
        switch activity.content {
        case .nowPlaying(let info):
            NowPlayingWings(info: info, layout: layout)
        case .volume(let level, let muted):
            PeekRow(layout: layout) {
                Image(systemName: Self.volumeSymbol(level: level, muted: muted))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                    .frame(width: 22)
                LevelBar(value: muted ? 0 : level)
                Text(muted ? "Muted" : "\(Int((level * 100).rounded()))%")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        case .batteryLow(let percent):
            PeekRow(layout: layout) {
                Image(systemName: percent <= 10 ? "battery.0percent" : "battery.25percent")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(IslandStyle.danger)
                Text("Battery low")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                Spacer(minLength: 8)
                Text("\(percent)%")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.danger)
                    .monospacedDigit()
            }
        case .charging(let percent):
            PeekRow(layout: layout) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.positive)
                Text("Charging")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                Spacer(minLength: 8)
                Text("\(percent)%")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .monospacedDigit()
            }
        case .download(let fileName, let byteCount, let folderName):
            PeekRow(layout: layout) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                VStack(alignment: .leading, spacing: 1) {
                    Text(fileName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)) in \(folderName)")
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.secondaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(IslandStyle.positive)
            }
        case .trayAdded(let firstName, let count):
            PeekRow(layout: layout) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(IslandStyle.trayHue)
                VStack(alignment: .leading, spacing: 1) {
                    Text(firstName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(count == 1 ? "Added to tray" : "\(count) files added to tray")
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.trayHue)
                }
                Spacer(minLength: 8)
            }
        case .usageLow(let provider, let leftPercent):
            UsageLowWings(provider: provider, leftPercent: leftPercent, layout: layout)
        case .pasteFailed(let text):
            PeekRow(layout: layout) {
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(IslandStyle.murmurHue)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                    Text("Paste failed")
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.statusBad)
                }
                Spacer(minLength: 8)
                // Clicking the island opens Murmur, where the row copies on click.
                Text("OPEN")
                    .font(IslandStyle.mono)
                    .tracking(IslandStyle.monoTracking)
                    .foregroundStyle(IslandStyle.statusBad)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius).fill(IslandStyle.statusBad.opacity(0.16)))
            }
        }
    }

    static func volumeSymbol(level: Double, muted: Bool) -> String {
        if muted || level == 0 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// Album art on the left of the camera, a moving waveform on the right.
struct NowPlayingWings: View {
    let info: NowPlayingInfo
    let layout: IslandLayout

    var body: some View {
        let artSize = max(16, layout.topBarHeight - 10)
        HStack(spacing: 0) {
            Artwork(data: info.artwork, size: artSize, cornerRadius: 5)
                .frame(width: IslandMetrics.wingWidth)
            Color.clear.frame(width: layout.collapsedRect.width)
            Waveform(isPlaying: info.isPlaying)
                .frame(width: 22, height: artSize * 0.6)
                .frame(width: IslandMetrics.wingWidth)
        }
        .frame(height: layout.topBarHeight)
        .help("\(info.title) by \(info.artist)")
    }
}

/// A plan window under 20%: the service on the left of the camera, what's left on the right.
struct UsageLowWings: View {
    let provider: AIProvider
    let leftPercent: Int
    let layout: IslandLayout

    var body: some View {
        HStack(spacing: 0) {
            Text(provider.name)
                .font(provider == .claude
                      ? .system(size: 12, weight: .medium, design: .serif)
                      : .system(size: 12, weight: .semibold))
                .foregroundStyle(provider == .claude ? IslandStyle.claudeCoral : IslandStyle.primaryText)
                .lineLimit(1)
                .frame(width: IslandMetrics.statusWingWidth)
            Color.clear.frame(width: layout.collapsedRect.width)
            HStack(spacing: 6) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule().fill(IslandStyle.statusBad)
                            .frame(width: geometry.size.width * CGFloat(leftPercent) / 100)
                    }
                }
                .frame(width: 36, height: 4)
                Text("\(leftPercent)%")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IslandStyle.statusBad)
            }
            .frame(width: IslandMetrics.statusWingWidth)
        }
        .frame(height: layout.topBarHeight)
        .help("\(provider.name) has \(leftPercent)% left in a plan window.")
    }
}

/// The lower row of a heads-up card. The strip beside the camera stays empty.
struct PeekRow<Content: View>: View {
    let layout: IslandLayout
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: layout.topBarHeight)
            HStack(spacing: 10) { content }
                .padding(.horizontal, 20)
                .frame(height: IslandMetrics.peekRowHeight)
        }
    }
}

struct LevelBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(IslandStyle.surfaceHover)
                Capsule()
                    .fill(IslandStyle.primaryText)
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: 6)
        .animation(.easeOut(duration: 0.12), value: value)
    }
}

/// Decorative bars. They move while music plays; they don't follow the real audio
/// (that would need audio-capture permission).
struct Waveform: View {
    let isPlaying: Bool
    private let phases: [Double] = [0.0, 1.3, 2.1, 0.7]
    private let speeds: [Double] = [5.1, 6.7, 4.3, 7.4]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isPlaying)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                HStack(alignment: .center, spacing: 2.5) {
                    ForEach(phases.indices, id: \.self) { index in
                        let wave = (sin(time * speeds[index] + phases[index]) + 1) / 2
                        let height = isPlaying ? 0.25 + 0.75 * wave : 0.2
                        Capsule()
                            .fill(IslandStyle.primaryText)
                            .frame(width: 3, height: max(3, proxy.size.height * height))
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
    }
}

struct Artwork: View {
    let data: Data?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    IslandStyle.surfaceHover
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(IslandStyle.secondaryText)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// Player card in the open island. Same height and corner radius as a tray tile.
struct NowPlayingCard: View {
    let info: NowPlayingInfo
    let send: (MediaController.Command) -> Void

    private static let padding: CGFloat = 8
    private static let artSize: CGFloat = 52

    var body: some View {
        HStack(spacing: 10) {
            // Nested corners: card radius minus padding.
            Artwork(data: info.artwork, size: Self.artSize, cornerRadius: IslandStyle.tileRadius - Self.padding)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(info.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                    Text(info.artist.isEmpty ? info.source.displayName : info.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.secondaryText)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    control("backward.fill", help: "Previous track") { send(.previous) }
                    control(info.isPlaying ? "pause.fill" : "play.fill", help: info.isPlaying ? "Pause" : "Play") {
                        send(.playPause)
                    }
                    control("forward.fill", help: "Next track") { send(.next) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Self.padding)
        .frame(width: 236, height: IslandStyle.tileSize.height)
        .background(RoundedRectangle(cornerRadius: IslandStyle.tileRadius).fill(IslandStyle.surface))
        .overlay(RoundedRectangle(cornerRadius: IslandStyle.tileRadius).strokeBorder(IslandStyle.border, lineWidth: 1))
    }

    private func control(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        IslandIconButton(systemName: symbol, help: help, action: action)
    }
}
