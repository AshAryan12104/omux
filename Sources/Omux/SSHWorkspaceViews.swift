import Observation
import SwiftUI

@Observable
final class SSHRemoteDraft: Identifiable {
    let id = UUID()
    let endpoint: SSHWorkspaceEndpoint
    let path: String
    private(set) var original: String
    var text: String
    var saving = false
    var error: String?
    var edited: Bool { !text.utf8.elementsEqual(original.utf8) }

    init(endpoint: SSHWorkspaceEndpoint, path: String, value: String) {
        self.endpoint = endpoint
        self.path = path
        original = value
        text = value
    }

    func save() async {
        guard edited, !saving else { return }
        saving = true
        defer { saving = false }
        let value = text
        do {
            try await SSHRemoteFiles.save(value, replacing: original, at: path, on: endpoint)
            original = value
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SSHExplorer: View {
    let model: AppModel
    let endpoint: SSHWorkspaceEndpoint
    @ViewState private var path = "."
    @ViewState private var directory: SSHRemoteDirectory?
    @ViewState private var request = UUID()
    @ViewState private var error: String?
    @ViewState private var loading = false
    @ViewState private var showsHidden = false
    @ViewState private var showsPath = false
    @ViewState private var enteredPath = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Remote Files").font(.system(size: 13, weight: .semibold))
                Spacer()
                ToolButton(icon: "arrow.clockwise", title: "Refresh Remote Files") { request = UUID() }
                Menu {
                    Button("Go to Folder…") { enteredPath = directory?.path ?? path; showsPath = true }
                    Button(showsHidden ? "Hide Hidden Files" : "Show Hidden Files") { showsHidden.toggle() }
                } label: {
                    Image(systemName: "ellipsis").accessibilityLabel("Remote File Actions")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            HStack(spacing: 5) {
                ToolButton(icon: "arrow.up", title: "Parent Directory") {
                    go(to: ((directory?.path ?? "/") as NSString).deletingLastPathComponent)
                }
                .disabled(directory == nil || directory?.path == "/")
                Text(directory?.path ?? endpoint.destination).font(.system(size: 11, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 7)
            .frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.chrome)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if loading {
                        ProgressView().controlSize(.small).padding(8)
                    } else if let error {
                        Text(error).font(.caption).foregroundStyle(Palette.muted).padding(10)
                    } else if let directory {
                        let items = directory.items.filter { showsHidden || !$0.name.hasPrefix(".") }
                        ForEach(items) { item in
                            Button {
                                if item.isDirectory { go(to: item.path) }
                                else { model.openRemoteFile(item.path, endpoint: endpoint) }
                            } label: {
                                Label(item.name, systemImage: item.isDirectory ? "folder" : "doc.text")
                                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(SidebarRowStyle(selected: false))
                            .help(item.path)
                        }
                        if items.isEmpty { Text("This directory is empty.").foregroundStyle(Palette.muted).padding(10) }
                        if directory.truncated { Text("The server listing reached the 2,000-entry limit.").font(.caption).padding(10) }
                    }
                }
                .padding(5)
            }
        }
        .font(.system(size: 12))
        .background(Palette.sidebar)
        .task(id: request) {
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            do {
                let result = try await SSHRemoteFiles.list(path, on: endpoint)
                guard !Task.isCancelled else { return }
                directory = result
                path = result.path
                error = nil
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
        .alert("Go to Remote Folder", isPresented: $showsPath) {
            TextField("Remote path", text: $enteredPath)
            Button("Go") { go(to: enteredPath) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func go(to destination: String) {
        guard !destination.isEmpty, destination.utf8.count <= 8_192, !destination.contains("\0") else { return }
        path = destination
        request = UUID()
    }
}

struct SSHRemoteEditor: View {
    @Bindable var draft: SSHRemoteDraft
    @Environment(\.dismiss) private var dismiss
    @ViewState private var confirmsDiscard = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(draft.path).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if draft.saving { ProgressView().controlSize(.small) }
                Button("Save") { Task { await draft.save() } }
                    .keyboardShortcut("s")
                    .disabled(!draft.edited || draft.saving)
                Button("Done") {
                    if draft.edited { confirmsDiscard = true }
                    else { dismiss() }
                }
                .disabled(draft.saving)
            }
            .padding(12)
            Divider()
            if let error = draft.error {
                Text(error).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            TextEditor(text: $draft.text).font(.system(.body, design: .monospaced)).padding(8)
        }
        .frame(minWidth: 600, minHeight: 400)
        .interactiveDismissDisabled(draft.edited || draft.saving)
        .confirmationDialog("Discard remote file edits?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard Edits", role: .destructive) { dismiss() }
        }
    }
}

struct SSHPortForwardView: View {
    let endpoint: SSHWorkspaceEndpoint
    let workspace: Workspace
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var local = ""
    @ViewState private var remote = ""
    @ViewState private var error: String?
    @ViewState private var updating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SSH Port Forwarding").font(.headline)
            Text(endpoint.destination).foregroundStyle(.secondary)
            HStack {
                TextField("Remote port", text: $remote)
                TextField("Local port (optional)", text: $local)
                Button("Forward", action: add).disabled(updating)
            }
            if let error { Text(error).foregroundStyle(.red) }
            ForEach(workspace.sshForwards) { forwarding in
                HStack {
                    Text("localhost:\(forwarding.local) → remote :\(forwarding.remote)")
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    Button("Open in Browser") {
                        model.openLocalPort(forwarding.local, in: workspace)
                        dismiss()
                    }
                    Button("Stop") { change(forwarding, cancel: true) }.disabled(updating)
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 430)
        .interactiveDismissDisabled(updating)
    }

    private func add() {
        let requested = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        let localValue = local.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let remotePort = UInt16(requested), remotePort > 0,
              let localPort = UInt16(localValue.isEmpty ? requested : localValue), localPort > 0 else {
            error = "Enter ports between 1 and 65535."
            return
        }
        guard !workspace.sshForwards.contains(where: { $0.local == localPort }) else {
            error = "This local port is already forwarded."
            return
        }
        change(SSHPortForward(local: localPort, remote: remotePort), cancel: false)
    }

    private func change(_ forwarding: SSHPortForward, cancel: Bool) {
        updating = true
        Task {
            defer { updating = false }
            do {
                try await SSHRemoteFiles.changeForward(forwarding, cancel: cancel, on: endpoint)
                if cancel { workspace.sshForwards.removeAll { $0.id == forwarding.id } }
                else { workspace.sshForwards.append(forwarding); remote = ""; local = "" }
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}
