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

/// The last few finished steps, newest first, under the session's row.
struct AgentTimeline: View {
    let session: AgentSession

    var body: some View {
        let steps = Array(session.steps.suffix(3).reversed())
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(index == 0 ? IslandStyle.claudeCoral : IslandStyle.secondaryText.opacity(0.5))
                            .frame(width: 5, height: 5)
                        Text(step.tool)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(IslandStyle.primaryText)
                            .frame(width: 44, alignment: .leading)
                        Text(step.detail)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IslandStyle.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(step.at, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(IslandStyle.secondaryText)
                    }
                    .frame(height: 16)
                }
            }
            .padding(.leading, 32)
            .padding(.trailing, 8)
            .padding(.bottom, 4)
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

// MARK: - Notes

/// Notes on the left, the open note on the right. Saves as you type.
struct NotesSection: View {
    let feed: NotesFeed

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
                MarkdownEditor(text: Binding(get: { feed.text }, set: { feed.text = $0 }))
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

// MARK: - Downloads

/// The download the island is showing, in progress or just finished.
struct LiveDownload: Equatable {
    var fileName: String
    /// The file to reveal: the browser's partial file while downloading.
    var url: URL
    var progress: DownloadProgress?
    var finishedBytes: Int64?

    @MainActor init?(_ activities: ActivityCenter) {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        switch activities.content(of: .download) {
        case .downloadProgress(let progress):
            fileName = progress.count > 1 ? "\(progress.count) downloads" : progress.fileName
            url = folder.appendingPathComponent(progress.partialName ?? progress.fileName)
            self.progress = progress
        case .download(let name, let bytes, _):
            fileName = name
            url = folder.appendingPathComponent(name)
            finishedBytes = bytes
        default:
            return nil
        }
    }
}

/// The open form of the download activity: name, size, speed, time left, Reveal and Open.
struct DownloadRow: View {
    let download: LiveDownload
    @Environment(\.islandAccent) private var accent

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if download.progress != nil {
                    ProgressRing(fraction: download.progress?.fraction)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(IslandStyle.positive)
                }
            }
            .frame(width: 16, height: 16)
            Text(download.fileName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IslandStyle.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(detail)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(IslandStyle.secondaryText)
                .lineLimit(1)
            Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([download.url]) }
                .buttonStyle(IslandTextButtonStyle())
                .help("Show in Finder")
            Button("Open") { NSWorkspace.shared.open(download.url) }
                .buttonStyle(IslandTextButtonStyle())
                .disabled(download.progress != nil)
                .help(download.progress != nil ? "Opens once the download finishes" : "Open the file")
        }
        .padding(.horizontal, 8)
        .frame(height: IslandStyle.rowHeight)
        .islandCard(radius: IslandStyle.rowRadius)
    }

    private var detail: String {
        if let bytes = download.finishedBytes {
            return "Done, " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        guard let progress = download.progress else { return "" }
        let soFar = ByteCountFormatter.string(fromByteCount: progress.bytesSoFar, countStyle: .file)
        var parts = [progress.totalBytes.map { "\(soFar) of \(ByteCountFormatter.string(fromByteCount: $0, countStyle: .file))" } ?? "\(soFar) so far"]
        if let speed = progress.bytesPerSecond {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/s")
        }
        if let left = progress.secondsLeft {
            let formatter = DateComponentsFormatter()
            formatter.unitsStyle = .abbreviated
            formatter.allowedUnits = left >= 3600 ? [.hour, .minute] : [.minute, .second]
            parts.append((formatter.string(from: left) ?? "") + " left")
        }
        return parts.joined(separator: ", ")
    }
}
