import AppKit
import ContinentCore
import SwiftUI

/// The shelf page of the open island: widgets side by side, in the order set in Settings.
struct ShelfView: View {
    let settings: AppSettings
    let services: ShelfServices
    let actions: IslandActions

    var body: some View {
        if settings.shelf.widgets.isEmpty {
            VStack(spacing: 8) {
                Text("The shelf is empty")
                    .font(IslandStyle.hero)
                    .foregroundStyle(IslandStyle.primaryText)
                Button("Add widgets in Settings", action: actions.openSettings)
                    .buttonStyle(IslandPillButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if Self.drawsWithoutScrolling {
            // An overlay doesn't widen the layout, so cards past the edge are cut off like a scroll view's.
            Color.clear.overlay(alignment: .topLeading) { cards }.clipped()
        } else {
            ScrollView(.horizontal, showsIndicators: false) { cards }
        }
    }

    private var cards: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(settings.shelf.widgets) { widget in
                card(for: widget)
            }
        }
    }

    #if DEBUG
    /// The preview renderer can't draw scroll views, so it draws the cards without one.
    nonisolated(unsafe) static var drawsWithoutScrolling = false
    #else
    static let drawsWithoutScrolling = false
    #endif

    @ViewBuilder
    private func card(for widget: ShelfWidget) -> some View {
        switch widget {
        case .clipboard: ClipboardCard(watcher: services.clipboard)
        case .calendar: CalendarCard(feed: services.calendar)
        case .weather: WeatherCard(feed: services.weather, settings: settings, openSettings: actions.openSettings)
        case .stats: StatsCard(monitor: services.stats)
        case .timer: TimerCard(store: services.timer)
        case .stayAwake: StayAwakeCard(stayAwake: services.stayAwake)
        case .aiUsage: AIUsageCard(feed: services.aiUsage)
        case .murmur: MurmurCard(feed: services.murmur)
        case .notes: NotesCard(feed: services.notes, openNotes: { actions.showPage(.notes) })
        case .batteries: BatteriesCard(feed: services.batteries)
        }
    }
}

/// Shared frame for every widget: a title row, then the content.
struct ShelfCard<Content: View, Accessory: View>: View {
    let title: String
    var width: CGFloat = 170
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(IslandStyle.label)
                    .foregroundStyle(IslandStyle.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                accessory
            }
            content
            Spacer(minLength: 0)
        }
        // More across than down. The card is 8 points wider than its content width, to pay for it.
        .padding(.horizontal, IslandStyle.cardPaddingH)
        .padding(.vertical, IslandStyle.cardPaddingV)
        .frame(width: width + 8, height: IslandStyle.shelfCardHeight, alignment: .topLeading)
        .islandCard(radius: IslandStyle.cardRadius)
    }
}

extension ShelfCard where Accessory == EmptyView {
    init(title: String, width: CGFloat = 170, @ViewBuilder content: () -> Content) {
        self.init(title: title, width: width, accessory: { EmptyView() }, content: content)
    }
}

/// Small secondary line used across widgets.
private struct Note: View {
    let text: String
    var color: Color = IslandStyle.secondaryText

    init(_ text: String, color: Color = IslandStyle.secondaryText) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(IslandStyle.note)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Clipboard

struct ClipboardCard: View {
    let watcher: ClipboardWatcher
    @State private var copiedID: UUID?

    var body: some View {
        ShelfCard(title: "Clipboard", width: 210) {
            Text(HotKeys.clipboardShortcutLabel)
                .font(IslandStyle.label)
                .foregroundStyle(IslandStyle.secondaryText)
                .help("Opens the shelf from any app")
        } content: {
            let entries = watcher.history.entries
            if entries.isEmpty {
                Note("Copied text shows up here. It's kept until Continent quits, and password managers are skipped.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }
                }
            }
        }
    }

