import AppKit
import ContinentCore
import SwiftUI

/// What the closed island shows for the current activity.
struct CollapsedActivityView: View {
    let activity: LiveActivity
    let layout: IslandLayout
    var actions: IslandActions? = nil

    var body: some View {
        switch activity.content {
        case .nowPlaying(let info):
            NowPlayingWings(info: info, layout: layout)
        case .trackChanged(let info):
            PeekRow(layout: layout) {
                Artwork(data: info.artwork, size: 30, cornerRadius: 6)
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
                Spacer(minLength: 8)
                Waveform(isPlaying: info.isPlaying)
                    .frame(width: 20, height: 14)
            }
        case .batteryFull:
            PeekRow(layout: layout) {
                Image(systemName: "battery.100percent")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(IslandStyle.positive)
                Text("Fully charged")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                Spacer(minLength: 8)
                Text("Full")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.positive)
            }
        case .downloadProgress(let progress):
            HStack(spacing: 0) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                    .frame(width: IslandMetrics.wingWidth)
                Color.clear.frame(width: layout.collapsedRect.width)
                ProgressRing(fraction: progress.fraction)
                    .frame(width: 16, height: 16)
                    .frame(width: IslandMetrics.wingWidth)
            }
            .frame(height: layout.topBarHeight)
            .help(DownloadText.summary(progress))
        case .headphones(let battery):
            PeekRow(layout: layout) {
                Image(systemName: battery.model.symbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                Text(battery.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 8)
                HeadphoneLevels(battery: battery)
            }
        case .message(let message):
            PeekRow(layout: layout) {
                Avatar(initials: message.initials, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(message.groupName.map { "\(message.sender) in \($0)" } ?? message.sender)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                    Text(message.preview ?? "New message")
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if message.count > 1 {
                    CountBadge(count: message.count)
                }
            }
        case .agentApproval(let request):
            PeekRow(layout: layout) {
                PulsingDot(color: IslandStyle.statusWarn)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(request.agent) wants to use \(request.toolName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                    Text(request.detail.isEmpty ? request.project : request.detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(IslandStyle.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                // Approving takes the open island, where the buttons wait before they work.
                Text("REVIEW")
                    .font(IslandStyle.mono)
                    .tracking(IslandStyle.monoTracking)
                    .foregroundStyle(IslandStyle.statusWarn)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius).fill(IslandStyle.statusWarn.opacity(0.16)))
            }
        case .agentRunning(let summary):
            HStack(spacing: 0) {
                Image(systemName: "terminal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(IslandStyle.claudeCoral)
                    .frame(width: IslandMetrics.wingWidth)
                Color.clear.frame(width: layout.collapsedRect.width)
                AgentStateMark(state: summary.state)
                    .frame(width: IslandMetrics.wingWidth)
            }
            .frame(height: layout.topBarHeight)
            .help(AgentText.summary(summary))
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

/// Two activities at once: the primary's capsule left of the camera, the other's right of it.
struct DualWings: View {
    let seats: [LiveActivity]
    let layout: IslandLayout

    var body: some View {
        HStack(spacing: 0) {
            CompactCapsule(activity: seats[0], layout: layout)
                .frame(width: IslandMetrics.dualWingWidth)
            Color.clear.frame(width: layout.collapsedRect.width)
            if seats.count > 1 {
                CompactCapsule(activity: seats[1], layout: layout)
                    .frame(width: IslandMetrics.dualWingWidth)
            }
        }
        .frame(height: layout.topBarHeight)
    }
}

/// One activity squeezed into a wing: an icon and one short value.
struct CompactCapsule: View {
    let activity: LiveActivity
    let layout: IslandLayout

    private var glyphSize: CGFloat { max(14, layout.topBarHeight - 14) }

    var body: some View {
        HStack(spacing: 6) {
            switch activity.content {
            case .nowPlaying(let info), .trackChanged(let info):
                Artwork(data: info.artwork, size: glyphSize, cornerRadius: 4)
                Waveform(isPlaying: info.isPlaying).frame(width: 18, height: glyphSize * 0.7)
            case .volume(let level, let muted):
                symbol(CollapsedActivityView.volumeSymbol(level: level, muted: muted))
                value(muted ? "Off" : "\(Int((level * 100).rounded()))%")
            case .batteryLow(let percent):
                symbol(percent <= 10 ? "battery.0percent" : "battery.25percent", color: IslandStyle.danger)
                value("\(percent)%", color: IslandStyle.danger)
            case .charging(let percent):
                symbol("bolt.fill", color: IslandStyle.positive)
                value("\(percent)%")
            case .batteryFull:
                symbol("battery.100percent", color: IslandStyle.positive)
                value("Full", color: IslandStyle.positive)
            case .downloadProgress(let progress):
                symbol("arrow.down.doc.fill")
                ProgressRing(fraction: progress.fraction).frame(width: 14, height: 14)
            case .download:
                symbol("arrow.down.doc.fill")
                symbol("checkmark", color: IslandStyle.positive)
            case .trayAdded(_, let count):
                symbol("tray.and.arrow.down.fill", color: IslandStyle.trayHue)
                value("\(count)", color: IslandStyle.trayHue)
            case .usageLow(let provider, let leftPercent):
                value(provider == .claude ? "Claude" : "GPT")
                value("\(leftPercent)%", color: IslandStyle.statusBad)
            case .pasteFailed:
                symbol("waveform", color: IslandStyle.murmurHue)
                symbol("exclamationmark", color: IslandStyle.statusBad)
            case .headphones(let battery):
                symbol(battery.model.symbolName)
                value(battery.summary.map { "\($0)%" } ?? "--")
            case .message(let message):
                Avatar(initials: message.initials, size: glyphSize)
                CountBadge(count: message.count)
            case .agentApproval:
                symbol("terminal", color: IslandStyle.claudeCoral)
                PulsingDot(color: IslandStyle.statusWarn)
            case .agentRunning(let summary):
                symbol("terminal", color: IslandStyle.claudeCoral)
                AgentStateMark(state: summary.state)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func symbol(_ name: String, color: Color = IslandStyle.primaryText) -> some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
    }

    private func value(_ text: String, color: Color = IslandStyle.secondaryText) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// A ring that fills with progress, or spins when the total isn't known.
struct ProgressRing: View {
    let fraction: Double?
    @State private var spinning = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: 2.5)
            if let fraction {
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(IslandStyle.primaryText, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: fraction)
            } else {
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(IslandStyle.primaryText, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: spinning)
                    .onAppear { spinning = true }
            }
        }
        .accessibilityLabel(fraction.map { "\(Int($0 * 100)) percent downloaded" } ?? "Downloading")
    }
}

/// Initials in a circle, for message senders.
struct Avatar: View {
    let initials: String
    let size: CGFloat

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(LinearGradient(colors: [Color(white: 0.55), Color(white: 0.35)], startPoint: .top, endPoint: .bottom)))
            .accessibilityHidden(true)
    }
}

struct CountBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(Capsule().fill(IslandStyle.messageBlue))
    }
}

struct PulsingDot: View {
    let color: Color
    @State private var bright = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .opacity(bright ? 1 : 0.35)
            .animation(.easeInOut(duration: 0.8).repeatForever(), value: bright)
            .onAppear { bright = true }
    }
}

