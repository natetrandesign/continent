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
        }
    }

    var symbolName: String {
        switch self {
        case .tray: "tray"
        case .agents: "chart.bar"
        case .murmur: "waveform"
        case .shelf: "square.grid.2x2"
        case .music: "music.note"
        }
    }

    /// Used on the section's rail icon and its peeks only.
    var hue: Color {
        switch self {
        case .tray: IslandStyle.trayHue
        case .agents: IslandStyle.agentsHue
        case .murmur: IslandStyle.murmurHue
        case .shelf: IslandStyle.shelfHue
        case .music: IslandStyle.musicHue
        }
    }
}

/// Small uppercase monospaced label: column names, kinds, sizes, times.
struct MonoLabel: View {
    let text: String
    var color: Color = IslandStyle.secondaryText

    init(_ text: String, color: Color = IslandStyle.secondaryText) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(IslandStyle.mono)
            .tracking(IslandStyle.monoTracking)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// A key cap, for the shortcuts that exist.
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(IslandStyle.primaryText)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius).fill(Color.white.opacity(0.10)))
    }
}

/// A plain text action in the strip beside the camera ("Clear", "Refresh").
struct BandButton: View {
    let title: String
    var systemName: String?
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemName {
                    Image(systemName: systemName).font(.system(size: 10, weight: .semibold))
                }
                Text(title.uppercased())
                    .font(IslandStyle.mono)
                    .tracking(IslandStyle.monoTracking)
            }
            .foregroundStyle(hovering ? IslandStyle.primaryText : IslandStyle.secondaryText)
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius).fill(hovering ? IslandStyle.rowFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}

// MARK: - Rail

struct IslandRail: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    var body: some View {
        // Five items fill the rail: 24 + 5 x 28 = 164 of 168 points.
        VStack(alignment: .leading, spacing: 0) {
            ForEach(IslandPage.allCases, id: \.self) { page in
                RailItem(page: page, isSelected: model.page == page, accessory: accessory(for: page)) {
                    model.page = page
                }
            }
        }
        // Level with the first row beside it: below the column labels.
        .padding(.top, IslandStyle.headerHeight + 4)
        .frame(width: IslandStyle.railWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func accessory(for page: IslandPage) -> RailItem.Accessory {
        switch page {
        case .tray: return store.items.isEmpty ? .none : .count(store.items.count)
        case .shelf: return .key("⌃⌥V")
        case .agents, .murmur: return .none
        case .music:
            guard model.settings.showNowPlaying, let info = model.nowPlaying.current else { return .none }
            return .player(info) { command in actions.media(command, info.source) }
        }
    }
}

struct RailItem: View {
    enum Accessory {
        case none
        case count(Int)
        case key(String)
        /// Back, play or pause, and next, so music is one click from any section.
        case player(NowPlayingInfo, send: (MediaController.Command) -> Void)
    }

    let page: IslandPage
    let isSelected: Bool
    let accessory: Accessory
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        // Not a Button: the player controls inside it need their own clicks.
        HStack(spacing: 8) {
            icon.frame(width: 16)
            Text(page.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? IslandStyle.primaryText : IslandStyle.secondaryText)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
            switch accessory {
            case .none: EmptyView()
            case .count(let count): MonoLabel("\(count)")
            case .key(let key): KeyCap(text: key)
            case .player(let info, let send): RailTransport(info: info, send: send)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: IslandStyle.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: IslandStyle.rowRadius)
                .fill(isSelected || hovering ? IslandStyle.rowFill : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
    }

    /// The section's icon, or the album art while music plays.
    @ViewBuilder private var icon: some View {
        if case .player(let info, _) = accessory, info.artwork != nil {
            Artwork(data: info.artwork, size: 16, cornerRadius: 3)
        } else {
            Image(systemName: page.symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(page.hue)
        }
    }
}

/// Small back, play or pause, and next buttons for the Music rail item.
private struct RailTransport: View {
    let info: NowPlayingInfo
    let send: (MediaController.Command) -> Void

    var body: some View {
        HStack(spacing: 0) {
            control("backward.fill", "Previous track") { send(.previous) }
            control(info.isPlaying ? "pause.fill" : "play.fill", info.isPlaying ? "Pause" : "Play") { send(.playPause) }
            control("forward.fill", "Next track") { send(.next) }
        }
        .help("\(info.title) by \(info.artist)")
    }

    private func control(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
                .frame(width: 18, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Column labels above a section's rows.
struct ColumnHeader<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, 8)
            .frame(height: IslandStyle.headerHeight)
    }
}

// MARK: - Tray

struct TraySection: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    var body: some View {
        if store.items.isEmpty && store.pinnedFolders.isEmpty {
            EmptyTrayView(isDropTargeted: model.isDropTargeted, pinFolder: actions.pinFolder)
                .padding(.top, IslandStyle.headerHeight + 4)
        } else {
            VStack(spacing: 4) {
                ColumnHeader {
                    MonoLabel("Name").padding(.leading, 24).frame(maxWidth: .infinity, alignment: .leading)
                    MonoLabel("Kind").frame(width: 48, alignment: .leading)
                    MonoLabel("Size").frame(width: 64, alignment: .trailing)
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
        if rowCount > 5 {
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
                            .font(.system(size: 6, weight: .bold))
                            .foregroundStyle(IslandStyle.primaryText)
                            .offset(x: 3, y: 2)
                    }
                }
                Text(url.lastPathComponent)
                    .font(.system(size: 12))
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if isNew { MonoLabel("New", color: IslandStyle.statusGood) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let progress = runner.progress(for: url) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(progress)
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.secondaryText)
                        .lineLimit(1)
                }
                .frame(width: 124, alignment: .trailing)
            } else {
                MonoLabel(Self.kindText(url, isDirectory: isDirectory)).frame(width: 48, alignment: .leading)
                Group {
                    if hovering {
                        Button(action: onRemove) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(IslandStyle.primaryText)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color(white: 0.24)))
                        }
                        .buttonStyle(.plain)
                        .help(kind == .pinnedFolder ? "Unpin folder" : "Remove from tray")
                    } else {
                        MonoLabel(Self.sizeText(url, isDirectory: isDirectory))
                    }
                }
                .frame(width: 64, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: IslandStyle.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: IslandStyle.rowRadius)
                .fill(hovering || isDropTarget ? IslandStyle.rowFill : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: IslandStyle.rowRadius)
                .strokeBorder(isDropTarget ? IslandStyle.dropHighlight : (hovering ? IslandStyle.focusRing : .clear), lineWidth: 1)
        )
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
        return ext.lowercased() == "jpg" ? "JPEG" : ext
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
    let showError: (String) -> Void

