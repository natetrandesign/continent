import AppKit
import ContinentCore
import SwiftUI

// The open island's parts: the rail on the left, and one section beside it.
// Every row is 28 points, rail included, so each rail item lines up with the row beside it.

extension IslandPage {
    var title: String {
        switch self {
        case .tray: "Tray"
        case .agents: "Agents"
        case .murmur: "Murmur"
        case .shelf: "Shelf"
        case .music: "Music"
        case .notes: "Notes"
        }
    }

    /// Notes opens from its shelf card or the menu bar, so it has no tab.
    var hasTab: Bool { self != .notes }

    var symbolName: String {
        switch self {
        case .tray: "tray"
        case .agents: "chart.bar"
        case .murmur: "waveform"
        case .shelf: "square.grid.2x2"
        case .music: "music.note"
        case .notes: "note.text"
        }
    }
}

/// A quiet sentence-case label: column names, kinds, times. 11 point medium, secondary.
struct QuietLabel: View {
    let text: String
    var color: Color = IslandStyle.secondaryText

    init(_ text: String, color: Color = IslandStyle.secondaryText) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(IslandStyle.label)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// A key cap, for the shortcuts that exist.
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(IslandStyle.label)
            .foregroundStyle(IslandStyle.primaryText)
            .padding(.horizontal, 8)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(IslandStyle.tabFill))
    }
}

/// A plain text action in the strip beside the camera ("History", "Edit").
struct BandButton: View {
    let title: String
    var systemName: String?
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemName {
                    Image(systemName: systemName).font(IslandStyle.label)
                }
                Text(title).font(IslandStyle.label)
            }
            .foregroundStyle(hovering ? IslandStyle.primaryText : IslandStyle.secondaryText)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(hovering ? IslandStyle.rowFill : .clear))
            .contentShape(Capsule())
            .animation(IslandStyle.hoverCurve, value: hovering)
        }
        .buttonStyle(IslandPressStyle())
        .help(help)
        .accessibilityLabel(title)
        .onHover { hovering = $0 }
    }
}

// MARK: - Rail

/// The sections as tabs in the strip left of the camera. The open section shows its icon and
/// name on a capsule; the rest are icons. Every tab names itself on hover, and resting the
/// pointer on one for a moment opens it, so a click is optional.
struct IslandTabs: View {
    let model: IslandModel
    let store: TrayStore
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 2) {
            ForEach(IslandPage.allCases.filter(\.hasTab), id: \.self) { page in
                IslandTab(page: page, isSelected: model.page == page, help: help(for: page),
                          artwork: artwork(for: page), selection: selection) {
                    model.page = page
                }
            }
        }
        // Never squeezed: the strip's spacer gives way first.
        .fixedSize()
    }

    private func help(for page: IslandPage) -> String {
        switch page {
        case .tray:
            let count = store.items.count
            return count == 0 ? "Tray" : (count == 1 ? "Tray, 1 file" : "Tray, \(count) files")
        case .shelf: return "Shelf. Control Option V opens it from anywhere."
        case .music:
            guard model.settings.showNowPlaying, let track = model.nowPlaying.current else { return "Music" }
            return "Music: \(track.title)"
        case .agents, .murmur, .notes: return page.title
        }
    }

    /// The album art stands in for the Music icon while something plays.
    private func artwork(for page: IslandPage) -> Data? {
        guard page == .music, model.settings.showNowPlaying else { return nil }
        return model.nowPlaying.current?.artwork
    }
}

struct IslandTab: View {
    let page: IslandPage
    let isSelected: Bool
    let help: String
    let artwork: Data?
    let selection: Namespace.ID
    let select: () -> Void
    @State private var hovering = false
    /// The pending hover selection, cancelled if the pointer leaves first.
    @State private var dwell: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: select) {
            HStack(spacing: 4) {
                icon
                if isSelected {
                    Text(page.title)
                        .font(IslandStyle.bodyMedium)
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(1)
                        .fixedSize()
                        .transition(reduceMotion ? .opacity : .islandSwap)
                }
            }
            .padding(.horizontal, isSelected ? 8 : 0)
            .frame(minWidth: 28, minHeight: 28)
            .background {
                if isSelected {
                    Capsule().fill(IslandStyle.tabFill)
                        .matchedGeometryEffect(id: "selectedTab", in: selection)
                } else if hovering {
                    Capsule().fill(IslandStyle.rowFill)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(IslandPressStyle())
        .help(help)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(IslandStyle.hoverCurve, value: hovering)
        .onHover(perform: pointerMoved)
        .onDisappear { dwell?.cancel() }
    }

    private func pointerMoved(_ inside: Bool) {
        hovering = inside
        dwell?.cancel()
        dwell = nil
        guard inside, !isSelected else { return }
        dwell = Task { @MainActor in
            do {
                try await Task.sleep(for: IslandStyle.tabDwell)
            } catch {
                return  // the pointer left first
            }
            select()
        }
    }

    @ViewBuilder private var icon: some View {
        if let artwork {
            Artwork(data: artwork, size: 16, cornerRadius: 4)
        } else {
            Image(systemName: page.symbolName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? IslandStyle.primaryText : IslandStyle.secondaryText)
                .frame(width: 16)
        }
    }
}

struct ColumnHeader<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, IslandStyle.rowPaddingH)
            .frame(height: IslandStyle.headerHeight)
    }
}

