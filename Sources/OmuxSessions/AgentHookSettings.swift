#if os(macOS)
import Foundation

public enum AgentHookSettings {
    public enum Failure: LocalizedError {
        case unsupported, malformed, changed

        public var errorDescription: String? {
            switch self {
            case .unsupported: "Lifecycle hooks are available for Codex and Claude Code."
            case .malformed: "Choose a regular, writable JSON settings file with valid hook settings."
            case .changed: "The settings file changed. Rerun the command to merge the current settings."
            }
        }
    }

    public static func merge(_ data: Data, provider: AgentProvider) throws -> Data? {
        guard provider.supportsLifecycleHooks else { throw Failure.unsupported }
        guard data.count <= 1_048_576,
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.malformed }
        if root["hooks"] != nil && !(root["hooks"] is [String: Any]) { throw Failure.malformed }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let command = "if [ -n \"$OMUX_CTL\" ] && [ -n \"$OMUX_TERMINAL_ID\" ]; then \"$OMUX_CTL\" hook \(provider.rawValue); else cat >/dev/null; fi"
        var changed = false
        for name in ["SessionStart", "UserPromptSubmit", "PermissionRequest", "Stop", "SessionEnd"] {
            if hooks[name] != nil && !(hooks[name] is [[String: Any]]) { throw Failure.malformed }
            var handlers = hooks[name] as? [[String: Any]] ?? []
            let ownHandler = handlers.contains { handler in
                let commands = handler["hooks"] as? [[String: Any]] ?? []
                return commands.contains { $0["command"] as? String == command }
            }
            if !ownHandler {
                handlers.append(["hooks": [["type": "command", "command": command]]])
                hooks[name] = handlers
                changed = true
            }
        }
        guard changed else { return nil }
        root["hooks"] = hooks
        var encoded = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        encoded.append(10)
        return encoded
    }

    public static func install(_ provider: AgentProvider, at file: URL) throws -> Bool {
        let manager = FileManager.default
        guard file.isFileURL, file.pathExtension.lowercased() == "json" else { throw Failure.malformed }
        let exists = manager.fileExists(atPath: file.path)
        let original: Data
        if exists {
            let properties = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard properties.isRegularFile == true, properties.isSymbolicLink != true,
                  let size = properties.fileSize, size <= 1_048_576 else { throw Failure.malformed }
            original = try Data(contentsOf: file)
        } else {
            original = Data("{}".utf8)
        }
        guard let update = try merge(original, provider: provider) else { return false }
        if exists {
            guard try Data(contentsOf: file) == original else { throw Failure.changed }
            try update.write(to: file, options: .atomic)
        } else {
            guard !manager.fileExists(atPath: file.path) else { throw Failure.changed }
            try update.write(to: file, options: .withoutOverwriting)
        }
        return true
    }
}
#endif
