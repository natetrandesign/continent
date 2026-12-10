import AppKit
import ContinentCore
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let settings: AppSettings
    private let store: TrayStore
    private let onDisplaysChanged: () -> Void
    private var window: NSWindow?

    init(settings: AppSettings, store: TrayStore, onDisplaysChanged: @escaping () -> Void) {
        self.settings = settings
        self.store = store
        self.onDisplaysChanged = onDisplaysChanged
    }

    func show() {
        if window == nil {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 480, height: 470),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "Continent settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(
                settings: settings,
                store: store,
                onDisplaysChanged: onDisplaysChanged
            ))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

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

    @State private var openAtLogin = LoginItem.isEnabled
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
        .frame(width: 480, height: 470)
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            loginError = nil
        } catch {
            loginError = "Couldn't change the login item: \(error.localizedDescription)"
        }
        openAtLogin = LoginItem.isEnabled
    }
}
