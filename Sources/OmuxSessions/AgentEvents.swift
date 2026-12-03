import Foundation

public enum AgentProvider: String, CaseIterable, Codable, Sendable {
    case codex, claude, opencode, pi, amp

    public var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .opencode: "OpenCode"
        case .pi: "Pi"
        case .amp: "Amp"
        }
    }

    public func accepts(sessionID: String) -> Bool {
        switch self {
        case .codex, .claude, .pi: UUID(uuidString: sessionID) != nil
        case .amp: sessionID.hasPrefix("T-") && UUID(uuidString: String(sessionID.dropFirst(2))) != nil
        case .opencode:
            sessionID.hasPrefix("ses_") && sessionID.count <= 128
                && sessionID.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 }
        }
    }

    public var supportsLifecycleHooks: Bool { self == .codex || self == .claude }
}

public struct AgentHookEvent: Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case sessionStart = "SessionStart"
        case prompt = "UserPromptSubmit"
        case permission = "PermissionRequest"
        case stop = "Stop"
        case sessionEnd = "SessionEnd"

        public var activity: TerminalActivity {
            switch self {
            case .sessionStart, .sessionEnd: .idle
            case .prompt: .working
            case .permission: .blocked
            case .stop: .done
            }
        }
    }

    public let provider: AgentProvider
    public let kind: Kind
    public let sessionID: String
    public let directory: String?

    public init(provider: AgentProvider, kind: Kind, sessionID: String, directory: String?) {
        self.provider = provider
        self.kind = kind
        self.sessionID = sessionID
        self.directory = directory
    }

    public static func decode(kindProvider provider: AgentProvider, payload: Data) throws -> AgentHookEvent? {
        struct Input: Decodable {
            let hook_event_name: String?
            let session_id: String?
            let cwd: String?
        }
        let input = try JSONDecoder().decode(Input.self, from: payload)
        guard let name = input.hook_event_name, let kind = Kind(rawValue: name),
              let session = input.session_id, provider.accepts(sessionID: session) else { return nil }
        return AgentHookEvent(provider: provider, kind: kind, sessionID: session, directory: input.cwd)
    }
}
