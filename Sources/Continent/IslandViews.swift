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

/// The open island, direction B: a strip beside the camera, then the rail and one section.
/// 704 by 232 points: 32 to the side of the content, 16 below the strip and below the content.
struct TrayPanelView: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    /// Room left clear for the camera in the strip at the top.
    private var cameraGap: CGFloat {
        model.layout.hasNotch ? model.layout.collapsedRect.width + 24 : 24
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            band
            if let message = model.errorMessage {
                ErrorBanner(message: message) { model.errorMessage = nil }
                    .padding(.horizontal, IslandStyle.islandInset)
                    .padding(.top, 8)
            }
            HStack(alignment: .top, spacing: IslandStyle.gutter) {
                IslandRail(model: model, store: store, actions: actions)
                section
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(.top, 16)
            .padding(.horizontal, IslandStyle.islandInset)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var section: some View {
        switch model.page {
        case .tray: TraySection(model: model, store: store, actions: actions)
        case .agents: AgentsSection(feed: model.shelf.aiUsage, showError: actions.showError)
        case .murmur: MurmurSection(feed: model.shelf.murmur)
        case .shelf: ShelfView(settings: model.settings, services: model.shelf, actions: actions)
        case .music: MusicSection(model: model, actions: actions)
        }
    }

    /// Left of the camera: what's in the section, and its one destructive action.
    /// Right of it: the section's other action, the shortcut that opens the island, settings.
    private var band: some View {
        HStack(spacing: 8) {
            if model.page == .agents {
                AgentsUpdatedNote(feed: model.shelf.aiUsage)
            } else {
                MonoLabel(summary)
            }
            if model.page == .tray && !store.items.isEmpty {
                BandButton(title: "Clear", help: "Remove every file from the tray. Files on disk are not touched.") {
                    store.clear()
                }
            }
            Spacer(minLength: cameraGap)
            switch model.page {
            case .tray:
                IslandIconButton(systemName: "pin", help: "Pin a folder", action: actions.pinFolder)
            case .agents:
                IslandIconButton(systemName: "arrow.clockwise", help: "Refresh now. Refreshes on its own every 5 minutes.",
                                 action: model.shelf.aiUsage.refresh)
            case .murmur:
                BandButton(title: "History", help: "Open the full history to search and copy") {
                    MurmurHistoryWindow.shared.show(feed: model.shelf.murmur)
                }
            case .shelf:
                BandButton(title: "Edit", help: "Choose the shelf's widgets in Settings", action: actions.openSettings)
            case .music:
                EmptyView()
            }
            KeyCap(text: "⌃⌥V")
                .help("Control Option V opens the island on the Shelf.")
            IslandIconButton(systemName: "gearshape", help: "Settings", action: actions.openSettings)
        }
        .frame(height: model.layout.topBarHeight)
        .padding(.horizontal, IslandStyle.islandInset)
    }

    private var summary: String {
        switch model.page {
        case .tray:
            let count = store.items.count
            return count == 0 ? "Tray empty" : (count == 1 ? "1 file" : "\(count) files")
        case .agents:
            return "Plan limits"  // shown as "Updated N min ago" instead
        case .murmur:
            guard let count = model.shelf.murmur.totalCount else { return "Dictations" }
            return count == 1 ? "1 dictation" : "\(count) dictations"
        case .shelf:
            let count = model.settings.shelf.widgets.count
            return count == 1 ? "1 widget" : "\(count) widgets"
        case .music:
            guard model.settings.showNowPlaying, let track = model.nowPlaying.current else { return "Nothing playing" }
            return track.isPlaying ? "Now playing" : "Paused"
        }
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
