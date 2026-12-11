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
        CollapsedPresentation(seats: model.activities.seats)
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
            if model.isExpanded {
                // Open: solid through the camera strip, then fading to see-through over a blur,
                // like the iOS Dynamic Island. Closed stays solid black to hide the camera.
                BehindWindowBlur()
                shape.fill(IslandStyle.openFill(solidDepth: model.layout.topBarHeight, height: size.height))
            } else {
                shape.fill(Color.black)
            }
            if model.isExpanded {
                TrayPanelView(model: model, store: store, actions: actions)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            } else if presentation == .dual {
                DualWings(seats: model.activities.seats, layout: model.layout)
                    .transition(.opacity)
            } else if let activity = model.activities.current {
                CollapsedActivityView(activity: activity, layout: model.layout, actions: actions)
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
        .animation(IslandStyle.spring, value: model.activities.seats.map(\.kind))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The open island, direction B: a strip beside the camera, then the rail and one section.
/// 600 by 166 points of body: tabs and actions in the strip beside the camera, one section below.
struct TrayPanelView: View {
    let model: IslandModel
    let store: TrayStore
    let actions: IslandActions

    /// Room left clear for the camera in the strip at the top.
    private var cameraGap: CGFloat {
        model.layout.hasNotch ? model.layout.collapsedRect.width + 12 : 24
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            band
            // Fixed height, so an error banner pushes the section's rows down, not the strip up.
            VStack(alignment: .leading, spacing: 8) {
                if let message = model.errorMessage {
                    ErrorBanner(message: message) { model.errorMessage = nil }
                }
                section
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
            }
            .frame(height: IslandStyle.sectionHeight, alignment: .top)
            .clipped()
            .padding(.top, 10)
            .padding(.horizontal, IslandStyle.islandInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var section: some View {
        switch model.page {
        case .tray: TraySection(model: model, store: store, actions: actions)
        case .agents: AgentsSection(feed: model.shelf.aiUsage, hub: model.shelf.agents, settings: model.settings)
        case .murmur: MurmurSection(feed: model.shelf.murmur)
        case .shelf: ShelfView(settings: model.settings, services: model.shelf, actions: actions)
        case .music: MusicSection(model: model, actions: actions)
        case .messages:
            MessagesSection(feed: model.shelf.messages, settings: model.settings, openSettings: actions.openSettings)
                .onAppear { actions.allowTyping(model.settings.showMessages) }
                .onDisappear { actions.allowTyping(false) }
        case .notes:
            NotesSection(feed: model.shelf.notes)
                .onAppear { actions.allowTyping(true) }
                .onDisappear {
                    model.shelf.notes.saveNow()
                    actions.allowTyping(false)
                }
        }
    }

    /// Left of the camera: the section tabs. Right of it: the open section's actions, then settings.
    private var band: some View {
        HStack(spacing: 8) {
            IslandTabs(model: model, store: store)
            Spacer(minLength: cameraGap)
            switch model.page {
            case .tray:
                if !store.items.isEmpty {
                    IslandIconButton(systemName: "xmark.circle",
                                     help: "Clear the tray. Files on disk are not touched.", action: store.clear)
                }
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
            case .messages:
                EmptyView()
            case .notes:
                IslandIconButton(systemName: "square.and.pencil", help: "New note", action: model.shelf.notes.newNote)
                if let open = model.shelf.notes.openNote {
                    IslandIconButton(systemName: "folder", help: "Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([open])
                    }
                    IslandIconButton(systemName: "trash", help: "Move this note to the Trash") {
                        model.shelf.notes.trash(open)
                    }
                }
            }
            IslandIconButton(systemName: "gearshape", help: "Settings", action: actions.openSettings)
        }
        .frame(height: model.layout.topBarHeight)
        .padding(.horizontal, IslandStyle.islandInset)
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