// MARK: - Tray

struct TraySection: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 4) {
            if let download = LiveDownload(model.activities) {
                DownloadRow(download: download)
            }
            files
        }
    }

    @ViewBuilder private var files: some View {
        if store.items.isEmpty && store.pinnedFolders.isEmpty {
            EmptyTrayView(isDropTargeted: model.isDropTargeted, pinFolder: actions.pinFolder)
                .padding(.top, LiveDownload(model.activities) == nil ? IslandStyle.headerHeight + 4 : 0)
        } else {
            VStack(spacing: 4) {
                ColumnHeader {
                    QuietLabel("Name").padding(.leading, 24).frame(maxWidth: .infinity, alignment: .leading)
                    QuietLabel("Kind").frame(width: 56, alignment: .leading)
                    QuietLabel("Size").frame(width: 64, alignment: .trailing)
                }
                rows
            }
        }
    }

    private var rowCount: Int { store.pinnedFolders.count + store.items.count }

    /// Scrolls only when the rows don't fit, so a short tray stays a plain list.
    @ViewBuilder private var rows: some View {
        let list = VStack(spacing: 0) {
            ForEach(store.pinnedFolders, id: \.path) { folder in
                TrayRow(url: folder, kind: .pinnedFolder, onRemove: { store.unpin(folder) },
                        actions: actions, store: store, isDropTarget: model.dropTargetFolder == folder)
                    // Drops are routed in AppKit (IslandHostingView), so it needs the row frames.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        model.pinnedTileFrames[folder] = frame
                    }
                    .onDisappear { model.pinnedTileFrames[folder] = nil }
            }
            ForEach(store.items) { item in
                TrayRow(url: item.url, kind: .file, onRemove: { store.remove(item) }, actions: actions, store: store,
                        addedAt: item.id == store.items.first?.id ? store.addedAt[item.id] : nil)
                    // Dropping a row back on the tray moves it; the drop code needs the frames.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        model.itemTileFrames[item.id] = frame
                    }
                    .onDisappear { model.itemTileFrames[item.id] = nil }
            }
        }
        if rowCount > 3 {
            ScrollView(.vertical, showsIndicators: false) { list }
        } else {
            list.frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// One file or pinned folder in the tray. Drag it out to use it, double-click to open,
/// right-click for actions.
struct TrayRow: View {
    enum Kind { case file, pinnedFolder }

    let url: URL
    let kind: Kind
    let onRemove: () -> Void
    let actions: IslandActions
    let store: TrayStore
    /// A file drag is over this pinned folder.
    var isDropTarget = false
    /// When it was added in this session, for the green New label. Set on the newest file only.
    var addedAt: Date?
    @State private var hovering = false
    /// True from the first drag movement until SwiftUI ends or cancels the gesture.
    @GestureState private var dragStarted = false
    private let runner = FileActionRunner.shared

    /// How long a file counts as new.
    static let newFor: TimeInterval = 10 * 60

    /// On a disk that isn't plugged in. Kept in the tray, shown dimmed.
    private var isOffline: Bool { store.isOnDisconnectedVolume(url) }

    private var isDirectory: Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private var isNew: Bool {
        guard kind == .file, let addedAt else { return false }
        return Date().timeIntervalSince(addedAt) < Self.newFor
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 16, height: 16)
                    if kind == .pinnedFolder {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(IslandStyle.primaryText)
                            .offset(x: 3, y: 2)
                    }
                }
                Text(url.lastPathComponent)
                    .font(IslandStyle.body)
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if isNew { QuietLabel("New", color: IslandStyle.statusGood) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let progress = runner.progress(for: url) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(progress)
                        .font(IslandStyle.label)
                        .foregroundStyle(IslandStyle.secondaryText)
                        .lineLimit(1)
                }
                .frame(width: 132, alignment: .trailing)
            } else {
                QuietLabel(Self.kindText(url, isDirectory: isDirectory)).frame(width: 56, alignment: .leading)
                Group {
                    if hovering {
                        Button(action: onRemove) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(IslandStyle.primaryText)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(IslandStyle.surfaceHover))
                        }
                        .buttonStyle(IslandPressStyle())
                        .help(kind == .pinnedFolder ? "Unpin folder" : "Remove from tray")
                    } else {
                        QuietLabel(Self.sizeText(url, isDirectory: isDirectory))
                    }
                }
                .frame(width: 64, alignment: .trailing)
            }
        }
        .padding(.horizontal, IslandStyle.rowPaddingH)
        .frame(height: IslandStyle.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: IslandStyle.rowRadius, style: .continuous)
                .fill(hovering || isDropTarget ? IslandStyle.rowFill : .clear)
        )
        // The outline is only for a drag landing on a pinned folder; hover is just the lighter fill.
        .overlay(
            RoundedRectangle(cornerRadius: IslandStyle.rowRadius, style: .continuous)
                .strokeBorder(isDropTarget ? IslandStyle.dropHighlight : .clear, lineWidth: 1)
        )
        .animation(IslandStyle.hoverCurve, value: hovering)
        .opacity(isOffline ? 0.45 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        // Not `onDrag`: that hands receivers a temporary copy. See FileDragOut.
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($dragStarted) { _, started, _ in
                    guard !started else { return }
                    started = true
                    do {
                        try FileDragOut.begin(url)
                    } catch {
                        actions.showError(error.localizedDescription)
                    }
                }
        )
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            if kind == .file && isDirectory && !store.isPinned(url) {
                Button("Pin folder") {
                    do { try store.pin(url) } catch { actions.showError(error.localizedDescription) }
                }
            }
            if kind == .file && !isOffline {
                Divider()
                Button("Rename…") {
                    runner.rename(url, store: store, report: actions.showError)
                }
                fileActionItems
            }
            Divider()
            Button(kind == .pinnedFolder ? "Unpin folder" : "Remove from tray", action: onRemove)
        }
        .help(isOffline ? "\(url.path)\nIts disk isn't connected." : url.path)
    }

    /// "PDF", "JPEG", "Folder". The extension, or "File" when there is none.
    static func kindText(_ url: URL, isDirectory: Bool) -> String {
        if isDirectory && url.pathExtension.isEmpty { return "Folder" }
        let ext = url.pathExtension
        if ext.isEmpty { return "File" }
        return ext.lowercased() == "jpg" ? "JPEG" : ext.uppercased()
    }

    /// File size, or empty for a folder (sizing one means walking it).
    static func sizeText(_ url: URL, isDirectory: Bool) -> String {
        guard !isDirectory, let bytes = fileSize(url) else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func fileSize(_ url: URL) -> Int? {
        try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    }

    /// Zip, unzip, compress and convert, whichever fit this file. Conversions go in a submenu.
    @ViewBuilder var fileActionItems: some View {
        let available = FileActions.available(for: url)
        let conversions = available.filter { if case .convertImage = $0 { true } else { false } }
        ForEach(available.filter { !conversions.contains($0) }, id: \.self) { action in
            Button(action.title) { run(action) }
        }
        if !conversions.isEmpty {
            Menu("Convert to") {
                ForEach(conversions, id: \.self) { action in
                    if case .convertImage(let format) = action {
                        Button(format.title) { run(action) }
                    }
                }
            }
        }
    }

    private func run(_ action: FileAction) {
        runner.run(action, on: url, store: store, report: actions.showError)
    }
}

