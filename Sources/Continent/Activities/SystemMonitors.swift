import AudioToolbox
import ContinentCore
import CoreAudio
import Foundation
import IOKit.ps

// MARK: Volume

/// Watches the default output device's volume and mute through CoreAudio.
/// Shows alongside the system's own volume HUD (hiding that needs Accessibility access).
@MainActor
final class VolumeMonitor {
    struct Level: Equatable {
        var volume: Double
        var muted: Bool
    }

    private let onChange: (Level) -> Void
    private let reportError: (String) -> Void
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var lastLevel: Level?
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var deviceListener: AudioObjectPropertyListenerBlock?

    private static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    var isRunning: Bool { defaultDeviceListener != nil }

    init(onChange: @escaping (Level) -> Void, reportError: @escaping (String) -> Void) {
        self.onChange = onChange
        self.reportError = reportError
    }

    func start() {
        guard !isRunning else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attachToDefaultDevice() }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, .main, listener
        )
        guard status == noErr else {
            reportError("Couldn't watch the audio output device (CoreAudio error \(status)).")
            return
        }
        defaultDeviceListener = listener
        attachToDefaultDevice()
    }

    func stop() {
        detachFromDevice()
        if let listener = defaultDeviceListener {
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, .main, listener
            )
        }
        defaultDeviceListener = nil
    }

    private func attachToDefaultDevice() {
        detachFromDevice()
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &Self.defaultDeviceAddress, 0, nil, &size, &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return }
        device = deviceID

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.levelChanged() }
        }
        // Some outputs (many HDMI and DisplayPort monitors) have no software volume. Skip them.
        for address in [Self.volumeAddress, Self.muteAddress] {
            var address = address
            guard AudioObjectHasProperty(device, &address) else { continue }
            let status = AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
            if status != noErr {
                reportError("Couldn't watch the volume (CoreAudio error \(status)).")
            }
        }
        deviceListener = listener
        // Baseline, so switching devices doesn't flash the HUD.
        lastLevel = readLevel()
    }

    private func detachFromDevice() {
        guard let listener = deviceListener, device != kAudioObjectUnknown else { return }
        AudioObjectRemovePropertyListenerBlock(device, &Self.volumeAddress, .main, listener)
        AudioObjectRemovePropertyListenerBlock(device, &Self.muteAddress, .main, listener)
        deviceListener = nil
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func levelChanged() {
        guard let level = readLevel(), level != lastLevel else { return }
        lastLevel = level
        onChange(level)
    }

    private func readLevel() -> Level? {
        guard device != kAudioObjectUnknown, AudioObjectHasProperty(device, &Self.volumeAddress) else { return nil }
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &Self.volumeAddress, 0, nil, &size, &volume) == noErr else {
            return nil
        }
        var muted = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(device, &Self.muteAddress) {
            _ = AudioObjectGetPropertyData(device, &Self.muteAddress, 0, nil, &size, &muted)
        }
        return Level(volume: Double(volume), muted: muted != 0)
    }
}

// MARK: Battery

/// Watches the internal battery through IOKit power-source notifications.
/// Macs without a battery never report anything.
@MainActor
final class BatteryMonitor {
    private let onAlert: (BatteryAlert) -> Void
    private let reportError: (String) -> Void
    private var policy = BatteryAlertPolicy()
    private var source: CFRunLoopSource?

    var isRunning: Bool { source != nil }

    init(onAlert: @escaping (BatteryAlert) -> Void, reportError: @escaping (String) -> Void) {
        self.onAlert = onAlert
        self.reportError = reportError
    }

    func start() {
        guard !isRunning else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let unmanaged = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.check() }
        }, context) else {
            reportError("Couldn't watch the battery.")
            return
        }
        let runLoopSource = unmanaged.takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        source = runLoopSource
        policy = BatteryAlertPolicy()
        check()
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
    }

    private func check() {
        guard let reading = Self.readInternalBattery() else { return }
        if let alert = policy.evaluate(reading) { onAlert(alert) }
    }

    static func readInternalBattery() -> BatteryReading? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for powerSource in list {
            guard let description = IOPSGetPowerSourceDescription(info, powerSource)?
                .takeUnretainedValue() as? [String: Any],
                description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            let onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            let percent = Int((Double(current) / Double(maximum) * 100).rounded())
            return BatteryReading(percent: percent, onBattery: onBattery)
        }
        return nil
    }
}

