import ContinentCore
import Foundation
import IOBluetooth

/// Reads every connected headphone's battery the way System Information does. Takes a second
/// or two, so it runs off the main thread.
enum HeadphoneReader {
    static func connected() async throws -> [HeadphoneBattery] {
        try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json"]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = Pipe()
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw HeadphoneError.unreadable("system_profiler exited with \(process.terminationStatus)")
            }
            return try BluetoothBatteryReport.connectedHeadphones(fromSystemProfilerJSON: data)
        }.value
    }
}

/// Shows a heads-up when headphones connect, and once more if one runs low while connected.
/// macOS asks once for Bluetooth access.
@MainActor
final class HeadphoneMonitor: NSObject {
    static let lowPercent = 10

    private let onConnect: (HeadphoneBattery, _ isLow: Bool) -> Void
    private let reportError: (String) -> Void
    private var connectNotification: IOBluetoothUserNotification?
    private var startedAt = Date.distantPast
    private var lowAlerted: Set<String> = []
    private var lowCheck: Timer?

    var isRunning: Bool { connectNotification != nil }

    init(onConnect: @escaping (HeadphoneBattery, Bool) -> Void, reportError: @escaping (String) -> Void) {
        self.onConnect = onConnect
        self.reportError = reportError
    }

    func start() {
        guard !isRunning else { return }
        startedAt = Date()
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        if connectNotification == nil {
            reportError("Couldn't watch for headphones. Check Bluetooth access in System Settings, Privacy & Security.")
            return
        }
        let timer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkLow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        lowCheck = timer
    }

    func stop() {
        connectNotification?.unregister()
        connectNotification = nil
        lowCheck?.invalidate()
        lowCheck = nil
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Registering reports devices that were already connected. Those aren't news.
        guard Date().timeIntervalSince(startedAt) > 2, let name = device.name else { return }
        Task { @MainActor in
            // Battery levels arrive a moment after the connection.
            try? await Task.sleep(for: .seconds(2))
            do {
                guard let battery = try await HeadphoneReader.connected().first(where: { $0.name == name }) else { return }
                let isLow = (battery.summary ?? 100) <= Self.lowPercent
                if isLow { lowAlerted.insert(battery.name) }
                onConnect(battery, isLow)
            } catch {
                reportError(error.localizedDescription)
            }
        }
    }

    private func checkLow() {
        Task { @MainActor in
            do {
                for battery in try await HeadphoneReader.connected() {
                    guard let level = battery.summary else { continue }
                    if level > Self.lowPercent + 5 { lowAlerted.remove(battery.name) }
                    if level <= Self.lowPercent, !lowAlerted.contains(battery.name) {
                        lowAlerted.insert(battery.name)
                        onConnect(battery, true)
                    }
                }
            } catch {
                reportError(error.localizedDescription)
            }
        }
    }
}