// MARK: - Agents

struct AgentsSection: View {
    let feed: AIUsageFeed
    let hub: AgentHub
    let settings: AppSettings

    var body: some View {
        if let request = hub.pending.last {
            AgentApprovalCard(request: request, hub: hub)
        } else if settings.showAgents && !hub.sessions.isEmpty {
            // The newest session still running opens with its timeline; the rest are rows, then plan limits.
            let expanded = hub.sessions.first { $0.state != .finished && $0.state != .failed }?.id
            let list = VStack(spacing: 0) {
                ForEach(hub.sessions) { session in
                    AgentSessionRow(session: session, hub: hub)
                    if session.id == expanded { AgentTimeline(session: session) }
                }
                providerRows
            }
            Group {
                if ShelfView.drawsWithoutScrolling {
                    list.frame(maxHeight: .infinity, alignment: .top)
                } else {
                    ScrollView(.vertical) { list }.scrollIndicators(.never)
                }
            }
            .onAppear { if feed.states.isEmpty { feed.refresh() } }
        } else {
            usage
        }
    }

    private var usage: some View {
        VStack(spacing: 4) {
            ColumnHeader {
                Spacer(minLength: 0)
                AgentsUpdatedNote(feed: feed)
            }
            providerRows
            Spacer(minLength: 0)
        }
        .onAppear { if feed.states.isEmpty { feed.refresh() } }
    }

