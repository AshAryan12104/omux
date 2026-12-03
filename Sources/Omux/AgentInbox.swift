import OmuxSessions
import SwiftUI

struct AgentRecord: Codable, Identifiable {
    let provider: AgentProvider
    let sessionID: String
    let directory: URL
    let terminalID: UUID
    let activity: TerminalActivity
    let date: Date
    var id: String { "\(provider.rawValue):\(sessionID)" }
}

struct AgentInbox: View {
    let model: AppModel
    let windows: WorkspaceWindows
    @Environment(\.dismiss) private var dismiss
    @ViewState private var provider = AgentProvider.codex
    @ViewState private var sessionID = ""
    @ViewState private var showsResume = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Agent Inbox").font(.headline)
                Spacer()
                Button("Resume by ID…") { showsResume = true }
            }
            if model.services.agentRecords.isEmpty {
                Text("Agent sessions appear here when a lifecycle hook reports them. You can also resume a session by ID.")
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.services.agentRecords) { record in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.provider.title).fontWeight(.medium)
                                    Text("\(record.activity.rawValue.capitalized) · \(record.directory.lastPathComponent)")
                                        .font(.caption).foregroundStyle(Palette.muted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if windows.canFocusAgent(record) {
                                    Button("Open Terminal") {
                                        dismiss()
                                        windows.focusAgent(record)
                                    }
                                } else {
                                    Button("Resume") {
                                        if model.resumeAgent(provider: record.provider, session: record.sessionID,
                                                             directory: record.directory) { dismiss() }
                                    }
                                }
                            }
                            .help(record.sessionID)
                        }
                    }
                }
                .frame(maxHeight: 290)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 470)
        .sheet(isPresented: $showsResume) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Resume Agent Session").font(.headline)
                Picker("Agent", selection: $provider) {
                    ForEach(AgentProvider.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("Session ID", text: $sessionID)
                Text("The agent opens in the current workspace folder.").font(.caption).foregroundStyle(Palette.muted)
                HStack {
                    Spacer()
                    Button("Cancel") { showsResume = false }.keyboardShortcut(.cancelAction)
                    Button("Resume") {
                        if model.resumeAgent(provider: provider, session: cleanID) {
                            showsResume = false
                            dismiss()
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!provider.accepts(sessionID: cleanID))
                }
            }
            .padding(16)
            .frame(width: 390)
        }
    }

    private var cleanID: String { sessionID.trimmingCharacters(in: .whitespacesAndNewlines) }
}
