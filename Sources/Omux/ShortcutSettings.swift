import AppKit
import SwiftUI

enum WorkspaceShortcut: String, CaseIterable, Identifiable {
    case newWindow, newWorkspace, commandPalette, searchTerminals, splitRight, splitDown, paneZoom
    case newTerminalTab, newBrowserTab, closeTab, previousTab, nextTab, toggleWindows, toggleFiles
    case openFolder, splitLeft, splitUp, findInTab, editWorkspaceDetails, browserAddress, browserReload, browserReloadFromOrigin
    case focusBack, focusForward, recentlyClosed, notifications, agentInbox, taskManager, tmuxMirror

    var id: Self { self }

    var title: String {
        switch self {
        case .newWindow: "New Window"
        case .newWorkspace: "New Workspace"
        case .commandPalette: "Command Palette"
        case .searchTerminals: "Search All Terminals"
        case .splitRight: "Split Right"
        case .splitDown: "Split Down"
        case .paneZoom: "Zoom Focused Pane"
        case .newTerminalTab: "New Terminal Tab"
        case .newBrowserTab: "New Browser Tab"
        case .closeTab: "Close Tab"
        case .previousTab: "Previous Tab"
        case .nextTab: "Next Tab"
        case .toggleWindows: "Toggle Windows Sidebar"
        case .toggleFiles: "Toggle Files Sidebar"
        case .openFolder: "Open Workspace Folder"
        case .splitLeft: "Split Left"
        case .splitUp: "Split Up"
        case .findInTab: "Find in Tab"
        case .editWorkspaceDetails: "Edit Workspace Details"
        case .browserAddress: "Focus Browser Address"
        case .browserReload: "Reload Browser"
        case .browserReloadFromOrigin: "Reload Browser from Origin"
        case .focusBack: "Focus Back"
        case .focusForward: "Focus Forward"
        case .recentlyClosed: "Recently Closed"
        case .notifications: "Terminal Alerts"
        case .agentInbox: "Agent Inbox"
        case .taskManager: "Task Manager"
        case .tmuxMirror: "Toggle tmux Mirror"
        }
    }

    var defaultBinding: String {
        switch self {
        case .newWindow: "cmd+shift+n"
        case .newWorkspace: "cmd+n"
        case .commandPalette: "cmd+shift+p"
        case .searchTerminals: "cmd+option+f"
        case .splitRight: "cmd+d"
        case .splitDown: "cmd+shift+d"
        case .paneZoom: "cmd+option+return"
        case .newTerminalTab: "cmd+t"
        case .newBrowserTab: "cmd+shift+b"
        case .closeTab: "cmd+shift+w"
        case .previousTab: "cmd+shift+["
        case .nextTab: "cmd+shift+]"
        case .toggleWindows: "cmd+b"
        case .toggleFiles: "cmd+shift+e"
        case .openFolder: "cmd+o"
        case .findInTab: "cmd+f"
        case .editWorkspaceDetails: "cmd+shift+r"
        case .browserAddress: "cmd+l"
        case .browserReload: "cmd+r"
        case .browserReloadFromOrigin: "cmd+option+shift+r"
        case .focusBack: "cmd+["
        case .focusForward: "cmd+]"
        case .notifications: "cmd+i"
        case .splitLeft, .splitUp, .recentlyClosed, .agentInbox, .taskManager, .tmuxMirror: "none"
        }
    }
}

struct WorkspaceShortcuts {
    static let defaultsKey = "WorkspaceShortcuts.v1"
    var overrides: [String: String] = [:]

