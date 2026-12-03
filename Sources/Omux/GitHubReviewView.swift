import SwiftUI

struct GitHubReviewView: View {
    let folder: URL
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: String
    @ViewState private var pull: GitWorktree.PullRequest?
    @ViewState private var error: String?
    @ViewState private var submitting = false
    @ViewState private var submitted = false

    init(folder: URL, draft: String) {
        self.folder = folder
        _draft = ViewState(wrappedValue: draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GitHub Review").font(.headline)
            if let pull {
                Link(pull.url.absoluteString, destination: pull.url)
                if submitted {
                    Label("Review published", systemImage: "checkmark.circle")
                } else if pull.state == "OPEN" {
                    TextEditor(text: $draft)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 180, idealHeight: 260)
                        .accessibilityLabel("Review comment")
                        .disabled(submitting)
                } else {
                    Text("This pull request is \(pull.state.lowercased()).").foregroundStyle(.secondary)
                }
            } else if error == nil {
                ProgressView("Looking up the pull request…")
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                Button(submitted ? "Done" : "Cancel") { dismiss() }.disabled(submitting).keyboardShortcut(.cancelAction)
                if let pull, pull.state == "OPEN", !submitted {
                    Button(submitting ? "Publishing…" : "Publish Review Comment") { submit(to: pull) }
                        .disabled(submitting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || draft.utf8.count > 60_000)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 500)
        .interactiveDismissDisabled(submitting)
        .task {
            do { pull = try await GitWorktree.pullRequest(in: folder) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func submit(to pull: GitWorktree.PullRequest) {
        guard !submitting, !submitted else { return }
        let body = draft
        submitting = true
        error = nil
        Task {
            defer { submitting = false }
            do {
                try await GitWorktree.submitReview(body, to: pull, in: folder)
                submitted = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
