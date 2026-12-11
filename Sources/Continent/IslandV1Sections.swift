import AppKit
import ContinentCore
import SwiftUI

// MARK: - Agents: sessions and approvals

/// One row per Claude Code session: its state, the project, what it's doing, lines changed.
struct AgentSessionRow: View {
    let session: AgentSession
    let hub: AgentHub
    @State private var hovering = false

    var body: some View {
        Button { hub.showHost(of: session) } label: {
            HStack(spacing: 10) {
                AgentStateMark(state: Self.summaryState(session.state))
                    .frame(width: 14)
                Text(session.project)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                    .frame(width: 110, alignment: .leading)
                Text(activity)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if session.linesAdded + session.linesRemoved > 0 {
                    Text("+\(session.linesAdded)").font(.system(size: 11, design: .monospaced)).foregroundStyle(IslandStyle.statusGood)
                    Text("-\(session.linesRemoved)").font(.system(size: 11, design: .monospaced)).foregroundStyle(IslandStyle.statusBad)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: IslandStyle.rowHeight)
            .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius).fill(hovering ? IslandStyle.rowFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }

    private var activity: String {
        switch session.state {
        case .working: session.tool.map { "\($0) \(session.detail)" } ?? "Thinking"
        case .waitingForApproval: "Waiting for approval: \(session.tool ?? "")"
        case .waitingForInput: "Waiting for you"
        case .finished: "Finished"
        case .failed: "Stopped with an error"
        }
    }

    private var help: String {
        let steps = session.steps.suffix(4).map { "\($0.tool) \($0.detail)" }.joined(separator: "\n")
        let open = session.hostBundleID == nil ? "" : "Click to bring its window forward.\n"
        return open + (steps.isEmpty ? activity : "Recent steps:\n" + steps)
    }

    static func summaryState(_ state: AgentSession.State) -> AgentSummary.State {
        switch state {
        case .working: .working
        case .waitingForApproval, .waitingForInput: .waiting
        case .finished: .finished
        case .failed: .failed
        }
    }
}

/// A permission request in full, with Deny and Approve. The buttons ignore clicks for the
/// first moment, so a click meant for something else can't approve a command.
struct AgentApprovalCard: View {
    let request: AgentApprovalRequest
    let hub: AgentHub
    @State private var armed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                PulsingDot(color: IslandStyle.statusWarn)
                Text("\(request.agent) wants to use \(request.toolName) in \(request.project)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if hub.pending.count > 1 {
                    MonoLabel("\(hub.pending.count) waiting")
                }
            }
            ScrollView {
                Text(request.detail.isEmpty ? "(no arguments)" : request.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IslandStyle.primaryText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(6)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius).fill(IslandStyle.surface))
            HStack(spacing: 8) {
                Text("Unanswered after a minute, Claude Code asks in the terminal instead.")
                    .font(.system(size: 10))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Button("Deny") { hub.decide(request.id, .deny(reason: "Denied in Continent.")) }
                    .buttonStyle(IslandTextButtonStyle())
                Button("Approve") { hub.decide(request.id, .allow) }
                    .buttonStyle(IslandPillButtonStyle())
            }
            .disabled(!armed)
            .opacity(armed ? 1 : 0.5)
        }
        .task(id: request.id) {
            armed = false
            try? await Task.sleep(for: .seconds(AgentHub.settleDelay))
            armed = true
        }
    }
}

// MARK: - Messages

struct MessagesSection: View {
    let feed: MessagesFeed
    let settings: AppSettings
    let openSettings: () -> Void
    @FocusState private var replyFocused: Bool

    var body: some View {
        if !settings.showMessages {
            explainer("Messages is off", "Turn it on in Settings to see new messages here.", button: "Open Settings", action: openSettings)
        } else if let error = feed.errorMessage {
            explainer("Continent can't read Messages yet", error, button: "Open Full Disk Access",
                      action: MessagesFeed.openFullDiskAccessSettings)
        } else if feed.chatGUID == nil {
            explainer("No new messages", "Messages that arrive while Continent runs show up here.", button: nil, action: {})
        } else {
            VStack(alignment: .leading, spacing: 5) {
                header
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(feed.thread) { row in bubble(row) }
                }
                Spacer(minLength: 0)
                reply
            }
            .padding(.horizontal, 8)
            .onAppear { feed.markSeen() }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Avatar(initials: IncomingMessage(chatGUID: "", sender: feed.chatTitle, preview: nil, count: 1).initials, size: 20)
            Text(feed.chatTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(1)
            Spacer(minLength: 6)
            if !settings.hideMessageText,
               let code = feed.thread.last(where: { !$0.isFromMe }).flatMap({ VerificationCode.find(in: $0.displayText) }) {
                Button("Copy code \(code)") {
                    // Marked concealed and transient so clipboard histories, Continent's own
                    // included, don't keep the code.
                    let item = NSPasteboardItem()
                    item.setString(code, forType: .string)
                    item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
                    item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([item])
                }
                .buttonStyle(IslandTextButtonStyle())
            }
            Button("Mute") { if let guid = feed.chatGUID { feed.mute(guid) } }
                .buttonStyle(IslandTextButtonStyle())
                .help("Stop showing this chat in the island")
            Button("Open", action: feed.openInMessages)
                .buttonStyle(IslandTextButtonStyle())
                .help("Open this chat in Messages")
        }
    }

