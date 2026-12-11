import AppKit
import ContinentCore
import Foundation
import IOKit.ps
import Observation

// MARK: - Notes

/// Notes from the notes folder, and the one open in the editor. Saves a moment after typing
/// stops, and picks up edits made in other apps while the text hasn't changed here.
@MainActor
@Observable
final class NotesFeed {
    private(set) var notes: [NoteFile] = []
    private(set) var errorMessage: String?
    /// The note open in the editor.
    private(set) var openNote: URL?
    var text: String = "" {
        didSet {
            guard text != oldValue, openNote != nil, !loading else { return }
            isDirty = true
            scheduleSave()
        }
    }
    private(set) var isDirty = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var store: NotesStore
    @ObservationIgnored private var pendingSave: DispatchWorkItem?
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var loading = false

    static let saveDelay: TimeInterval = 0.6

    init(settings: AppSettings) {
        self.settings = settings
        store = NotesStore(folder: settings.notesFolder)
    }

    func setActive(_ active: Bool) {
        if store.folder != settings.notesFolder {
            saveNow()
            store = NotesStore(folder: settings.notesFolder)
            close()
            stopWatching()
        }
        if active {
            reload()
            startWatching()
        } else {
            saveNow()
            stopWatching()
        }
    }

    func reload() {
        do {
            notes = try store.list()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        // Pick up an outside edit to the open note, unless there's unsaved typing here.
        if let openNote, !isDirty, let disk = try? store.read(openNote), disk != text {
            loading = true
            text = disk
            loading = false
        }
    }

    func newNote() {
        saveNow()
        do {
            let url = try store.create()
            open(url)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func open(_ url: URL) {
        saveNow()
        do {
            let contents = try store.read(url)
            loading = true
            openNote = url
            text = contents
            loading = false
            isDirty = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func close() {
        saveNow()
        openNote = nil
        loading = true
        text = ""
        loading = false
    }

    func trash(_ url: URL) {
        if openNote == url {
            pendingSave?.cancel()
            isDirty = false
            openNote = nil
        }
        do {
            try store.trash(url)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty, let openNote else { return }
        do {
            try store.write(text, to: openNote)
            isDirty = false
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.saveNow()
                self?.reload()
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: work)
    }

    private func startWatching() {
        guard watcher == nil else { return }
        try? FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let descriptor = Darwin.open(store.folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            errorMessage = "Can't watch the notes folder (error \(errno))."
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        source.setCancelHandler { Darwin.close(descriptor) }
        source.resume()
        watcher = source
    }

    private func stopWatching() {
        watcher?.cancel()
        watcher = nil
    }
}

// MARK: - Batteries

/// The Mac's battery in more detail than the heads-ups: time left, power source, Low Power Mode.
struct MacBatteryStatus: Equatable {
    var percent: Int
    var isCharging: Bool
    var onBattery: Bool
    /// Minutes until empty (on battery) or full (charging). Nil while macOS is still estimating.
    var minutesLeft: Int?
    var lowPowerMode: Bool

    static func read() -> MacBatteryStatus? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let key = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = (description[key] as? Int).flatMap { $0 > 0 ? $0 : nil }
            return MacBatteryStatus(
                percent: Int((Double(current) / Double(maximum) * 100).rounded()),
                isCharging: charging,
                onBattery: onBattery,
                minutesLeft: minutes,
                lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
        }
        return nil
    }
}

@MainActor
@Observable
final class BatteriesFeed {
    private(set) var mac: MacBatteryStatus?
    private(set) var headphones: [HeadphoneBattery] = []
    private(set) var errorMessage: String?
    @ObservationIgnored private var timer: Timer?

    func setActive(_ active: Bool) {
        guard active else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        mac = MacBatteryStatus.read()
        Task {
            do {
                headphones = try await HeadphoneReader.connected()
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    #if DEBUG
    func showForPreview(mac: MacBatteryStatus?, headphones: [HeadphoneBattery]) {
        self.mac = mac
        self.headphones = headphones
    }
    #endif

    /// Low Power Mode can't be switched by an app without admin rights, so this opens the setting.
    static func openBatterySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}
