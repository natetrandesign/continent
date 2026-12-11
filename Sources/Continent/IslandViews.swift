import AppKit
import ContinentCore
import SwiftUI

/// Fills the island window. The island hangs from the top center and morphs between
/// the notch-sized shape and the open tray.
struct IslandRootView: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    /// How the closed island is drawn right now (ignored while open).
    private var presentation: CollapsedPresentation {
        CollapsedPresentation(model.activities.current)
    }

    private var size: CGSize {
        model.isExpanded
            ? model.layout.expandedRect.size
            : IslandMetrics.collapsedSize(for: model.layout, presentation: presentation)
    }

    private var shape: NotchShape {
        if model.isExpanded {
            return NotchShape(topRadius: IslandStyle.expandedTopRadius, bottomRadius: IslandStyle.expandedBottomRadius)
        }
        let radii = IslandStyle.collapsedRadii(presentation)
        return NotchShape(topRadius: radii.top, bottomRadius: radii.bottom)
    }

    /// Open, or a heads-up card hanging over other windows.
    private var isRaised: Bool {
        model.isExpanded || presentation == .peek
    }

    var body: some View {
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            if model.isExpanded {
                TrayPanelView(model: model, store: store, actions: actions)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            } else if let activity = model.activities.current {
                CollapsedActivityView(activity: activity, layout: model.layout)
                    .id(activity.kind)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay {
            // Over a pinned folder, that tile lights up instead.
            if model.isDropTargeted && model.dropTargetFolder == nil {
                shape.stroke(IslandStyle.dropHighlight, lineWidth: 1.5)
            }
        }
        // Two soft shadows read as more natural than one big one.
        .shadow(color: .black.opacity(isRaised ? 0.30 : 0), radius: 3, y: 2)
        .shadow(color: .black.opacity(isRaised ? 0.22 : 0), radius: 14, y: 8)
        .animation(IslandStyle.spring, value: presentation)
        .animation(IslandStyle.spring, value: model.activities.current?.kind)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The open island: header beside the camera, then the tray.
struct TrayPanelView: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    private var cameraGap: CGFloat {
        model.layout.hasNotch ? model.layout.collapsedRect.width + 24 : 24
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let message = model.errorMessage {
                ErrorBanner(message: message) { model.errorMessage = nil }
                    .padding(.horizontal, IslandStyle.sideInset)
            }
            if model.page == .shelf {
                ShelfView(settings: model.settings, services: model.shelf, actions: actions)
            } else {
                trayContent
            }
        }
        .padding(.bottom, IslandStyle.contentPadding - 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var trayContent: some View {
            HStack(alignment: .top, spacing: 10) {
                if let info = model.nowPlaying.current {
                    NowPlayingCard(info: info) { command in actions.media(command, info.source) }
                        .padding(.leading, IslandStyle.sideInset)
                }
                if store.items.isEmpty && store.pinnedFolders.isEmpty {
                    EmptyTrayView(isDropTargeted: model.isDropTargeted, pinFolder: actions.pinFolder)
                        .padding(.leading, model.nowPlaying.current == nil ? IslandStyle.sideInset : 0)
                        .padding(.trailing, IslandStyle.sideInset)
                } else {
                    tiles
                }
            }
    }

    private func tab(_ title: String, _ page: IslandPage) -> some View {
        Button(title) { model.page = page }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(model.page == page ? IslandStyle.primaryText : IslandStyle.secondaryText)
            .accessibilityAddTraits(model.page == page ? .isSelected : [])
    }

    private var header: some View {
        HStack(spacing: 10) {
            tab("Tray", .tray)
            tab("Shelf", .shelf)
            if model.page == .tray && !store.items.isEmpty {
                Text(store.items.count == 1 ? "1 file" : "\(store.items.count) files")
                    .font(.system(size: 12))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .monospacedDigit()
                // Destructive action sits on the left, away from the settings button.
                Button("Clear") { store.clear() }
                    .buttonStyle(IslandTextButtonStyle())
                    .help("Remove every file from the tray. Files on disk are not touched.")
            }
            Spacer(minLength: cameraGap)
            if model.page == .tray {
                IslandIconButton(systemName: "pin", help: "Pin a folder", action: actions.pinFolder)
            }
            IslandIconButton(systemName: "gearshape", help: "Settings", action: actions.openSettings)
        }
        .frame(height: model.layout.topBarHeight)
        .padding(.horizontal, IslandStyle.sideInset - 6)
    }

    private var tiles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.pinnedFolders, id: \.path) { folder in
                    TrayTile(
                        url: folder,
                        kind: .pinnedFolder,
                        onRemove: { store.unpin(folder) },
                        actions: actions,
                        store: store,
                        isDropTarget: model.dropTargetFolder == folder
                    )
                    // Drops are routed in AppKit (IslandHostingView), so it needs the tile frames.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        model.pinnedTileFrames[folder] = frame
                    }
                    .onDisappear { model.pinnedTileFrames[folder] = nil }
                }
                if !store.pinnedFolders.isEmpty && !store.items.isEmpty {
                    Rectangle()
                        .fill(IslandStyle.border)
                        .frame(width: 1, height: 64)
                        .padding(.horizontal, 4)
                }
                ForEach(store.items) { item in
                    TrayTile(
                        url: item.url,
                        kind: .file,
                        onRemove: { store.remove(item) },
                        actions: actions,
                        store: store
                    )
                    // Dropping a tile back on the tray moves it; the drop code needs the frames.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        model.itemTileFrames[item.id] = frame
                    }
                    .onDisappear { model.itemTileFrames[item.id] = nil }
                }
            }
            .padding(.leading, model.nowPlaying.current == nil ? IslandStyle.sideInset : 8)
            .padding(.trailing, IslandStyle.sideInset)
        }
        // Fade the edges so scrolling content doesn't hit a hard cut.
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.03),
                    .init(color: .black, location: 0.97),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
    }
}

