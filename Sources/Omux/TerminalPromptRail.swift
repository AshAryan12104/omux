import SwiftUI

struct TerminalPromptRail: View {
    let session: TerminalSession
    @ViewState private var rows: [Int] = []
    @ViewState private var total = 0

    var body: some View {
        Group {
            if !rows.isEmpty {
                GeometryReader { geometry in
                    let height = max(1, geometry.size.height - 8)
                    Canvas { context, size in
                        let scale = height / CGFloat(max(1, total - 1))
                        for y in Set(rows.map { Int(CGFloat($0) * scale) }) {
                            context.fill(Path(roundedRect: CGRect(x: 2, y: CGFloat(y) + 4, width: size.width - 4, height: 2),
                                              cornerRadius: 1), with: .color(Palette.muted))
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { gesture in
                        let target = Int((gesture.location.y - 4) / height * CGFloat(max(1, total - 1)))
                        if let row = rows.min(by: { abs($0 - target) < abs($1 - target) }) {
                            session.revealPrompt(at: row)
                        }
                    })
                }
                .frame(width: 12)
                .help("Click a marker to jump to a shell prompt")
                .accessibilityLabel("Shell prompt markers")
                .accessibilityAction(named: "Jump to Last Shell Prompt") { _ = session.jumpToLastPrompt() }
            } else {
                Color.clear.frame(width: 0)
            }
        }
        .task(id: session.id) {
            var revision: Int?
            while !Task.isCancelled {
                if session.promptRevision != revision {
                    revision = session.promptRevision
                    let positions = session.promptLocations()
                    rows = positions.rows
                    total = positions.total
                }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
    }
}