    private var providerRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(AIProvider.allCases.enumerated()), id: \.element) { index, provider in
                ProviderRow(provider: provider, state: feed.states[provider] ?? .loading)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(IslandStyle.hairline).frame(height: 1) }
                    }
            }
        }
    }
}

/// One service on one row: its name, then each limit window side by side.
private struct ProviderRow: View {
    let provider: AIProvider
    let state: AIUsageFeed.State
    @Environment(\.islandAccent) private var accent

    var body: some View {
        HStack(spacing: 16) {
            name.frame(width: 60, alignment: .leading)
            switch state {
            case .loading:
                ProgressView().controlSize(.mini)
                Spacer(minLength: 0)
            case .failed(let message):
                Text(message)
                    .font(IslandStyle.label)
                    .foregroundStyle(IslandStyle.statusBad)
                    .lineLimit(1)
                    .help(message)
                Spacer(minLength: 0)
            case .loaded(let usage):
                ForEach(Array(usage.windows.prefix(2).enumerated()), id: \.offset) { _, window in
                    windowCell(window)
                }
                if usage.windows.count < 2 { Spacer(minLength: 0) }
            }
        }
        .padding(.horizontal, IslandStyle.rowPaddingH)
        .frame(height: IslandStyle.rowHeight)
        .accessibilityElement(children: .combine)
    }

    /// "5 hours", a bar of what's left, the percent, and when it resets.
    private func windowCell(_ window: UsageWindow) -> some View {
        let level = UsageLevel(leftPercent: window.leftPercent)
        let tint = IslandStyle.meterColor(for: level, accent: accent)
        return HStack(spacing: 8) {
            QuietLabel(window.label).frame(width: 42, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule().fill(tint).frame(width: geometry.size.width * window.leftPercent / 100)
                        .animation(IslandStyle.valueCurve, value: window.leftPercent)
                }
            }
            .frame(height: 4)
            // White while there is plenty left; yellow and red only as the window runs low.
            Text("\(Int(window.leftPercent.rounded()))%")
                .font(IslandStyle.body.monospacedDigit())
                .foregroundStyle(level == .plenty ? IslandStyle.primaryText : tint)
                .frame(width: 36, alignment: .trailing)
                .help("Under 50% left turns yellow, under 20% red.")
            QuietLabel(window.resetsAt.map { Self.resetText($0) } ?? "")
                .frame(width: 76, alignment: .trailing)
                .help(window.resetsAt?.formatted(date: .abbreviated, time: .shortened) ?? "")
        }
        .frame(maxWidth: .infinity)
    }

    /// Each service in the same type, so neither takes more of the row than the other.
    private var name: some View {
        Text(provider.name)
            .font(IslandStyle.bodyMedium)
            .foregroundStyle(IslandStyle.primaryText)
            .lineLimit(1)
    }

    /// "In 3h 40m" within a day, else "Tue 9:00 AM".
    static func resetText(_ date: Date, now: Date = .now) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return "Now" }
        if seconds < 86_400 {
            let minutes = Int(seconds / 60)
            return minutes < 60 ? "In \(max(minutes, 1))m" : "In \(minutes / 60)h \(minutes % 60)m"
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

/// "Updated 2 min ago" above the Agents table.
struct AgentsUpdatedNote: View {
    let feed: AIUsageFeed

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            QuietLabel(text(now: context.date))
        }
    }

    private func text(now: Date) -> String {
        guard let updated = feed.lastUpdated else { return "Not updated yet" }
        let minutes = Int(now.timeIntervalSince(updated) / 60)
        return minutes < 1 ? "Updated just now" : "Updated \(minutes) min ago"
    }
}

// MARK: - Murmur

struct MurmurSection: View {
    let feed: MurmurFeed
    @State private var copiedID: Int64?

    static let rowLimit = 3