    var body: some View {
        VStack(spacing: 4) {
            ColumnHeader {
                MonoLabel("Service").frame(width: 64, alignment: .leading)
                MonoLabel("Window").frame(width: 56, alignment: .leading)
                Spacer(minLength: 0)
                MonoLabel("Left").frame(width: 40, alignment: .trailing)
                    .help("Green 50% or more, yellow under 50%, red under 20%.")
                MonoLabel("Resets").frame(width: 96, alignment: .trailing)
            }
            VStack(spacing: 0) {
                ForEach(Array(AIProvider.allCases.enumerated()), id: \.element) { index, provider in
                    ProviderRows(provider: provider, state: feed.states[provider] ?? .loading)
                        .overlay(alignment: .top) {
                            if index > 0 { Rectangle().fill(IslandStyle.rowFill).frame(height: 1) }
                        }
                }
                AppOnlyRow(showError: showError)
                    .overlay(alignment: .top) { Rectangle().fill(IslandStyle.rowFill).frame(height: 1) }
            }
            Spacer(minLength: 0)
        }
        .onAppear { if feed.states.isEmpty { feed.refresh() } }
    }
}

private struct ProviderRows: View {
    let provider: AIProvider
    let state: AIUsageFeed.State

    var body: some View {
        VStack(spacing: 0) { rows }
    }

    @ViewBuilder private var rows: some View {
        switch state {
        case .loading:
            row(first: true) {
                ProgressView().controlSize(.mini)
                Spacer(minLength: 0)
            }
        case .failed(let message):
            row(first: true) {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(IslandStyle.statusBad)
                    .lineLimit(1)
                    .help(message)
                Spacer(minLength: 0)
            }
        case .loaded(let usage):
            ForEach(Array(usage.windows.enumerated()), id: \.offset) { index, window in
                windowRow(window, index: index)
            }
        }
    }

    private func windowRow(_ window: UsageWindow, index: Int) -> some View {
        let level = UsageLevel(leftPercent: window.leftPercent)
        let color = IslandStyle.color(for: level)
        return HStack(spacing: 12) {
            Group {
                // The service name once, on its first row; no plan names.
                if index == 0 { name } else { Color.clear }
            }
            .frame(width: 64, alignment: .leading)
            MonoLabel(window.label).frame(width: 56, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule().fill(color).frame(width: geometry.size.width * window.leftPercent / 100)
                }
            }
            .frame(height: 4)
            Text("\(Int(window.leftPercent.rounded()))%")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 40, alignment: .trailing)
            MonoLabel(window.resetsAt.map { Self.resetText($0) } ?? "")
                .frame(width: 96, alignment: .trailing)
                .help(window.resetsAt?.formatted(date: .abbreviated, time: .shortened) ?? "")
        }
        .padding(.horizontal, 8)
        .frame(height: IslandStyle.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private func row(first: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12) {
            name.frame(width: 64, alignment: .leading)
            content()
        }
        .padding(.horizontal, 8)
        .frame(height: IslandStyle.rowHeight)
    }

    /// Each service's own color and type. Names and colors only: no logos.
    private var name: some View {
        Text(provider.name)
            .font(provider == .claude
                  ? .system(size: 13, weight: .medium, design: .serif)
                  : .system(size: 13, weight: .semibold))
            .foregroundStyle(provider == .claude ? IslandStyle.claudeCoral : IslandStyle.primaryText)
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

/// Services that don't share their plan limits with other apps. Their row opens the app,
/// where the limits are shown. Names and colors only: no logos.
enum AppOnlyService: CaseIterable {
    case gemini
    case grok

    var name: String {
        switch self {
        case .gemini: "Gemini"
        case .grok: "Grok"
        }
    }

    var nameColor: Color {
        switch self {
        case .gemini: Color(red: 0x47 / 255, green: 0x96 / 255, blue: 0xE3 / 255)
        case .grok: IslandStyle.primaryText
        }
    }

    /// The installed app, or nil. Grok is a Safari web app, so it's found by name, not bundle id.
    var appURL: URL? {
        switch self {
        case .gemini:
            return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.GeminiMacOS")
        case .grok:
            let folders = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
            ]
            return folders.map { $0.appendingPathComponent("Grok.app") }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
    }
}

/// Gemini and Grok on one row: each name, then a link that opens its app.
private struct AppOnlyRow: View {
    let showError: (String) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach(AppOnlyService.allCases, id: \.self) { service in
                HStack(spacing: 12) {
                    Text(service.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(service.nameColor)
                        .lineLimit(1)
                        .frame(width: 64, alignment: .leading)
                    if let url = service.appURL {
                        BandButton(title: "Open", help: "\(service.name) shows its limits only in its own app. Opens it.") {
                            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                                guard let error else { return }
                                DispatchQueue.main.async {
                                    showError("Couldn't open \(service.name): \(error.localizedDescription)")
                                }
                            }
                        }
                        // Text lines up with the Window column; the padding is the hover fill.
                        .padding(.leading, -6)
                    } else {
                        MonoLabel("Not installed")
                    }
                }
            }
            Spacer(minLength: 0)
            MonoLabel("Limits in app")
        }
        .padding(.horizontal, 8)
        .frame(height: IslandStyle.rowHeight)
    }
}

