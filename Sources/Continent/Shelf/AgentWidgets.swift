import AppKit
import ContinentCore
import Observation
import Security
import SwiftUI

// MARK: - AI usage

/// Plan limits for Claude and ChatGPT, refreshed every 5 minutes while the widget is on the shelf.
@MainActor
@Observable
final class AIUsageFeed {
    enum State {
        case loading
        case loaded(ProviderUsage)
        case failed(String)
    }

    private(set) var states: [AIProvider: State] = [:]
    /// When a provider last loaded.
    private(set) var lastUpdated: Date?
    /// Called after each provider loads, with every provider loaded so far.
    @ObservationIgnored var onLoaded: (([ProviderUsage]) -> Void)?

    @ObservationIgnored private lazy var ticker = Ticker(every: 300) { [weak self] in self?.refresh() }
    /// Claude Code's token, kept so macOS doesn't ask about the Keychain on every refresh.
    @ObservationIgnored private var claudeCredentials: ClaudeUsageAPI.Credentials?
    /// Swappable so a test run can read the item without macOS's Keychain prompt.
    @ObservationIgnored var readClaudeKeychain: @Sendable () throws -> Data = ClaudeKeychain.read

    func setActive(_ active: Bool) {
        if active { ticker.start() } else { ticker.stop() }
    }

    func refresh() {
        for provider in AIProvider.allCases {
            if case .loaded = states[provider] {} else { states[provider] = .loading }
            Task {
                do {
                    states[provider] = .loaded(try await fetch(provider))
                    lastUpdated = .now
                    onLoaded?(loadedUsage)
                } catch {
                    states[provider] = .failed(error.localizedDescription)
                }
            }
        }
    }

    #if DEBUG
    /// Preview renders only: show these numbers without fetching.
    func showForPreview(_ usages: [ProviderUsage], updated: Date) {
        for usage in usages { states[usage.provider] = .loaded(usage) }
        lastUpdated = updated
    }
    #endif

    private var loadedUsage: [ProviderUsage] {
        AIProvider.allCases.compactMap { provider in
            if case .loaded(let usage) = states[provider] { usage } else { nil }
        }
    }

    private func fetch(_ provider: AIProvider) async throws -> ProviderUsage {
        switch provider {
        case .claude:
            var credentials = try await currentClaudeCredentials()
            do {
                let data = try await Self.send(ClaudeUsageAPI.request(credentials), for: .claude)
                return try ClaudeUsageAPI.parse(data, plan: credentials.plan, fetchedAt: .now)
            } catch AIUsageError.rejected(.claude) {
                // Claude Code may have renewed its token since it was read. Read it again, once.
                claudeCredentials = nil
                credentials = try await currentClaudeCredentials()
                let data = try await Self.send(ClaudeUsageAPI.request(credentials), for: .claude)
                return try ClaudeUsageAPI.parse(data, plan: credentials.plan, fetchedAt: .now)
            }
        case .chatGPT:
            let auth: Data
            do {
                auth = try Data(contentsOf: ChatGPTUsageAPI.authFile)
            } catch CocoaError.fileReadNoSuchFile {
                throw AIUsageError.signedOut(.chatGPT)
            }
            let credentials = try ChatGPTUsageAPI.credentials(fromAuthFile: auth)
            let data = try await Self.send(ChatGPTUsageAPI.request(credentials), for: .chatGPT)
            return try ChatGPTUsageAPI.parse(data, fetchedAt: .now)
        }
    }

    private func currentClaudeCredentials() async throws -> ClaudeUsageAPI.Credentials {
        if let cached = claudeCredentials, cached.isUsable(at: .now) { return cached }
        claudeCredentials = nil
        // Off the main thread: the read waits while macOS shows its Keychain prompt.
        let read = readClaudeKeychain
        let item = try await Task.detached { try read() }.value
        let credentials = try ClaudeUsageAPI.credentials(fromKeychainItem: item)
        claudeCredentials = credentials
        return credentials
    }

    private static func send(_ request: URLRequest, for provider: AIProvider) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: return data
        case 401, 403: throw AIUsageError.rejected(provider)
        default: throw AIUsageError.badResponse(provider, "HTTP \(status)")
        }
    }
}

