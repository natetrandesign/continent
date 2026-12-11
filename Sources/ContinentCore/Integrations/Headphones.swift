import Foundation

/// Reads headphone batteries from `system_profiler SPBluetoothDataType -json`, which is how
/// macOS's own System Information gets them. AirPods report left, right and case levels;
/// other headphones a single level, when they report one at all.
public enum BluetoothBatteryReport {
    /// Connected devices that look like headphones, with whatever battery levels they report.
    public static func connectedHeadphones(fromSystemProfilerJSON data: Data) throws -> [HeadphoneBattery] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw HeadphoneError.unreadable("system_profiler output isn't JSON: \(error.localizedDescription)")
        }
        guard let root = object as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else {
            throw HeadphoneError.unreadable("no SPBluetoothDataType section")
        }
        var found: [HeadphoneBattery] = []
        for controller in controllers {
            // A list of one-key dictionaries: [{"AirPods Pro": {...}}, ...]
            let connected = controller["device_connected"] as? [[String: Any]] ?? []
            for entry in connected {
                for (name, value) in entry {
                    guard let fields = value as? [String: Any],
                          let battery = headphone(named: name, fields: fields) else { continue }
                    found.append(battery)
                }
            }
        }
        return found.sorted { $0.name < $1.name }
    }

    static func headphone(named name: String, fields: [String: Any]) -> HeadphoneBattery? {
        let minorType = (fields["device_minorType"] as? String ?? "").lowercased()
        let model = model(forName: name)
        let looksLikeHeadphones = model != .headphones
            || minorType.contains("headphone") || minorType.contains("headset")
        guard looksLikeHeadphones else { return nil }
        return HeadphoneBattery(
            name: name,
            model: model,
            left: percent(fields["device_batteryLevelLeft"]),
            right: percent(fields["device_batteryLevelRight"]),
            caseLevel: percent(fields["device_batteryLevelCase"]),
            main: percent(fields["device_batteryLevelMain"])
        )
    }

    /// Going by the name the user sees. Renamed AirPods ("Nate's Buds") fall back to plain
    /// headphones, which only changes the icon.
    static func model(forName name: String) -> HeadphoneBattery.Model {
        let lowered = name.lowercased()
        if lowered.contains("airpods max") { return .airPodsMax }
        if lowered.contains("airpods pro") { return .airPodsPro }
        if lowered.contains("airpods") { return .airPods }
        return .headphones
    }

    /// "72%" -> 72.
    static func percent(_ value: Any?) -> Int? {
        guard let text = value as? String else { return nil }
        return Int(text.trimmingCharacters(in: CharacterSet(charactersIn: "% ")))
    }
}

public enum HeadphoneError: LocalizedError, Equatable {
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let detail): "Couldn't read headphone batteries: \(detail)"
        }
    }
}