    private func row(_ entry: ClipboardEntry) -> some View {
        Button {
            watcher.copy(entry)
            copiedID = entry.id
        } label: {
            HStack(spacing: 6) {
                Text(entry.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if copiedID == entry.id {
                    Text("Copied")
                        .foregroundStyle(IslandStyle.positive)
                }
            }
            .font(IslandStyle.body)
            .foregroundStyle(IslandStyle.primaryText)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(ShelfRowButtonStyle())
        .help("Copy again")
        .contextMenu {
            Button("Remove") { watcher.remove(entry) }
            Button("Clear history") { watcher.clear() }
        }
    }
}

struct ShelfRowButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: IslandStyle.rowRadius, style: .continuous)
                    .fill(configuration.isPressed ? IslandStyle.surfaceHover : (hovering ? IslandStyle.surface : .clear))
            )
            .animation(IslandStyle.hoverCurve, value: hovering)
            .onHover { hovering = $0 }
    }
}

// MARK: - Calendar

struct CalendarCard: View {
    let feed: CalendarFeed

    var body: some View {
        ShelfCard(title: "Today and tomorrow", width: 220) {
            if let error = feed.errorMessage {
                Note(error, color: IslandStyle.danger)
            } else if feed.needsAccess {
                Note("See your next events and reminders here.")
                Button("Allow access", action: feed.requestAccess)
                    .buttonStyle(IslandPillButtonStyle())
            } else if feed.accessDenied {
                Note("Calendar access is off for Continent.")
                Button("Open Privacy settings") {
                    guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else { return }
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(IslandPillButtonStyle())
            } else if feed.events.isEmpty && feed.reminders.isEmpty {
                Note("Nothing scheduled.")
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(feed.events) { event in
                        line(event, marker: Circle().fill(IslandStyle.primaryText).frame(width: 6, height: 6))
                    }
                    ForEach(feed.reminders) { reminder in
                        line(reminder, marker: Circle().strokeBorder(IslandStyle.secondaryText, lineWidth: 1.2).frame(width: 8, height: 8))
                    }
                }
            }
        }
        .onAppear { if !feed.needsAccess { feed.reload() } }
    }

    private func line(_ item: CalendarFeed.Item, marker: some View) -> some View {
        HStack(spacing: 7) {
            marker.frame(width: 8)
            Text(Self.when(item))
                .font(IslandStyle.note.monospacedDigit())
                .foregroundStyle(IslandStyle.secondaryText)
                .frame(width: 58, alignment: .leading)
            Text(item.title)
                .font(IslandStyle.body)
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(1)
        }
    }

    static func when(_ item: CalendarFeed.Item) -> String {
        guard let start = item.start else { return "" }
        let calendar = Calendar.current
        let day = calendar.isDateInToday(start) ? "" : (calendar.isDateInTomorrow(start) ? "Tmrw " : start.formatted(.dateTime.weekday(.abbreviated)) + " ")
        if item.isAllDay { return day.isEmpty ? "All day" : day.trimmingCharacters(in: .whitespaces) }
        return day + start.formatted(.dateTime.hour().minute())
    }
}

// MARK: - Weather

struct WeatherCard: View {
    let feed: WeatherFeed
    let settings: AppSettings
    let openSettings: () -> Void
    @State private var showDays = false

