import AppKit
import ContinentCore
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let settings: AppSettings
    private let store: TrayStore
    private let shelf: ShelfServices
    private let onDisplaysChanged: () -> Void
    private let onActivitiesChanged: () -> Void
    private var window: NSWindow?

    init(
        settings: AppSettings,
        store: TrayStore,
        shelf: ShelfServices,
        onDisplaysChanged: @escaping () -> Void,
        onActivitiesChanged: @escaping () -> Void
    ) {
        self.settings = settings
        self.store = store
        self.shelf = shelf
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
                shelf: shelf,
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
    let shelf: ShelfServices
    let onDisplaysChanged: () -> Void
    let onActivitiesChanged: () -> Void

    @State private var citySearch = ""
    @State private var placeResults: [WeatherPlace] = []
    @State private var weatherError: String?
    @State private var searching = false
    @State private var openAtLogin = LoginItem.isOn
    @State private var loginNote = LoginItem.note
    @State private var loginError: String?
    @State private var pinError: String?
    @State private var trackError: String?
    @State private var hooksInstalled = ClaudeHookSetup.isInstalled()
    @State private var hookError: String?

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
                AccentPicker(settings: settings)
            }

            Section {
                Toggle("Now Playing from Music and Spotify", isOn: $settings.showNowPlaying)
                    .onChange(of: settings.showNowPlaying) { onActivitiesChanged() }
                Toggle("Volume changes", isOn: $settings.showVolume)
                    .onChange(of: settings.showVolume) { onActivitiesChanged() }
                Toggle("Low battery and charging", isOn: $settings.showBattery)
                    .onChange(of: settings.showBattery) { onActivitiesChanged() }
                Toggle("Downloads, with progress", isOn: $settings.showDownloads)
                    .onChange(of: settings.showDownloads) { onActivitiesChanged() }
                Toggle("Headphones connecting, with battery", isOn: $settings.showHeadphones)
                    .onChange(of: settings.showHeadphones) { onActivitiesChanged() }
            } header: {
                Text("Live activities")
            } footer: {
                Text("macOS asks once for permission to control Music and Spotify, to read your Downloads folder, and to use Bluetooth.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Show Claude Code sessions", isOn: $settings.showAgents)
                    .onChange(of: settings.showAgents) { shelf.apply() }
                if let error = shelf.agents.errorMessage {
                    Text(error).foregroundStyle(.red).font(.callout)
                }
                HStack {
                    if hooksInstalled {
                        Text("Hooks are installed.")
                        Spacer()
                        Button("Remove Hooks") {
                            hookError = ClaudeHookSetup.remove()
                            hooksInstalled = ClaudeHookSetup.isInstalled()
                        }
                    } else {
                        Text("Hooks aren't installed.")
                        Spacer()
                        Button("Add Hooks…") {
                            hookError = ClaudeHookSetup.install()
                            hooksInstalled = ClaudeHookSetup.isInstalled()
                        }
                    }
                }
                if let hookError {
                    Text(hookError).foregroundStyle(.red).font(.callout)
                }
            } header: {
                Text("Coding agents")
            } footer: {
                Text("Hooks let Claude Code tell Continent what it's doing and ask for approval in the island. Unanswered approvals go back to the terminal after a minute.")
                    .foregroundStyle(.secondary)
            }

            Section {
                if settings.shelf.widgets.isEmpty {
                    Text("No widgets on the shelf.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(settings.shelf.widgets.enumerated()), id: \.element) { index, widget in
                    HStack(spacing: 8) {
                        Image(systemName: widget.symbolName)
                            .frame(width: 20)
                            .foregroundStyle(.secondary)
                        Text(widget.title)
                        Spacer()
                        Button { changeShelf { $0.move(widget, by: -1) } } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .accessibilityLabel("Move \(widget.title) left")
                        Button { changeShelf { $0.move(widget, by: 1) } } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(index == settings.shelf.widgets.count - 1)
                            .accessibilityLabel("Move \(widget.title) right")
                        Button("Remove") { changeShelf { $0.remove(widget) } }
                    }
                }
                Menu("Add a widget") {
                    ForEach(settings.shelf.available) { widget in
                        Button(widget.title) { changeShelf { $0.add(widget) } }
                    }
                }
                .disabled(settings.shelf.available.isEmpty)
                .fixedSize()
            } header: {
                Text("Shelf")
            } footer: {
                Text("Open the shelf with \(HotKeys.clipboardShortcutLabel) from any app, or with the Shelf tab in the island. The first widget sits on the left. Clipboard history stays in memory only and skips password managers.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Showing") {
                    if let place = settings.weatherPlace {
                        Text(place.detail.isEmpty ? place.name : "\(place.name), \(place.detail)")
                    } else {
                        Text("No city yet").foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Find a city") {
                    HStack(spacing: 8) {
                        // Bordered, so it reads as a field: a grouped Form draws a plain
                        // TextField as bare placeholder text.
                        TextField("City name", text: $citySearch, prompt: Text("San Jose"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.leading)
                            .frame(width: 170)
                            .onSubmit(searchPlaces)
                        Button("Search", action: searchPlaces)
                            .disabled(citySearch.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                    }
                }
                if searching {
                    ProgressView().controlSize(.small)
                }
                ForEach(Array(placeResults.enumerated()), id: \.offset) { _, place in
                    Button {
                        settings.weatherPlace = place
                        placeResults = []
                        citySearch = ""
                        shelf.weather.refresh()
                    } label: {
                        Text(place.detail.isEmpty ? place.name : "\(place.name), \(place.detail)")
                    }
                    .buttonStyle(.link)
                }
                if let weatherError {
                    Text(weatherError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Picker("Units", selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Text(unit.symbol).tag(unit)
                    }
                }
                .onChange(of: settings.temperatureUnit) { shelf.weather.refresh() }
                Picker("Refresh every", selection: $settings.weatherRefreshMinutes) {
                    ForEach(AppSettings.weatherRefreshChoices, id: \.self) { minutes in
                        Text(minutes < 60 ? "\(minutes) minutes" : (minutes == 60 ? "hour" : "\(minutes / 60) hours")).tag(minutes)
                    }
                }
                .onChange(of: settings.weatherRefreshMinutes) { shelf.apply() }
            } header: {
                Text("Weather")
            } footer: {
                Text("Forecasts come from Open-Meteo. Only the chosen city's coordinates are sent. Continent never reads your location.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("Shows how much of your Claude and ChatGPT plan limits is left, from the sign-ins Claude Code and Codex already keep on this Mac. macOS asks once before Continent reads Claude Code's sign-in from the Keychain: choose Always Allow. Murmur shows your dictations from Murmur's own history, read-only.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("AI usage and Murmur")
            } footer: {
                Text("Only the usage requests go out, to Anthropic and OpenAI. Neither usage endpoint is a public API, so a provider change can break its meter until Continent is updated.")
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

            Section {
                ForEach(settings.trackedFolders, id: \.path) { folder in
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
                        Button("Stop tracking") { settings.untrack(folder) }
                    }
                }
                if let trackError {
                    Text(trackError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Button("Track a folder…") {
                    trackError = FolderPicker.pickAndTrack(into: settings)
                }
            } header: {
                Text("Tracked folders")
            } footer: {
                Text("New files in these folders are added to the tray as they arrive, such as screenshots on the Desktop. New empty folders are left out.")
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
        .frame(width: 480)
        .frame(minHeight: 620, maxHeight: .infinity)
        // Approval happens in System Settings; pick it up when the user comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginItem()
        }
    }

    private func changeShelf(_ change: (inout ShelfLayout) -> Void) {
        change(&settings.shelf)
        shelf.apply()
    }

    private func searchPlaces() {
        let name = citySearch.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        searching = true
        Task {
            defer { searching = false }
            do {
                placeResults = try await WeatherFeed.search(name)
                weatherError = nil
            } catch {
                placeResults = []
                weatherError = error.localizedDescription
            }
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

/// Presets plus a hex field for the color progress rings and charging use.
private struct AccentPicker: View {
    @Bindable var settings: AppSettings
    @State private var hexText = ""
    @State private var hexError: String?

    var body: some View {
        LabeledContent("Accent color") {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    ForEach(AccentColor.presets, id: \.hex) { preset in
                        Button {
                            settings.accentHex = preset.hex
                            hexText = preset.hex
                            hexError = nil
                        } label: {
                            Circle()
                                .fill(Color(accentHex: preset.hex))
                                .frame(width: 16, height: 16)
                                .overlay(Circle().strokeBorder(.primary.opacity(settings.accentHex == preset.hex ? 0.8 : 0), lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .help(preset.name)
                        .accessibilityLabel(preset.name)
                    }
                    TextField("#RRGGBB", text: $hexText)
                        .frame(width: 80)
                        .onSubmit(applyHex)
                }
                if let hexError {
                    Text(hexError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .onAppear { hexText = settings.accentHex }
    }

    private func applyHex() {
        guard let hex = AccentColor.normalized(hexText) else {
            hexError = "Use six hex digits, like #E6C76E."
            return
        }
        settings.accentHex = hex
        hexText = hex
        hexError = nil
    }
}