/// Working: a spinning ring. Waiting: a pulsing dot. Finished: a check. Failed: a cross.
struct AgentStateMark: View {
    let state: AgentSummary.State

    var body: some View {
        switch state {
        case .working: ProgressRing(fraction: nil).frame(width: 13, height: 13)
        case .waiting: PulsingDot(color: IslandStyle.statusWarn)
        case .finished:
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(IslandStyle.positive)
        case .failed:
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(IslandStyle.danger)
        }
    }
}

/// Left, right and case for AirPods; one number for other headphones.
struct HeadphoneLevels: View {
    let battery: HeadphoneBattery

    var body: some View {
        HStack(spacing: 8) {
            if battery.left != nil || battery.right != nil || battery.caseLevel != nil {
                level("L", battery.left)
                level("R", battery.right)
                level("Case", battery.caseLevel)
            } else {
                level("", battery.main)
            }
        }
    }

    @ViewBuilder private func level(_ label: String, _ percent: Int?) -> some View {
        if let percent {
            HStack(spacing: 3) {
                if !label.isEmpty {
                    Text(label).font(.system(size: 10)).foregroundStyle(IslandStyle.secondaryText)
                }
                Text("\(percent)%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(percent <= 20 ? IslandStyle.danger : IslandStyle.primaryText)
            }
            .fixedSize()
        }
    }
}

enum DownloadText {
    static func summary(_ progress: DownloadProgress) -> String {
        let name = progress.count > 1 ? "\(progress.count) downloads" : progress.fileName
        let soFar = ByteCountFormatter.string(fromByteCount: progress.bytesSoFar, countStyle: .file)
        guard let total = progress.totalBytes else { return "\(name): \(soFar) so far" }
        var text = "\(name): \(soFar) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
        if let left = progress.secondsLeft {
            let formatter = DateComponentsFormatter()
            formatter.unitsStyle = .abbreviated
            formatter.allowedUnits = left >= 3600 ? [.hour, .minute] : [.minute, .second]
            text += ", \(formatter.string(from: left) ?? "") left"
        }
        return text
    }
}

enum AgentText {
    static func summary(_ summary: AgentSummary) -> String {
        let who = summary.count > 1 ? "\(summary.count) Claude Code sessions" : "Claude Code in \(summary.project)"
        switch summary.state {
        case .working: return "\(who): working"
        case .waiting: return "\(who): waiting for you"
        case .finished: return "\(who): finished"
        case .failed: return "\(who): stopped with an error"
        }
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