    var body: some View {
        if let error = feed.errorMessage {
            Text(error)
                .font(IslandStyle.body)
                .foregroundStyle(IslandStyle.statusBad)
                .padding(.top, IslandStyle.headerHeight + 4)
                .padding(.horizontal, IslandStyle.rowPaddingH)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 4) {
                ColumnHeader {
                    QuietLabel("Time").frame(width: 56, alignment: .leading)
                    QuietLabel("Dictation").frame(maxWidth: .infinity, alignment: .leading)
                    QuietLabel("App").frame(width: 56, alignment: .trailing)
                }
                VStack(spacing: 0) {
                    ForEach(feed.recent.prefix(Self.rowLimit)) { dictation in
                        DictationRow(dictation: dictation, copied: copiedID == dictation.id) {
                            feed.copy(dictation)
                            copiedID = dictation.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                if copiedID == dictation.id { copiedID = nil }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Click to copy. A paste Murmur couldn't make is red; a copy just made is green.
private struct DictationRow: View {
    let dictation: MurmurDictation
    let copied: Bool
    let copy: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: copy) {
            HStack(spacing: 12) {
                Text(dictation.createdAt.map(Self.time) ?? "")
                    .font(IslandStyle.body.monospacedDigit())
                    .foregroundStyle(dictation.pasteFailed ? IslandStyle.statusBad : IslandStyle.secondaryText)
                    .lineLimit(1)
                    .frame(width: 56, alignment: .leading)
                Text(dictation.text)
                    .font(IslandStyle.body)
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if copied {
                        QuietLabel("Copied", color: IslandStyle.statusGood)
                    } else if dictation.pasteFailed {
                        QuietLabel("Failed", color: IslandStyle.statusBad)
                    } else {
                        QuietLabel(dictation.targetApp ?? "")
                    }
                }
                .frame(width: 56, alignment: .trailing)
            }
            .padding(.horizontal, IslandStyle.rowPaddingH)
            .frame(height: IslandStyle.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: IslandStyle.rowRadius, style: .continuous)
                    .fill(dictation.pasteFailed ? IslandStyle.statusBad.opacity(0.14) : (hovering ? IslandStyle.rowFill : .clear))
            )
            .animation(IslandStyle.hoverCurve, value: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(dictation.pasteFailed
              ? "Murmur couldn't paste this into \(dictation.targetApp ?? "the app"). Click to copy it.\n\n\(dictation.text)"
              : "Click to copy.\n\n\(dictation.text)")
        .onHover { hovering = $0 }
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Music

/// Where the current track is. Reads the position when the track or play state
/// changes and every few seconds after, and counts the time in between itself.
@MainActor @Observable
final class PlaybackClock {
    private(set) var position: TimeInterval?
    private(set) var syncedAt = Date()
    private(set) var errorMessage: String?

    #if DEBUG
    /// The preview renderer has no music app to ask.
    nonisolated(unsafe) static var previewPosition: TimeInterval?
    #endif

    func elapsed(at now: Date, isPlaying: Bool, duration: TimeInterval) -> TimeInterval? {
        guard let position else { return nil }
        let moved = isPlaying ? now.timeIntervalSince(syncedAt) : 0
        return min(max(position + moved, 0), duration)
    }

    /// Runs while the Music section is on screen; cancelled when it goes away.
    func follow(_ source: MediaSource) async {
        while !Task.isCancelled {
            sync(source)
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
    }

    func sync(_ source: MediaSource) {
        #if DEBUG
        if let preview = Self.previewPosition {
            position = preview
            syncedAt = .now
            return
        }
        #endif
        do {
            position = try MediaController.position(source)
            syncedAt = .now
            errorMessage = nil
        } catch {
            position = nil
            errorMessage = error.localizedDescription
        }
    }

    func seek(_ source: MediaSource, to seconds: TimeInterval) throws {
        try MediaController.seek(source, to: seconds)
        position = seconds
        syncedAt = .now
    }
}

/// Art, title and artist; a scrub bar with elapsed and remaining time; then
/// back, play or pause, and next. Three tiers in the island's 112 points.
struct MusicSection: View {
    let model: IslandModel
    let actions: IslandActions
    @State private var clock = PlaybackClock()

    var body: some View {
        Group {
            if model.settings.showNowPlaying, let track = model.nowPlaying.current {
                // Large art on the left; title, scrubber and controls beside it.
                HStack(alignment: .center, spacing: 16) {
                    Artwork(data: track.artwork, size: IslandStyle.sectionHeight - 8, cornerRadius: 12)
                        .accessibilityHidden(true)
                    VStack(spacing: 8) {
                        header(track)
                        progress(track)
                        transport(track)
                    }
                }
                .task(id: "\(track.source)|\(track.title)|\(track.isPlaying)") { await clock.follow(track.source) }
            } else {
                HStack(spacing: 12) {
                    Artwork(data: nil, size: 44, cornerRadius: 8)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.settings.showNowPlaying ? "Nothing playing" : "Now Playing is off")
                            .font(IslandStyle.hero)
                            .foregroundStyle(IslandStyle.primaryText)
                        if model.settings.showNowPlaying {
                            Text("Play something in Music or Spotify.")
                                .font(IslandStyle.body)
                                .foregroundStyle(IslandStyle.secondaryText)
                        } else {
                            Button("Open Settings", action: actions.openSettings)
                                .buttonStyle(IslandPillButtonStyle())
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func header(_ track: NowPlayingInfo) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(IslandStyle.hero)
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                    .help(track.title)
                Text(track.artist.isEmpty ? track.source.displayName : track.artist)
                    .font(IslandStyle.body)
                    .foregroundStyle(IslandStyle.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Waveform(isPlaying: track.isPlaying)
                .frame(width: 22, height: 14)
                .accessibilityHidden(true)
        }
    }

    /// Elapsed time, a bar you can click or drag to seek, and the time left.
    @ViewBuilder private func progress(_ track: NowPlayingInfo) -> some View {
        Group {
            if let message = clock.errorMessage {
                Text(message)
                    .font(IslandStyle.label)
                    .foregroundStyle(IslandStyle.danger)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let duration = track.duration, duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = clock.elapsed(at: context.date, isPlaying: track.isPlaying, duration: duration)
                    HStack(spacing: 8) {
                        Text(elapsed.map(Self.time) ?? "--:--")
                            .frame(width: 36, alignment: .leading)
                        ScrubBar(fraction: elapsed.map { $0 / duration }) { fraction in
                            do {
                                try clock.seek(track.source, to: fraction * duration)
                            } catch {
                                actions.showError(error.localizedDescription)
                            }
                        }
                        Text(elapsed.map { "-" + Self.time(duration - $0) } ?? "--:--")
                            .frame(width: 40, alignment: .trailing)
                    }
                    .font(IslandStyle.label.monospacedDigit())
                    .foregroundStyle(IslandStyle.secondaryText)
                }
            } else {
                Color.clear
            }
        }
        .frame(height: 14)
    }

    private func transport(_ track: NowPlayingInfo) -> some View {
        HStack(spacing: 32) {
            control("backward.fill", size: 17, label: "Previous track") { actions.media(.previous, track.source) }
            control(track.isPlaying ? "pause.fill" : "play.fill", size: 22, label: track.isPlaying ? "Pause" : "Play") {
                actions.media(.playPause, track.source)
            }
            control("forward.fill", size: 17, label: "Next track") { actions.media(.next, track.source) }
        }
        .frame(maxWidth: .infinity)
    }

    private func control(_ symbol: String, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Play and pause blur into each other instead of cutting.
            SwapSymbol(name: symbol, size: size, weight: .medium)
                .foregroundStyle(IslandStyle.primaryText)
                .frame(width: 36, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressStyle())
        .help(label)
        .accessibilityLabel(label)
    }

    /// 1:07, or 1:02:07 past an hour.
    static func time(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

/// A thin track that thickens on hover. Click or drag to seek; the seek happens on release.
private struct ScrubBar: View {
    @Environment(\.islandAccent) private var accent
    let fraction: Double?
    let seek: (Double) -> Void
    @State private var hovering = false
    @State private var dragFraction: Double?

    var body: some View {
        GeometryReader { geometry in
            let shown = dragFraction ?? fraction ?? 0
            ZStack(alignment: .leading) {
                Capsule().fill(IslandStyle.surfaceHover)
                Capsule()
                    .fill(accent)
                    .frame(width: geometry.size.width * min(max(shown, 0), 1))
            }
            .frame(height: hovering || dragFraction != nil ? 6 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in dragFraction = min(max(value.location.x / geometry.size.width, 0), 1) }
                    .onEnded { value in
                        let target = min(max(value.location.x / geometry.size.width, 0), 1)
                        dragFraction = nil
                        seek(target)
                    }
            )
        }
        .onHover { hovering = $0 }
        .animation(IslandStyle.hoverCurve, value: hovering)
        .accessibilityLabel("Playback position")
    }
}