// MARK: Folders

/// Watches one folder and reports files that finished arriving in it.
/// The first start on Downloads, Desktop or Documents triggers macOS's folder permission prompt.
@MainActor
final class FolderWatcher {
    let folder: URL
    private let onArrival: ([DirectoryEntry]) -> Void
    private let reportError: (String) -> Void
    /// Set for Downloads: reports partial browser files as they grow, and nil when none are left.
    var onProgress: ((DownloadProgress?) -> Void)?
    private var detector: DownloadDetector?
    private var source: DispatchSourceFileSystemObject?
    private var pendingScan: DispatchWorkItem?
    private var progressTimer: Timer?
    private var progressTracker = DownloadProgressTracker()
    private var partialNames: [String] = []

    var isRunning: Bool { source != nil }
    private var name: String { "the \(folder.lastPathComponent) folder" }

    init(folder: URL, onArrival: @escaping ([DirectoryEntry]) -> Void, reportError: @escaping (String) -> Void) {
        self.folder = folder
        self.onArrival = onArrival
        self.reportError = reportError
    }

    func start() {
        guard !isRunning else { return }
        do {
            detector = DownloadDetector(existing: try listFolder())
        } catch {
            reportError("Can't read \(name): \(error.localizedDescription)")
            return
        }
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            reportError("Can't watch \(name) (error \(errno)).")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleScan() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func stop() {
        pendingScan?.cancel()
        source?.cancel()
        source = nil
        detector = nil
        progressTimer?.invalidate()
        progressTimer = nil
        partialNames = []
    }

    /// Browsers and copies touch the folder many times per file. Wait for it to settle.
    private func scheduleScan() {
        pendingScan?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func scan() {
        guard var detector else { return }
        do {
            let entries = try listFolder()
            let arrived = detector.update(entries)
            self.detector = detector
            if !arrived.isEmpty { onArrival(arrived) }
            if onProgress != nil {
                partialNames = entries.map(\.name).filter { !$0.hasPrefix(".") && DownloadDetector.isPartial($0) }
                measureProgress()
            }
        } catch {
            reportError("Can't read \(name): \(error.localizedDescription)")
        }
    }

    /// Partial files grow without changing the folder itself, so they're measured once a second.
    private func measureProgress() {
        let samples = partialNames.compactMap { Self.sample(folder.appendingPathComponent($0)) }
        let progress = progressTracker.update(samples, at: Date())
        onProgress?(progress)
        if progress == nil {
            progressTimer?.invalidate()
            progressTimer = nil
        } else if progressTimer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.measureProgress() }
            }
            RunLoop.main.add(timer, forMode: .common)
            progressTimer = timer
        }
    }

    /// Size so far, and the total when the browser records it. Safari's ".download" bundle keeps
    /// both in its Info.plist; Chrome and Firefox partial files carry no total.
    static func sample(_ url: URL) -> PartialSample? {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }
        var bytes: Int64 = 0
        var total: Int64?
        if isDirectory.boolValue {
            let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])
            while let item = enumerator?.nextObject() as? URL {
                bytes += Int64((try? item.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
            if let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")) {
                if let soFar = (info["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value { bytes = soFar }
                if let expected = (info["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value, expected > 0 {
                    total = expected
                }
            }
        } else {
            bytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return PartialSample(name: url.lastPathComponent, bytesSoFar: bytes, totalBytes: total)
    }

    private func listFolder() throws -> [DirectoryEntry] {
        let keys: [URLResourceKey] = [.fileSizeKey, .isDirectoryKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
            .map { url in
                let values = try url.resourceValues(forKeys: Set(keys))
                return DirectoryEntry(
                    name: url.lastPathComponent,
                    byteCount: Int64(values.fileSize ?? 0),
                    isDirectory: values.isDirectory ?? false
                )
            }
    }
}

// MARK: Coordinator

/// Starts and stops each activity source to match the settings, and turns their
/// events into island activities.
@MainActor
final class ActivityMonitors {
    static let volumeDuration: TimeInterval = 1.5
    static let batteryLowDuration: TimeInterval = 6
    static let chargingDuration: TimeInterval = 3
    /// The ring turns into a check for this long, then the wing steps aside.
    static let downloadDuration: TimeInterval = 2
    static let fullDuration: TimeInterval = 3
    static let headphonesDuration: TimeInterval = 3

    private let settings: AppSettings
    private let activities: ActivityCenter
    private let nowPlayingMonitor: NowPlayingMonitor
    private var volumeMonitor: VolumeMonitor!
    private var batteryMonitor: BatteryMonitor!
    private var downloadsMonitor: FolderWatcher!
    private var headphoneMonitor: HeadphoneMonitor!

    init(
        settings: AppSettings,
        activities: ActivityCenter,
        nowPlaying: NowPlayingStore,
        reportError: @escaping (String) -> Void
    ) {
        self.settings = settings
        self.activities = activities
        nowPlayingMonitor = NowPlayingMonitor(store: nowPlaying, activities: activities, reportError: reportError)
        volumeMonitor = VolumeMonitor(onChange: { [weak self] level in
            self?.activities.post(.volume(level: level.volume, muted: level.muted), duration: Self.volumeDuration)
        }, reportError: reportError)
        batteryMonitor = BatteryMonitor(onAlert: { [weak self] alert in
            switch alert {
            case .low(let percent):
                self?.activities.post(.batteryLow(percent: percent), duration: Self.batteryLowDuration)
            case .pluggedIn(let percent):
                self?.activities.post(.charging(percent: percent), duration: Self.chargingDuration)
            case .full:
                self?.activities.post(.batteryFull, duration: Self.fullDuration)
            }
        }, reportError: reportError)
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        downloadsMonitor = FolderWatcher(folder: downloads, onArrival: { [weak self] arrived in
            // Photos and Mail drops and file actions that Continent saved itself aren't downloads.
            let downloaded = arrived.filter { !SavedByContinent.shared.consume(downloads.appendingPathComponent($0.name)) }
            guard let entry = downloaded.last else { return }
            self?.activities.post(
                .download(fileName: entry.name, byteCount: entry.byteCount, folderName: "Downloads"),
                duration: Self.downloadDuration
            )
        }, reportError: reportError)
        downloadsMonitor.onProgress = { [weak self] progress in
            guard let self else { return }
            if let progress {
                self.activities.post(.downloadProgress(progress))
            } else if case .downloadProgress = self.activities.content(of: .download) {
                // Partial files gone with no finished file: cancelled or failed.
                self.activities.dismiss(.download)
            }
        }
        headphoneMonitor = HeadphoneMonitor(onConnect: { [weak self] battery, isLow in
            self?.activities.post(.headphones(battery), duration: isLow ? Self.batteryLowDuration : Self.headphonesDuration)
        }, reportError: reportError)
    }

    func apply() {
        toggle(settings.showNowPlaying, start: nowPlayingMonitor.start, stop: nowPlayingMonitor.stop, running: nowPlayingMonitor.isRunning)
        toggle(settings.showVolume, start: volumeMonitor.start, stop: volumeMonitor.stop, running: volumeMonitor.isRunning)
        toggle(settings.showBattery, start: batteryMonitor.start, stop: batteryMonitor.stop, running: batteryMonitor.isRunning)
        toggle(settings.showDownloads, start: downloadsMonitor.start, stop: downloadsMonitor.stop, running: downloadsMonitor.isRunning)
        toggle(settings.showHeadphones, start: headphoneMonitor.start, stop: headphoneMonitor.stop, running: headphoneMonitor.isRunning)
        if !settings.showHeadphones { activities.dismiss(.headphones) }
        if !settings.showVolume { activities.dismiss(.volume) }
        if !settings.showBattery { activities.dismiss(.battery) }
        if !settings.showDownloads { activities.dismiss(.download) }
    }

    private func toggle(_ enabled: Bool, start: () -> Void, stop: () -> Void, running: Bool) {
        if enabled && !running { start() }
        if !enabled && running { stop() }
    }
}