    private func bubble(_ row: MessageRow) -> some View {
        HStack(spacing: 0) {
            if row.isFromMe { Spacer(minLength: 60) }
            Text(text(row))
                .font(.system(size: 11))
                .foregroundStyle(row.isFromMe ? .white : IslandStyle.primaryText)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(row.isFromMe ? IslandStyle.messageBlue : IslandStyle.surfaceHover))
                .help(settings.hideMessageText ? "" : row.displayText)
            if !row.isFromMe { Spacer(minLength: 60) }
        }
    }

    private func text(_ row: MessageRow) -> String {
        if settings.hideMessageText { return row.isFromMe ? "You" : "Message" }
        let body = row.displayText
        guard row.isGroup, !row.isFromMe else { return body }
        return "\(feed.name(for: row.handle)): \(body)"
    }

    private var reply: some View {
        HStack(spacing: 8) {
            TextField("Reply", text: Binding(get: { feed.draft }, set: { feed.draft = $0; feed.resetSendState() }))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(IslandStyle.primaryText)
                .focused($replyFocused)
                .onSubmit(feed.send)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(IslandStyle.surface))
                .overlay(Capsule().strokeBorder(IslandStyle.border, lineWidth: 1))
            switch feed.sendState {
            case .sending: ProgressView().controlSize(.mini)
            case .sent: MonoLabel("Sent", color: IslandStyle.statusGood)
            case .failed(let message): MonoLabel("Not sent", color: IslandStyle.statusBad).help(message)
            case .idle: EmptyView()
            }
            Button("Send", action: feed.send)
                .buttonStyle(IslandPillButtonStyle())
                .disabled(feed.draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func explainer(_ title: String, _ detail: String, button: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "message")
                .font(.system(size: 20))
                .foregroundStyle(IslandStyle.secondaryText)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(IslandStyle.primaryText)
                Text(detail).font(.system(size: 12)).foregroundStyle(IslandStyle.secondaryText).lineLimit(3)
            }
            Spacer(minLength: 12)
            if let button {
                Button(button, action: action).buttonStyle(IslandPillButtonStyle()).fixedSize()
            }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 8)
    }
}

// MARK: - Notes

/// Notes on the left, the open note on the right. Saves as you type.
struct NotesSection: View {
    let feed: NotesFeed
    @FocusState private var editorFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(feed.notes) { note in
                        NoteListRow(note: note, isOpen: feed.openNote == note.url) { feed.open(note.url) }
                    }
                }
            }
            .frame(width: 150)
            Rectangle().fill(IslandStyle.border).frame(width: 1)
            if feed.openNote != nil {
                TextEditor(text: Binding(get: { feed.text }, set: { feed.text = $0 }))
                    .font(.system(size: 13))
                    .foregroundStyle(IslandStyle.primaryText)
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .onAppear { editorFocused = true }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(feed.errorMessage ?? "Pick a note, or start a new one.")
                        .font(.system(size: 12))
                        .foregroundStyle(feed.errorMessage == nil ? IslandStyle.secondaryText : IslandStyle.danger)
                    Button("New note", action: feed.newNote).buttonStyle(IslandPillButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onAppear {
            if feed.openNote == nil, let latest = feed.notes.first { feed.open(latest.url) }
        }
    }
}

private struct NoteListRow: View {
    let note: NoteFile
    let isOpen: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 1) {
                Text(note.title)
                    .font(.system(size: 12, weight: isOpen ? .semibold : .regular))
                    .foregroundStyle(IslandStyle.primaryText)
                    .lineLimit(1)
                Text(note.modified.formatted(.relative(presentation: .named)))
                    .font(.system(size: 10))
                    .foregroundStyle(IslandStyle.secondaryText)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: IslandStyle.rowRadius)
                .fill(isOpen ? IslandStyle.surfaceHover : (hovering ? IslandStyle.rowFill : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