/// Reads the login Keychain item Claude Code keeps its sign-in in. macOS asks the user first.
enum ClaudeKeychain {
    struct Denied: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            status == errSecUserCanceled || status == errSecAuthFailed
                ? "Continent wasn't allowed to read Claude Code's sign-in. Refresh and choose Always Allow."
                : "Couldn't read Claude Code's sign-in from the Keychain (\(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"))."
        }
    }

    static func read() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: ClaudeUsageAPI.keychainService,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { throw AIUsageError.signedOut(.claude) }
        guard status == errSecSuccess, let data = result as? Data else { throw Denied(status: status) }
        return data
    }
}

/// Each service's own colors and type. Names and colors only: no logos.
private extension AIProvider {
    var accent: Color {
        switch self {
        case .claude: Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
        case .chatGPT: Color.white
        }
    }

    var nameFont: Font {
        switch self {
        case .claude: .system(size: 14, weight: .medium, design: .serif)
        case .chatGPT: .system(size: 13, weight: .semibold)
        }
    }
}

struct AIUsageCard: View {
    let feed: AIUsageFeed

    var body: some View {
        ShelfCard(title: "AI usage", width: 312) {
            Button(action: feed.refresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(IslandStyle.secondaryText)
            .help("Refresh now. Refreshes on its own every 5 minutes.")
        } content: {
            HStack(alignment: .top, spacing: 14) {
                ForEach(AIProvider.allCases, id: \.self) { provider in
                    ProviderColumn(provider: provider, state: feed.states[provider] ?? .loading)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
    }
}

private struct ProviderColumn: View {
    let provider: AIProvider
    let state: AIUsageFeed.State

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(provider.name)
                    .font(provider.nameFont)
                    .foregroundStyle(provider == .claude ? provider.accent : IslandStyle.primaryText)
                if case .loaded(let usage) = state, let plan = usage.plan {
                    Text(plan)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(provider.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(provider.accent.opacity(0.16)))
                }
            }
            .frame(height: 18)  // same height for both names, so the meters line up
            switch state {
            case .loading:
                ProgressView().controlSize(.small)
            case .failed(let message):
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(IslandStyle.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(5)
            case .loaded(let usage):
                ForEach(usage.windows, id: \.label) { window in
                    meter(window)
                }
            }
        }
    }

    private func meter(_ window: UsageWindow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(window.label)
                    .font(.system(size: 10))
                    .foregroundStyle(IslandStyle.secondaryText)
                Spacer(minLength: 0)
                Text("\(Int(window.leftPercent.rounded()))% left")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(IslandStyle.primaryText)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(window.leftPercent < 10 ? IslandStyle.danger : provider.accent)
                        .frame(width: geometry.size.width * window.leftPercent / 100)
                }
            }
            .frame(height: 4)
            if let resetsAt = window.resetsAt {
                Text(Self.resetText(resetsAt))
                    .font(.system(size: 9))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .help(resetsAt.formatted(date: .abbreviated, time: .shortened))
            }
        }
    }

    /// "Resets in 2h 41m" within a day, else "Resets Fri 8:00 AM".
    static func resetText(_ date: Date, now: Date = .now) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return "Resetting now" }
        if seconds < 86_400 {
            let minutes = Int(seconds / 60)
            return minutes < 60 ? "Resets in \(max(minutes, 1))m" : "Resets in \(minutes / 60)h \(minutes % 60)m"
        }
        return "Resets " + date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

// MARK: - Murmur

/// Murmur's dictation history, re-read whenever Murmur writes to it.
@MainActor
@Observable
final class MurmurFeed {
    private(set) var recent: [MurmurDictation] = []
    /// Every dictation in the history, for the strip at the top of the Murmur section.
    private(set) var totalCount: Int?
    private(set) var errorMessage: String?
    /// Called with each paste Murmur couldn't make, once, oldest first.
    @ObservationIgnored var onPasteFailed: ((MurmurDictation) -> Void)?
    /// The newest dictation seen so far. Nil until the history is first read.
    @ObservationIgnored private var lastSeenID: Int64?
    /// Goes up each time the history changes, so open views can reload.
    private(set) var version = 0

    let history = MurmurHistory()
    @ObservationIgnored private var lastToken: String?
    @ObservationIgnored private lazy var ticker = Ticker(every: 2) { [weak self] in self?.check() }