struct TrayTile: View {
    enum Kind { case file, pinnedFolder }

    let url: URL
    let kind: Kind
    let onRemove: () -> Void
    let actions: IslandActions
    let store: TrayStore
    /// A file drag is over this pinned folder.
    var isDropTarget = false
    @State private var hovering = false
    /// True from the first drag movement until SwiftUI ends or cancels the gesture.
    @GestureState private var dragStarted = false
    private let runner = FileActionRunner.shared

    /// On a disk that isn't plugged in. Kept in the tray, shown dimmed.
    private var isOffline: Bool { store.isOnDisconnectedVolume(url) }

    private var isDirectory: Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    var body: some View {
        let tile = VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                if kind == .pinnedFolder {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.9)))
                        .offset(x: 3, y: 3)
                }
            }
            Text(url.lastPathComponent)
                .font(.system(size: 11))
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(width: IslandStyle.tileSize.width, height: IslandStyle.tileSize.height, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: IslandStyle.tileRadius)
                .fill(hovering || isDropTarget ? IslandStyle.surfaceHover : IslandStyle.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: IslandStyle.tileRadius)
                .strokeBorder(isDropTarget ? IslandStyle.dropHighlight : IslandStyle.border, lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(IslandStyle.primaryText)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color(white: 0.24)))
                }
                .buttonStyle(.plain)
                .help(kind == .pinnedFolder ? "Unpin folder" : "Remove from tray")
                .padding(4)
            }
        }
        .overlay {
            if let progress = runner.progress(for: url) {
                RoundedRectangle(cornerRadius: IslandStyle.tileRadius)
                    .fill(Color.black.opacity(0.85))
                    .overlay {
                        VStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(progress)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(IslandStyle.primaryText)
                        }
                    }
            }
        }
        .opacity(isOffline ? 0.45 : 1)
        .contentShape(RoundedRectangle(cornerRadius: IslandStyle.tileRadius))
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

        tile
    }
}

extension TrayTile {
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

struct EmptyTrayView: View {
    let isDropTargeted: Bool
    let pinFolder: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(IslandStyle.secondaryText)
            VStack(alignment: .leading, spacing: 3) {
                Text(isDropTargeted ? "Release to add to the tray" : "Drop files here to hold them")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(IslandStyle.primaryText)
                Text("Drag them back out whenever you need them.")
                    .font(.system(size: 12))
                    .foregroundStyle(IslandStyle.secondaryText)
            }
            Spacer(minLength: 12)
            Button("Pin a folder", action: pinFolder)
                .buttonStyle(IslandPillButtonStyle())
                // Text wraps when space is tight (beside the player card); the button never truncates.
                .fixedSize()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: IslandStyle.tileRadius)
                .strokeBorder(
                    isDropTargeted ? IslandStyle.dropHighlight : IslandStyle.border,
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
        )
    }
}

struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandStyle.danger)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Dismiss", action: dismiss)
                .buttonStyle(IslandTextButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: IslandStyle.tileRadius)
                .fill(IslandStyle.danger.opacity(0.14))
        )
    }
}
