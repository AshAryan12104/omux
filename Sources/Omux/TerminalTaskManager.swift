import SwiftUI
import OmuxSessions

struct TerminalTaskManager: View {
    let windows: WorkspaceWindows
    @Environment(\.dismiss) private var dismiss

    private struct TaskRow: Identifiable {
        let id: UUID
        let windowID: UUID
        let workspace: Workspace
        let terminal: TerminalSession
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Terminal Task Manager").font(.headline)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let tasks = rows
                if tasks.isEmpty {
                    Text("There are no terminal tasks in open windows.")
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 150)
                } else {
                    Table(tasks) {
                        TableColumn("Terminal") { row in
                            Button(row.terminal.title) {
                                windows.model(for: row.windowID).focusTerminal(id: row.id, workspaceID: row.workspace.id)
                                dismiss()
                                windows.raise(row.windowID)
                            }
                            .buttonStyle(.link)
                        }
                        TableColumn("Workspace") { row in Text(row.workspace.title).lineLimit(1) }
                        TableColumn("PID") { row in Text(row.terminal.processID.map(String.init) ?? "—") }
                            .width(min: 55, ideal: 70)
                        TableColumn("Status") { row in
                            Text(row.terminal.activity?.rawValue.capitalized ?? (row.terminal.isRunning ? "Running" : "Exited"))
                        }
                            .width(min: 65, ideal: 75)
                    }
                    .frame(minHeight: 230, idealHeight: 315)
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 570)
    }

    private var rows: [TaskRow] {
        windows.visibleIDs.flatMap { windowID in
            windows.model(for: windowID).workspaces.flatMap { workspace in
                workspace.tree.panes.flatMap(\.tabs).compactMap { tab in
                    guard case .terminal(let terminal) = tab.content else { return nil }
                    return TaskRow(id: terminal.id, windowID: windowID, workspace: workspace, terminal: terminal)
                }
            }
        }
    }
}