    init(_ json: String) {
        overrides = (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
    }

    var json: String {
        (try? JSONEncoder().encode(overrides)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func binding(for action: WorkspaceShortcut) -> String {
        if let value = overrides[action.rawValue] { return value }
        if action == .editWorkspaceDetails || action == .browserReloadFromOrigin,
           let stroke = Self.parse(action.defaultBinding),
           WorkspaceShortcut.allCases.contains(where: { other in
               guard let value = overrides[other.rawValue] else { return false }
               return Self.parse(value) == stroke || Self.chord(value)?.prefix == stroke
           }) {
            // Older versions allowed custom bindings on these two previously unregistered keys.
            return "none"
        }
        return action.defaultBinding
    }

    func shortcut(for action: WorkspaceShortcut) -> KeyboardShortcut? {
        let value = binding(for: action)
        if value == "none" || Self.chord(value) != nil { return nil }
        return Self.parse(value) ?? Self.parse(action.defaultBinding)
    }

    func label(for action: WorkspaceShortcut) -> String? {
        let value = binding(for: action)
        if Self.chord(value) != nil {
            return Self.strokes(value).map(Self.strokeLabel).joined(separator: " ")
        }
        guard shortcut(for: action) != nil else { return nil }
        return Self.strokeLabel(Self.parse(value) == nil ? action.defaultBinding : value.lowercased())
    }

    func title(_ title: String, for action: WorkspaceShortcut) -> String {
        label(for: action).map { "\(title) (\($0))" } ?? title
    }

    private static func strokeLabel(_ value: String) -> String {
        let parts = value.split(separator: "+")
        let modifiers = [("ctrl", "⌃"), ("option", "⌥"), ("shift", "⇧"), ("cmd", "⌘")]
        let names: [Substring: String] = ["return": "↩", "left": "←", "right": "→", "up": "↑", "down": "↓"]
        let key = parts.last.map { names[$0] ?? $0.uppercased() } ?? ""
        return modifiers.filter { parts.contains(Substring($0.0)) }.map(\.1).joined() + key
    }

    private static func strokes(_ value: String) -> [String] {
        value.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    struct Chord: Equatable {
        let prefix: KeyboardShortcut
        let suffix: KeyboardShortcut
    }

    static func chord(_ value: String) -> Chord? {
        let parts = strokes(value)
        guard parts.count == 2, let first = parse(parts[0]), let second = parse(parts[1], requiresModifier: false) else { return nil }
        return Chord(prefix: first, suffix: second)
    }

    static func stroke(for event: NSEvent) -> KeyboardShortcut? {
        guard let characters = event.charactersIgnoringModifiers?.lowercased(), let character = characters.first,
              characters.count == 1 else { return nil }
        var modifiers: EventModifiers = []
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        let key: KeyEquivalent
        switch event.keyCode {
        case 36, 76: key = .return
        case 123: key = .leftArrow
        case 124: key = .rightArrow
        case 125: key = .downArrow
        case 126: key = .upArrow
        default: key = KeyEquivalent(character)
        }
        return KeyboardShortcut(key, modifiers: modifiers)
    }

    static func parse(_ value: String, requiresModifier: Bool = true) -> KeyboardShortcut? {
        let parts = value.lowercased().split(separator: "+", omittingEmptySubsequences: false)
        guard let last = parts.last, !last.isEmpty else { return nil }
        let keys: [Substring: KeyEquivalent] = ["return": .return, "left": .leftArrow, "right": .rightArrow,
                                               "up": .upArrow, "down": .downArrow]
        let key: KeyEquivalent
        if let named = keys[last] { key = named }
        else if last.utf8.count == 1, let character = last.first, !character.isWhitespace {
            key = KeyEquivalent(character)
        } else { return nil }
        var modifiers: EventModifiers = []
        let names: [Substring: EventModifiers] = ["cmd": .command, "shift": .shift,
                                                  "option": .option, "ctrl": .control]
        for prefix in parts.dropLast() {
            guard let flag = names[prefix], !modifiers.contains(flag) else { return nil }
            modifiers.insert(flag)
        }
        guard !requiresModifier || !modifiers.intersection([.command, .control, .option]).isEmpty else { return nil }
        return KeyboardShortcut(key, modifiers: modifiers)
    }
}

struct ShortcutSettingsView: View {
    @AppStorage(WorkspaceShortcuts.defaultsKey) private var stored = ""
    @ViewState private var action = WorkspaceShortcut.newWindow
    @ViewState private var binding = ""
    @ViewState private var error: String?

    var body: some View {
        let shortcuts = WorkspaceShortcuts(stored)
        Form {
            Picker("Action", selection: $action) {
                ForEach(WorkspaceShortcut.allCases) { Text($0.title).tag($0) }
            }
            TextField("Shortcut", text: $binding, prompt: Text(action.defaultBinding))
                .onSubmit(save)
            Text("Use cmd, option, shift and ctrl. Enter a chord such as ctrl+b, d or use none to disable the shortcut.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Button("Restore Default") {
                    var update = shortcuts
                    update.overrides.removeValue(forKey: action.rawValue)
                    stored = update.json
                    load()
                }
                Spacer()
                Button("Save Shortcut", action: save)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .onAppear(perform: load)
        .onChange(of: action) { _, _ in load() }
    }

    private func load() {
        binding = WorkspaceShortcuts(stored).binding(for: action)
        error = nil
    }

    private func save() {
        let value = binding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let candidate = WorkspaceShortcuts.parse(value)
        let chord = WorkspaceShortcuts.chord(value)
        guard value == "none" || candidate != nil || chord != nil else {
            error = "Enter a shortcut such as cmd+shift+n or ctrl+b, d."
            return
        }
        var update = WorkspaceShortcuts(stored)
        let conflicts = WorkspaceShortcut.allCases.filter { $0 != action }.contains { other in
            let existing = WorkspaceShortcuts.chord(update.binding(for: other))
            let single = update.shortcut(for: other)
            if let candidate { return single == candidate || existing?.prefix == candidate }
            if let chord { return existing == chord || single == chord.prefix }
            return false
        }
        if conflicts {
            error = "Another action uses that shortcut."
            return
        }
        update.overrides[action.rawValue] = value
        stored = update.json
        load()
    }
}