    var body: some View {
        ShelfCard(title: settings.weatherPlace?.name ?? "Weather", width: feed.report == nil ? 170 : 380) {
            if feed.isLoading {
                ProgressView().controlSize(.small)
            }
            if feed.report != nil {
                Button(showDays ? "Hours" : "Days") { showDays.toggle() }
                    .buttonStyle(IslandTextButtonStyle())
                    .help(showDays ? "Show the next 12 hours" : "Show the next five days")
            }
        } content: {
            if settings.weatherPlace == nil {
                Note("Pick a city to see its forecast.")
                Button("Choose a city", action: openSettings)
                    .buttonStyle(IslandPillButtonStyle())
            } else if let report = feed.report {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: report.condition.symbolName)
                                .font(.system(size: 20, weight: .regular))
                                .symbolRenderingMode(.monochrome)
                                .foregroundStyle(IslandStyle.primaryText)
                            Text("\(Int(report.temperature.rounded()))°")
                                .font(.system(size: 26, weight: .semibold).monospacedDigit())
                                .foregroundStyle(IslandStyle.primaryText)
                        }
                        Text(report.condition.label)
                            .font(IslandStyle.note)
                            .foregroundStyle(IslandStyle.secondaryText)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            tempLabel("H", report.high)
                            tempLabel("L", report.low)
                        }
                    }
                    .frame(width: 96, alignment: .leading)
                    if showDays { days(report) } else { hours(report) }
                }
                .opacity(feed.isStale ? 0.55 : 1)
                if feed.isStale {
                    Note("Offline. Updated \(report.fetchedAt.formatted(date: .omitted, time: .shortened)).")
                        .help(feed.errorMessage ?? "")
                }
            } else if let error = feed.errorMessage {
                Note(error, color: IslandStyle.danger)
                Button("Try again", action: feed.refresh)
                    .buttonStyle(IslandPillButtonStyle())
            } else {
                Note("Loading the forecast…")
            }
        }
    }

    /// Every other hour across the next 12, so six columns fit.
    private func hours(_ report: WeatherReport) -> some View {
        let picks = report.hours.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        return HStack(spacing: 0) {
            ForEach(picks, id: \.time) { hour in
                column(top: hour.time.formatted(.dateTime.hour()), symbol: hour.condition.symbolName) {
                    degrees(hour.temperature)
                }
            }
        }
    }

    private func days(_ report: WeatherReport) -> some View {
        HStack(spacing: 0) {
            ForEach(report.days, id: \.date) { day in
                column(top: day.date.formatted(.dateTime.weekday(.abbreviated)), symbol: day.condition.symbolName) {
                    HStack(spacing: 3) {
                        degrees(day.high)
                        degrees(day.low)
                    }
                }
            }
        }
    }

    private func column<Bottom: View>(top: String, symbol: String, @ViewBuilder bottom: () -> Bottom) -> some View {
        VStack(spacing: 4) {
            Text(top)
                .font(IslandStyle.label)
                .foregroundStyle(IslandStyle.secondaryText)
                .lineLimit(1)
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(IslandStyle.primaryText)
                .frame(height: 16)
            bottom()
                .font(IslandStyle.body.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    /// A temperature. The number carries the meaning, so it stays white.
    private func degrees(_ value: Double) -> some View {
        Text("\(Int(value.rounded()))°")
            .foregroundStyle(IslandStyle.primaryText)
    }

    private func tempLabel(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 3) {
            Text(label).foregroundStyle(IslandStyle.secondaryText)
            degrees(value)
        }
        .font(IslandStyle.body.monospacedDigit())
    }
}

// MARK: - Notes

struct NotesCard: View {
    let feed: NotesFeed
    let openNotes: () -> Void

    var body: some View {
        ShelfCard(title: "Notes", width: 176) {
            Button {
                feed.newNote()
                openNotes()
            } label: {
                Image(systemName: "square.and.pencil").font(IslandStyle.label)
            }
            .buttonStyle(IslandPressStyle())
            .foregroundStyle(IslandStyle.secondaryText)
            .help("New note")
        } content: {
            if let error = feed.errorMessage {
                Note(error, color: IslandStyle.danger)
            } else if let latest = feed.notes.first {
                Button {
                    feed.open(latest.url)
                    openNotes()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(latest.title)
                            .font(IslandStyle.hero)
                            .foregroundStyle(IslandStyle.primaryText)
                            .lineLimit(1)
                        Text(latest.preview.isEmpty ? "No more text" : latest.preview)
                            .font(IslandStyle.note)
                            .foregroundStyle(IslandStyle.secondaryText)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open this note")
                if feed.notes.count > 1 {
                    Button("All notes (\(feed.notes.count))", action: openNotes)
                        .buttonStyle(IslandTextButtonStyle())
                }
            } else {
                Note("Jot something down. Notes are Markdown files.")
                Button("New note") {
                    feed.newNote()
                    openNotes()
                }
                .buttonStyle(IslandPillButtonStyle())
            }
        }
    }
}

// MARK: - Batteries

struct BatteriesCard: View {
    let feed: BatteriesFeed

    var body: some View {
        ShelfCard(title: "Batteries", width: 364) {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                if let mac = feed.mac {
                    HStack(spacing: 8) {
                        BatteryGlyph(percent: mac.percent,
                                     color: mac.percent <= 20 && mac.onBattery ? IslandStyle.danger : IslandStyle.primaryText,
                                     charging: mac.isCharging)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Mac  \(mac.percent)%")
                                .font(IslandStyle.bodyMedium.monospacedDigit())
                                .foregroundStyle(IslandStyle.primaryText)
                            Text(macDetail(mac))
                                .font(IslandStyle.note)
                                .foregroundStyle(IslandStyle.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        // Switching Low Power Mode needs admin rights, so this opens the setting.
                        Button(mac.lowPowerMode ? "Low Power On" : "Low Power Off", action: BatteriesFeed.openBatterySettings)
                            .buttonStyle(IslandTextButtonStyle())
                            .help("Low Power Mode is \(mac.lowPowerMode ? "on" : "off"). Opens Battery settings to change it.")
                    }
                }
                ForEach(feed.headphones.prefix(1), id: \.name) { battery in
                    HStack(spacing: 8) {
                        Image(systemName: battery.model.symbolName)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(IslandStyle.primaryText)
                            .frame(width: 24)
                        Text(battery.name)
                            .font(IslandStyle.bodyMedium)
                            .foregroundStyle(IslandStyle.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if battery.left != nil || battery.right != nil || battery.caseLevel != nil {
                            HStack(spacing: 6) {
                                LevelRing(label: "L", percent: battery.left)
                                LevelRing(label: "R", percent: battery.right)
                                LevelRing(label: "Case", percent: battery.caseLevel)
                            }
                        } else {
                            LevelRing(label: "", percent: battery.main)
                        }
                    }
                }
                if feed.mac == nil && feed.headphones.isEmpty {
                    Note(feed.errorMessage ?? "No batteries to show. Connect headphones to see theirs.",
                         color: feed.errorMessage == nil ? IslandStyle.secondaryText : IslandStyle.danger)
                }
            }
        }
    }

    private func macDetail(_ mac: MacBatteryStatus) -> String {
        var parts: [String] = []
        if let minutes = mac.minutesLeft {
            let time = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
            parts.append(mac.isCharging ? "\(time) to full" : "\(time) left")
        } else if !mac.onBattery {
            parts.append(mac.isCharging ? "Charging" : "Power adapter")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - System stats

struct StatsCard: View {
    let monitor: SystemStatsMonitor

    var body: some View {
        let reading = monitor.reading
        // Two columns, three rows: five stats fit the short shelf card.
        ShelfCard(title: "System", width: 300) {
            if let error = monitor.errorMessage {
                Note(error, color: IslandStyle.danger)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    HStack(spacing: 8) {
                        stat("CPU", "\(Int((reading.cpu * 100).rounded()))%")
                        Sparkline(values: monitor.cpuHistory.values, maxValue: 1)
                            .frame(width: 40, height: 14)
                    }
                    stat("Disk free", Self.storage(reading.diskFree))
                }
                GridRow {
                    Group {
                        if let memory = reading.memory {
                            stat("Memory", "\(Self.memory(memory.used)) of \(Self.memory(memory.total))")
                                .help("Memory used, as in Activity Monitor. App \(Self.memory(memory.app)), wired \(Self.memory(memory.wired)), compressed \(Self.memory(memory.compressed)). Cached files (\(Self.memory(memory.cachedFiles))) don't count.")
                        } else {
                            stat("Memory", "–")
                        }
                    }
                    .gridCellColumns(2)
                }
                GridRow {
                    stat("Down", SystemStatsMath.formatRate(reading.download))
                    stat("Up", SystemStatsMath.formatRate(reading.upload))
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(IslandStyle.note)
                .foregroundStyle(IslandStyle.secondaryText)
                .frame(width: 50, alignment: .leading)
            Text(value)
                .font(IslandStyle.body.monospacedDigit())
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(1)
        }
    }

    /// Memory in binary gigabytes, the way Activity Monitor and About This Mac count it.
    static func memory(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }

    /// Disk space in decimal units, the way Finder counts it.
    static func storage(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_000_000_000
        return gb >= 1000 ? String(format: "%.2f TB", gb / 1000) : String(format: "%.0f GB", gb)
    }
}

/// A thin line graph. `maxValue` nil scales to the largest sample.
struct Sparkline: View {
    let values: [Double]
    let maxValue: Double?

    var body: some View {
        GeometryReader { geometry in
            let top = max(maxValue ?? (values.max() ?? 1), 0.0001)
            Path { path in
                guard values.count > 1 else { return }
                let step = geometry.size.width / CGFloat(values.count - 1)
                for (index, value) in values.enumerated() {
                    let point = CGPoint(
                        x: CGFloat(index) * step,
                        y: geometry.size.height * (1 - CGFloat(min(value / top, 1)))
                    )
                    index == 0 ? path.move(to: point) : path.addLine(to: point)
                }
            }
            .stroke(IslandStyle.primaryText.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        }
    }
}

// MARK: - Focus timer

struct TimerCard: View {
    let store: FocusTimerStore
    @Environment(\.islandAccent) private var accent

    var body: some View {
        let timer = store.timer
        let remaining = timer.remaining(at: store.now)
        // The time, then the progress bar and controls on one row, to fit the short shelf card.
        ShelfCard(title: timer.phase.title, width: 220) {
            Text(FocusTimer.format(remaining))
                .font(.system(size: 28, weight: .semibold).monospacedDigit())
                .foregroundStyle(IslandStyle.primaryText)
            HStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(IslandStyle.surfaceHover)
                        Capsule()
                            .fill(accent)
                            .frame(width: geometry.size.width * timer.progress(at: store.now))
                    }
                }
                .frame(height: 4)
                .accessibilityLabel("\(Int((timer.progress(at: store.now) * 100).rounded())) percent done")
                Button(timer.isRunning ? "Pause" : "Start", action: store.toggle)
                    .buttonStyle(IslandPillButtonStyle())
                    .fixedSize()
                Button("Reset", action: store.reset)
                    .buttonStyle(IslandTextButtonStyle())
            }
        }
    }
}

// MARK: - Stay awake

struct StayAwakeCard: View {
    let stayAwake: StayAwake

    var body: some View {
        ShelfCard(title: "Stay awake", width: 220) {
            if stayAwake.isOn {
                Text(stayAwake.until.map { "On until \($0.formatted(.dateTime.hour().minute()))" } ?? "On")
                    .font(IslandStyle.bodyMedium)
                    .foregroundStyle(IslandStyle.primaryText)
                    .help("The display won't sleep.")
                Button("Turn off", action: stayAwake.turnOff)
                    .buttonStyle(IslandPillButtonStyle())
            } else {
                Note("Keep the display awake for:")
                // One row, to fit the short shelf card.
                HStack(spacing: 12) {
                    ForEach(StayAwake.Length.allCases) { length in
                        Button(length.title) { stayAwake.turnOn(length) }
                            .buttonStyle(IslandTextButtonStyle())
                    }
                }
            }
            if let error = stayAwake.errorMessage {
                Note(error, color: IslandStyle.danger)
            }
        }
    }
}

/// A small ring filled to a battery level, with its label under it.
struct LevelRing: View {
    let label: String
    let percent: Int?
    @Environment(\.islandAccent) private var accent

    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                Circle().stroke(IslandStyle.surfaceHover, lineWidth: 2.5)
                if let percent {
                    Circle()
                        .trim(from: 0, to: CGFloat(percent) / 100)
                        .stroke(percent <= 20 ? IslandStyle.danger : accent,
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(percent.map { "\($0)" } ?? "--")
                    .font(IslandStyle.label.monospacedDigit())
                    .foregroundStyle(IslandStyle.primaryText)
            }
            .frame(width: 24, height: 24)
            if !label.isEmpty {
                Text(label)
                    .font(IslandStyle.label)
                    .foregroundStyle(IslandStyle.secondaryText)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(percent.map { "\($0) percent" } ?? "unknown")")
    }
}