/// "Updated 2 min ago" in the strip beside the camera on the Agents section.
struct AgentsUpdatedNote: View {
    let feed: AIUsageFeed

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            MonoLabel(text(now: context.date))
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

    static let rowLimit = 5

    var body: some View {
        if let error = feed.errorMessage {
            Text(error)
                .font(.system(size: 12))
                .foregroundStyle(IslandStyle.statusBad)
                .padding(.top, IslandStyle.headerHeight + 4)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 4) {
                ColumnHeader {
                    MonoLabel("Time").frame(width: 64, alignment: .leading)
                    MonoLabel("Dictation").frame(maxWidth: .infinity, alignment: .leading)
                    MonoLabel("App").frame(width: 64, alignment: .trailing)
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
                MonoLabel(dictation.createdAt.map(Self.time) ?? "",
                          color: dictation.pasteFailed ? IslandStyle.statusBad : IslandStyle.secondaryText)
                    .frame(width: 64, alignment: .leading)
                Text(dictation.text)
                    .font(.system(size: 12))
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if copied {
                        MonoLabel("Copied", color: IslandStyle.statusGood)
                    } else if dictation.pasteFailed {
                        MonoLabel("Failed", color: IslandStyle.statusBad)
                    } else {
                        MonoLabel(dictation.targetApp ?? "")
                    }
                }
                .frame(width: 64, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .frame(height: IslandStyle.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: IslandStyle.rowRadius)
                    .fill(dictation.pasteFailed ? IslandStyle.statusBad.opacity(0.14) : (hovering ? IslandStyle.rowFill : .clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: IslandStyle.rowRadius)
                    .strokeBorder(hovering ? IslandStyle.focusRing : .clear, lineWidth: 1)
            )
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

/// The floating player's layout, sized up for the island: art, title and artist,
/// then back, play or pause in a circle, and next.
struct MusicSection: View {
    let model: IslandModel
    let actions: IslandActions

    private static let artSize: CGFloat = 96

    var body: some View {
        HStack(spacing: 16) {
            if model.settings.showNowPlaying, let track = model.nowPlaying.current {
                Artwork(data: track.artwork, size: Self.artSize, cornerRadius: IslandStyle.tileRadius)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .lineLimit(2)
                        .help(track.title)
                    Text(track.artist.isEmpty ? track.source.displayName : track.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(IslandStyle.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    control("backward.fill", label: "Previous track") { actions.media(.previous, track.source) }
                    control(track.isPlaying ? "pause.fill" : "play.fill", label: track.isPlaying ? "Pause" : "Play",
                            primary: true) { actions.media(.playPause, track.source) }
                    control("forward.fill", label: "Next track") { actions.media(.next, track.source) }
                }
            } else {
                Artwork(data: nil, size: Self.artSize, cornerRadius: IslandStyle.tileRadius)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.settings.showNowPlaying ? "Nothing playing" : "Now Playing is off")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(IslandStyle.primaryText)
                    if model.settings.showNowPlaying {
                        Text("Play something in Music or Spotify.")
                            .font(.system(size: 13))
                            .foregroundStyle(IslandStyle.secondaryText)
                    } else {
                        Button("Open Settings", action: actions.openSettings)
                            .buttonStyle(IslandPillButtonStyle())
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func control(_ symbol: String, label: String, primary: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: primary ? 18 : 15, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
                .frame(width: 48, height: 48)
                .background(primary ? IslandStyle.surfaceHover : .clear, in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
