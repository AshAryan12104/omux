import SwiftUI

struct WorkspaceConnectionView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var kind = Kind.ssh
    @ViewState private var host = ""
    @ViewState private var port = ""
    @ViewState private var session = ""
    @ViewState private var error: String?

    private enum Kind: String, CaseIterable, Identifiable {
        case ssh = "SSH"
        case tmux = "tmux"
        case remoteTmux = "SSH + tmux"
        var id: Self { self }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect a Workspace").font(.headline)
            Picker("Connection", selection: $kind) {
                ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if kind != .tmux {
                TextField("Host, SSH alias, or user@host", text: $host)
                TextField("Port (optional)", text: $port)
                Text("Uses your Mac’s SSH configuration. Host verification and login happen in the terminal.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            if kind != .ssh {
                TextField("Session name", text: $session)
                Text(kind == .tmux ? "Attaches to a local tmux session or creates it if it is missing."
                     : "Attach to the same tmux session from multiple devices. The SSH host must have tmux installed.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Connect", action: connect).keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 400)
        .onChange(of: kind) { _, _ in error = nil }
    }

    private func connect() {
        let connection: WorkspaceConnection
        switch kind {
        case .ssh, .remoteTmux:
            let value = port.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty, Int(value).map({ (1...65535).contains($0) }) != true {
                error = "Enter a port between 1 and 65535."
                return
            }
            let destination = host.trimmingCharacters(in: .whitespacesAndNewlines)
            connection = kind == .ssh ? .ssh(destination: destination, port: Int(value))
                : .remoteTmux(destination: destination, port: Int(value),
                              session: session.trimmingCharacters(in: .whitespacesAndNewlines))
        case .tmux:
            connection = .tmux(session: session.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if model.openConnection(connection) { dismiss() }
        else { error = connection.unavailableMessage }
    }
}
