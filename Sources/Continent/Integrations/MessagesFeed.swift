import AppKit
import Contacts
import ContinentCore
import Foundation
import Observation

/// New messages from the Messages app, read-only from its database. Needs Full Disk Access.
/// Message text stays in memory only and is never logged.
@MainActor
@Observable
final class MessagesFeed {
    enum SendState: Equatable { case idle, sending, sent, failed(String) }

    private(set) var errorMessage: String?
    /// The chat the island shows: the one with the newest incoming message.
    private(set) var chatGUID: String?
    private(set) var chatTitle: String = ""
    private(set) var thread: [MessageRow] = []
    private(set) var senderNames: [String: String] = [:]
    private(set) var sendState: SendState = .idle
    var draft: String = ""

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let activities: ActivityCenter
    @ObservationIgnored private let database = MessagesDatabase()
    @ObservationIgnored private var lastRowID: Int64?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var unread: [String: Int] = [:]
    @ObservationIgnored private let contacts = CNContactStore()
    @ObservationIgnored private var contactsAllowed = false

    static let pollInterval: TimeInterval = 1.5
    static let headsUpDuration: TimeInterval = 5

    var isRunning: Bool { timer != nil }

    init(settings: AppSettings, activities: ActivityCenter) {
        self.settings = settings
        self.activities = activities
    }

    func setActive(_ active: Bool) {
        guard active else {
            timer?.invalidate()
            timer = nil
            lastRowID = nil
            activities.dismiss(.message)
            return
        }
        guard timer == nil else { return }
        requestContacts()
        poll()
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func requestContacts() {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            contactsAllowed = true
        case .notDetermined:
            contacts.requestAccess(for: .contacts) { granted, _ in
                Task { @MainActor [weak self] in self?.contactsAllowed = granted }
            }
        default:
            contactsAllowed = false
        }
    }

    private func poll() {
        do {
            guard let last = lastRowID else {
                // First read: start from now. Older messages aren't news.
                lastRowID = try database.latestRowID()
                errorMessage = nil
                return
            }
            let rows = try database.messages(after: last)
            errorMessage = nil
            guard let newest = rows.last else { return }
            lastRowID = newest.id
            let incoming = rows.filter { !$0.isFromMe && !$0.isReaction && !settings.mutedChats.contains($0.chatGUID) }
            for row in rows where row.isFromMe { unread[row.chatGUID] = nil }
            guard let latest = incoming.last else {
                if let chatGUID, rows.contains(where: { $0.chatGUID == chatGUID }) { loadThread(chatGUID) }
                return
            }
            for row in incoming { unread[row.chatGUID, default: 0] += 1 }
            announce(latest)
        } catch let error as MessagesError {
            errorMessage = error.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func announce(_ row: MessageRow) {
        chatGUID = row.chatGUID
        let sender = name(for: row.handle)
        chatTitle = row.groupName ?? sender
        loadThread(row.chatGUID)
        // Message text stays off a locked screen, and off entirely when hidden in Settings.
        let hideText = settings.hideMessageText || Self.screenIsLocked
        let message = IncomingMessage(
            chatGUID: row.chatGUID,
            sender: sender,
            preview: hideText ? nil : row.displayText,
            count: unread[row.chatGUID] ?? 1,
            groupName: row.isGroup ? (row.groupName ?? "a group") : nil
        )
        activities.post(.message(message), duration: Self.headsUpDuration)
    }

    func loadThread(_ guid: String) {
        do {
            thread = try database.thread(chatGUID: guid, count: 2)
            for handle in Set(thread.compactMap(\.handle)) { _ = name(for: handle) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The island opened on this chat: its messages count as seen.
    func markSeen() {
        if let chatGUID { unread[chatGUID] = nil }
    }

    func name(for handle: String?) -> String {
        guard let handle else { return "You" }
        if let known = senderNames[handle] { return known }
        let name = lookUp(handle) ?? handle
        senderNames[handle] = name
        return name
    }

    private func lookUp(_ handle: String) -> String? {
        guard contactsAllowed else { return nil }
        let predicate = handle.contains("@")
            ? CNContact.predicateForContacts(matchingEmailAddress: handle)
            : CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: handle))
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
        guard let contact = try? contacts.unifiedContacts(matching: predicate, keysToFetch: keys).first else { return nil }
        let name = CNContactFormatter.string(from: contact, style: .fullName)
        return (name?.isEmpty == false) ? name : nil
    }

    /// Sends the draft into the open chat through the Messages app.
    func send() {
        guard let chatGUID else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sendState = .sending
        let script = """
            tell application id "com.apple.MobileSMS"
                send "\(Self.escape(text))" to chat id "\(Self.escape(chatGUID))"
            end tell
            """
        var error: NSDictionary?
        guard let apple = NSAppleScript(source: script) else {
            sendState = .failed("The send script didn't compile.")
            return
        }
        apple.executeAndReturnError(&error)
        if let error {
            sendState = .failed(error[NSAppleScript.errorMessage] as? String ?? "Messages didn't send it.")
        } else {
            // Messages reports sending, not delivery.
            sendState = .sent
            draft = ""
            unread[chatGUID] = nil
        }
    }

    func resetSendState() {
        if sendState != .sending { sendState = .idle }
    }

    func mute(_ guid: String) {
        if !settings.mutedChats.contains(guid) { settings.mutedChats.append(guid) }
        activities.dismiss(.message)
    }

    func openInMessages() {
        if let handle = thread.last(where: { $0.handle != nil })?.handle, thread.allSatisfy({ !$0.isGroup }),
           let url = URL(string: "imessage:\(handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle)") {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    #if DEBUG
    func showForPreview(title: String, thread: [MessageRow], names: [String: String]) {
        chatGUID = thread.first?.chatGUID
        chatTitle = title
        self.thread = thread
        senderNames = names
    }
    #endif

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    static var screenIsLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
