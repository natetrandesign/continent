import AppKit
import ContinentCore
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let settings: AppSettings
    private let store: TrayStore
    private let onDisplaysChanged: () -> Void
    private let onActivitiesChanged: () -> Void
    private var window: NSWindow?

    init(
        settings: AppSettings,
        store: TrayStore,
        onDisplaysChanged: @escaping () -> Void,
        onActivitiesChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.store = store
        self.onDisplaysChanged = onDisplaysChanged
        self.onActivitiesChanged = onActivitiesChanged
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 480, height: 620),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Continent settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(
                settings: settings,
                store: store,
                onDisplaysChanged: onDisplaysChanged,
                onActivitiesChanged: onActivitiesChanged
            ))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Registered, whether or not macOS still wants the user to approve it.
    static var isOn: Bool { status == .enabled || status == .requiresApproval }

    /// What to tell the user about the current status, if anything.
    static var note: String? {
        switch status {
        case .requiresApproval:
            "macOS needs your approval before Continent can open at login. Turn Continent on in Login Items."
        case .notFound:
            "macOS can't find Continent as a login item. Move Continent to Applications, open it from there, and try again."
        default:
            nil
        }
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let store: TrayStore
    let onDisplaysChanged: () -> Void
    let onActivitiesChanged: () -> Void

    @State private var openAtLogin = LoginItem.isOn
    @State private var loginNote = LoginItem.note
    @State private var loginError: String?
    @State private var pinError: String?

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { setOpenAtLogin($0) }
                ))
                if let loginError {
                    Text(loginError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                if let loginNote {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(loginNote)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        if LoginItem.status == .requiresApproval {
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        }
                    }
                }
                LabeledContent("Hover delay") {
                    HStack {
                        Slider(value: $settings.hoverDelay, in: 0...0.6, step: 0.05)
                            .frame(width: 180)
                        Text(String(format: "%.2f s", settings.hoverDelay))
                            .monospacedDigit()
                            .frame(width: 52, alignment: .trailing)
                    }
                }
                Toggle("Show the island on displays without a notch", isOn: $settings.showOnDisplaysWithoutNotch)
                    .onChange(of: settings.showOnDisplaysWithoutNotch) { onDisplaysChanged() }
            }

            Section {
                Toggle("Now Playing from Music and Spotify", isOn: $settings.showNowPlaying)
                    .onChange(of: settings.showNowPlaying) { onActivitiesChanged() }
                Toggle("Volume changes", isOn: $settings.showVolume)
                    .onChange(of: settings.showVolume) { onActivitiesChanged() }
                Toggle("Low battery and charging", isOn: $settings.showBattery)
                    .onChange(of: settings.showBattery) { onActivitiesChanged() }
                Toggle("Finished downloads", isOn: $settings.showDownloads)
                    .onChange(of: settings.showDownloads) { onActivitiesChanged() }
            } header: {
                Text("Live activities")
            } footer: {
                Text("macOS asks once for permission to control Music and Spotify, and to read your Downloads folder.")
                    .foregroundStyle(.secondary)
            }

            Section("Pinned folders") {
                if store.pinnedFolders.isEmpty {
                    Text("Pinned folders stay in the tray. Files dropped on them are copied in.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.pinnedFolders, id: \.path) { folder in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(folder.lastPathComponent)
                            Text(folder.deletingLastPathComponent().path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("Unpin") { store.unpin(folder) }
                    }
                }
                if let pinError {
                    Text(pinError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Button("Pin a folder…") {
                    pinError = FolderPicker.pickAndPin(into: store)
                }
            }

            Section("Tray") {
                LabeledContent("Files in the tray") {
                    Text("\(store.items.count)").monospacedDigit()
                }
                Button("Clear tray", role: .destructive) { store.clear() }
                    .disabled(store.items.isEmpty)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)
        // Approval happens in System Settings; pick it up when the user comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginItem()
        }
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            loginError = nil
        } catch {
            loginError = "Couldn't change the login item: \(error.localizedDescription)"
        }
        refreshLoginItem()
    }

    private func refreshLoginItem() {
        openAtLogin = LoginItem.isOn
        loginNote = LoginItem.note
    }
}
