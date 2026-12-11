import Foundation

/// A widget that can sit on the shelf.
public enum ShelfWidget: String, CaseIterable, Codable, Sendable, Identifiable {
    case clipboard
    case calendar
    case weather
    case stats
    case timer
    case stayAwake
    case aiUsage
    case murmur
    case notes
    case batteries

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .clipboard: "Clipboard"
        case .calendar: "Calendar"
        case .weather: "Weather"
        case .stats: "System"
        case .timer: "Focus timer"
        case .stayAwake: "Stay awake"
        case .aiUsage: "AI usage"
        case .murmur: "Murmur"
        case .notes: "Notes"
        case .batteries: "Batteries"
        }
    }

    public var symbolName: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        case .stats: "gauge.with.dots.needle.33percent"
        case .timer: "timer"
        case .stayAwake: "cup.and.saucer"
        case .aiUsage: "gauge.medium"
        case .murmur: "waveform"
        case .notes: "note.text"
        case .batteries: "battery.75percent"
        }
    }
}

/// The widgets on the shelf, in order. Each widget appears at most once.
public struct ShelfLayout: Equatable, Sendable {
    public private(set) var widgets: [ShelfWidget]

    public static let `default` = ShelfLayout([.clipboard, .calendar, .weather, .stats])

    public init(_ widgets: [ShelfWidget]) {
        var seen = Set<ShelfWidget>()
        self.widgets = widgets.filter { seen.insert($0).inserted }
    }

    /// Reads a stored list. Names this version doesn't know are skipped.
    public init(storedNames: [String]) {
        self.init(storedNames.compactMap(ShelfWidget.init(rawValue:)))
    }

    public var storedNames: [String] { widgets.map(\.rawValue) }

    /// Widgets not on the shelf yet, in their natural order.
    public var available: [ShelfWidget] { ShelfWidget.allCases.filter { !widgets.contains($0) } }

    public func contains(_ widget: ShelfWidget) -> Bool { widgets.contains(widget) }

    public mutating func add(_ widget: ShelfWidget) {
        guard !widgets.contains(widget) else { return }
        widgets.append(widget)
    }

    public mutating func remove(_ widget: ShelfWidget) {
        widgets.removeAll { $0 == widget }
    }

    /// Moves a widget one place toward the start (-1) or the end (+1). No-op at the edges.
    public mutating func move(_ widget: ShelfWidget, by offset: Int) {
        guard let index = widgets.firstIndex(of: widget) else { return }
        let target = index + offset
        guard widgets.indices.contains(target) else { return }
        widgets.swapAt(index, target)
    }
}