    func setActive(_ active: Bool) {
        if active {
            ticker.start()
        } else {
            ticker.stop()
            lastToken = nil
        }
    }

    private func check() {
        let token = history.changeToken()
        guard token != lastToken else { return }
        lastToken = token
        reload()
    }

    func reload() {
        do {
            recent = try history.recent(limit: 30)
            totalCount = try history.count()
            errorMessage = nil
            for failure in MurmurDictation.newPasteFailures(in: recent, after: lastSeenID) {
                onPasteFailed?(failure)
            }
            lastSeenID = max(recent.first?.id ?? 0, lastSeenID ?? 0)
        } catch {
            recent = []
            totalCount = nil
            errorMessage = error.localizedDescription
        }
        version += 1
    }

    #if DEBUG
    /// Preview renders only: show these rows without reading Murmur's history.
    func showForPreview(_ rows: [MurmurDictation], total: Int) {
        recent = rows
        totalCount = total
        errorMessage = nil
    }
    #endif

    func copy(_ dictation: MurmurDictation) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(dictation.text, forType: .string)
    }
}

struct MurmurCard: View {
    let feed: MurmurFeed
    @State private var copiedID: Int64?

    var body: some View {
        ShelfCard(title: "Murmur", width: 240) {
            Button("All") { MurmurHistoryWindow.shared.show(feed: feed) }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(IslandStyle.secondaryText)
                .help("Open the full history to search and copy")
        } content: {
            if let error = feed.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(IslandStyle.danger)
                    .fixedSize(horizontal: false, vertical: true)
            } else if feed.recent.isEmpty {
                Text("Your Murmur dictations show up here. Click one to copy it.")
                    .font(.system(size: 11))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(feed.recent) { dictation in
                            row(dictation)
                        }
                    }
                }
            }
        }
    }

    private func row(_ dictation: MurmurDictation) -> some View {
        Button {
            feed.copy(dictation)
            copiedID = dictation.id
        } label: {
            HStack(spacing: 6) {
                Text(dictation.text.replacingOccurrences(of: "\n", with: " "))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(IslandStyle.primaryText)
                Spacer(minLength: 0)
                if copiedID == dictation.id {
                    Text("Copied").foregroundStyle(IslandStyle.positive)
                } else if let date = dictation.createdAt {
                    Text(MurmurTime.short(date)).foregroundStyle(IslandStyle.secondaryText)
                }
            }
            .font(.system(size: 12))
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(ShelfRowButtonStyle())
        .help(dictation.text)
    }
}

enum MurmurTime {
    /// "4:05 PM" today, "Tue" this week, "Dec 2" before that.
    static func short(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// The full Murmur history in an ordinary window: search, read whole dictations, copy.
@MainActor
final class MurmurHistoryWindow {
    static let shared = MurmurHistoryWindow()
    private var window: NSWindow?

    func show(feed: MurmurFeed) {
        if window == nil {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 480, height: 560),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Murmur history"
            window.isReleasedWhenClosed = false
            window.minSize = CGSize(width: 360, height: 300)
            window.contentView = NSHostingView(rootView: MurmurHistoryView(feed: feed))
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct MurmurHistoryView: View {
    let feed: MurmurFeed
    @State private var search = ""
    @State private var rows: [MurmurDictation] = []
    @State private var errorMessage: String?
    @State private var copiedID: Int64?

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search dictations", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(12)
            Divider()
            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                Text(search.isEmpty ? "No dictations yet." : "Nothing matches \u{201C}\(search)\u{201D}.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(rows) { dictation in
                    row(dictation)
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 360, minHeight: 300)
        .task(id: "\(search)|\(feed.version)") { load() }
    }

    private func row(_ dictation: MurmurDictation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text([dictation.createdAt.map { $0.formatted(date: .abbreviated, time: .shortened) }, dictation.targetApp]
                    .compactMap { $0 }.joined(separator: " in "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(copiedID == dictation.id ? "Copied" : "Copy") {
                    feed.copy(dictation)
                    copiedID = dictation.id
                }
                .controlSize(.small)
            }
            Text(dictation.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private func load() {
        do {
            rows = try feed.history.recent(limit: 500, search: search)
            errorMessage = nil
        } catch {
            rows = []
            errorMessage = error.localizedDescription
        }
    }
}
