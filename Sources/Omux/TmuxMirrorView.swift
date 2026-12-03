import AppKit
import SwiftUI

struct TmuxMirrorView: View {
    let mirror: TmuxMirror
    let showTerminal: () -> Void
    @AppStorage(TerminalPreferences.fontSizeKey) private var fontSize = TerminalPreferences.fontSize
    @AppStorage(TerminalPreferences.paletteKey) private var savedProfile = ""
    @ViewState private var viewport: CGSize = .zero

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("tmux Window", selection: Binding(
                    get: { mirror.current?.id ?? "" },
                    set: { id in mirror.selectWindow(id) }
                )) {
                    if mirror.windows.isEmpty { Text("tmux").tag("") }
                    ForEach(mirror.windows) { window in Text(window.name).tag(window.id) }
                }
                .labelsHidden()
                .fixedSize()
                ToolButton(icon: "plus", title: "New tmux Window", action: mirror.newWindow)
                    .disabled(!mirror.isConnected)
                Spacer()
                ToolButton(icon: "rectangle.split.2x1", title: "Split tmux Pane Right") { mirror.split(.right) }
                    .disabled(mirror.focusedPane == nil)
                ToolButton(icon: "rectangle.split.1x2", title: "Split tmux Pane Down") { mirror.split(.down) }
                    .disabled(mirror.focusedPane == nil)
                ToolButton(icon: "terminal", title: "Show Standard Terminal", action: showTerminal)
            }
            .padding(.horizontal, 8)
            .frame(height: 37)
            .background(Palette.chrome)
            Divider().overlay(Palette.line)
            if let error = mirror.error, mirror.isConnected {
                Text(error).font(.caption).foregroundStyle(.orange).padding(6)
            }
            GeometryReader { geometry in
                if let window = mirror.current {
                    ForEach(window.layout.panes) { pane in
                        if let terminal = mirror.terminal(pane.id) {
                            let frame = scaled(pane.frame, from: window.layout.size, to: geometry.size)
                            let focused = pane.id == mirror.focusedPane
                            NativeSurface(view: terminal, focus: focused ? mirror.focusGeneration : nil) {
                                mirror.focus(pane.id)
                            }
                            .frame(width: max(0, frame.width - 1), height: max(0, frame.height - 1))
                            .overlay(alignment: .top) {
                                if focused {
                                    Rectangle().fill(Palette.muted).frame(height: 1).allowsHitTesting(false)
                                }
                            }
                            .clipped()
                            .position(x: frame.midX, y: frame.midY)
                            .onChange(of: fontSize, initial: true) { _, size in
                                terminal.font = TerminalProfile.stored(savedProfile).font(at: size)
                            }
                            .onChange(of: savedProfile, initial: true) { _, profile in
                                let appearance = TerminalProfile.stored(profile)
                                terminal.font = appearance.font(at: fontSize)
                                appearance.applyColors(to: terminal)
                            }
                            .accessibilityLabel("tmux pane \(pane.id)")
                        }
                    }
                } else if let error = mirror.error {
                    VStack(spacing: 10) {
                        Text(error).foregroundStyle(Palette.muted).textSelection(.enabled)
                        HStack {
                            Button("Retry", action: mirror.start)
                            Button("Show Terminal", action: showTerminal)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView("Connecting to tmux…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in viewport = size }
            .background(Palette.line)
        }
        .onAppear(perform: mirror.start)
        .onDisappear(perform: mirror.stop)
        .task(id: SizeRequest(viewport: viewport, font: fontSize, profile: savedProfile, connected: mirror.isConnected)) {
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            guard viewport.width > 0, viewport.height > 0, mirror.isConnected else { return }
            let font = TerminalProfile.stored(savedProfile).font(at: fontSize)
            let width = ("M" as NSString).size(withAttributes: [.font: font]).width
            let height = ceil(font.ascender - font.descender + font.leading)
            mirror.resize(columns: Int(viewport.width / max(1, width)), rows: Int(viewport.height / max(1, height)))
        }
    }

    private struct SizeRequest: Equatable {
        let viewport: CGSize
        let font: Int
        let profile: String
        let connected: Bool
    }

    private func scaled(_ rect: CGRect, from cells: CGSize, to screen: CGSize) -> CGRect {
        let width = screen.width / cells.width
        let height = screen.height / cells.height
        return CGRect(x: rect.minX * width, y: rect.minY * height, width: rect.width * width, height: rect.height * height)
    }
}
