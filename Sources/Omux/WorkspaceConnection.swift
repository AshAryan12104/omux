import Foundation
import OmuxSessions

enum LocalTool {
    nonisolated static func executable(named name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH", default: ""]
            .split(separator: ":").filter { $0.hasPrefix("/") }.map(String.init)
        let directories = path + ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"]
        let candidates = directories.map { URL(fileURLWithPath: $0).appending(path: name).path }
        return candidates.first(where: FileManager.default.isExecutableFile(atPath:))
    }
}

enum WorkspaceConnection: Codable, Equatable {
    case ssh(destination: String, port: Int?)
    case tmux(session: String)
    case remoteTmux(destination: String, port: Int?, session: String)
    case agent(provider: AgentProvider, session: String)

    struct Command {
        let executable: String
        let arguments: [String]
    }

    var title: String {
        switch self {
        case .ssh(let destination, _): "SSH · \(destination)"
        case .tmux(let session): "tmux · \(session)"
        case .remoteTmux(let destination, _, let session): "tmux · \(session) @ \(destination)"
        case .agent(let provider, _): provider.title
        }
    }

    var unavailableMessage: String {
        switch self {
        case .ssh: "Enter an SSH host or an address in user@host form."
        case .tmux: "Install tmux and enter a session name with letters, numbers, hyphens, or underscores."
        case .remoteTmux: "Enter a valid SSH destination and tmux session name. The SSH host must have tmux installed."
        case .agent(let provider, _): "Check that \(provider.title) is installed and the session ID is valid."
        }
    }

    var command: Command? {
        switch self {
        case .ssh:
            return sshEndpoint.map { Command(executable: "/usr/bin/ssh", arguments: $0.terminalArguments()) }
        case .tmux(let session):
            guard Self.validName(session[...]) else { return nil }
            guard let executable = LocalTool.executable(named: "tmux") else { return nil }
            return Command(executable: executable, arguments: ["new-session", "-A", "-s", session])
        case .remoteTmux(_, _, let session):
            guard Self.validName(session[...]), let endpoint = sshEndpoint else { return nil }
            return Command(executable: "/usr/bin/ssh",
                           arguments: endpoint.terminalArguments(extra: ["-t"], remote: ["tmux", "new-session", "-A", "-s", session]))
        case .agent(let provider, let session):
            guard provider.accepts(sessionID: session),
                  let executable = LocalTool.executable(named: provider.rawValue) else { return nil }
            let arguments: [String]
            switch provider {
            case .codex: arguments = ["resume", session]
            case .claude: arguments = ["--resume", session]
            case .opencode, .pi: arguments = ["--session", session]
            case .amp: arguments = ["threads", "continue", session]
            }
            return Command(executable: executable, arguments: arguments)
        }
    }

    var sshEndpoint: SSHWorkspaceEndpoint? {
        let destination: String
        let port: Int?
        switch self {
        case .ssh(let host, let value), .remoteTmux(let host, let value, _):
            destination = host
            port = value
        case .tmux, .agent: return nil
        }
        let parts = destination.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count <= 2, !destination.hasPrefix("-"),
              let host = parts.last, Self.validHost(host),
              parts.count == 1 || Self.validName(parts[0]),
              port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        return SSHWorkspaceEndpoint(destination: destination, port: port)
    }

    var tmuxSessionName: String? {
        switch self {
        case .tmux(let session), .remoteTmux(_, _, let session):
            Self.validName(session[...]) ? session : nil
        case .ssh, .agent:
            nil
        }
    }

    func tmuxControlCommand() throws -> Command? {
        guard let name = tmuxSessionName else { return nil }
        let attach = ["-C", "attach-session", "-t", "=\(name)"]
        if let endpoint = sshEndpoint {
            // OpenSSH joins command arguments for the login shell. zsh expands an unquoted leading "=".
            let remoteAttach = ["tmux", "-C", "attach-session", "-t", "'=\(name)'"]
            return Command(executable: "/usr/bin/ssh", arguments: try endpoint.multiplexedArguments(command: remoteAttach))
        }
        guard case .tmux = self, let executable = LocalTool.executable(named: "tmux") else { return nil }
        return Command(executable: executable, arguments: attach)
    }
    private static func validName(_ name: Substring) -> Bool {
        !name.isEmpty && name.utf8.count <= 128 && !name.hasPrefix("-")
            && name.utf8.allSatisfy { isASCIIAlphanumeric($0) || $0 == 45 || $0 == 95 }
    }

    private static func validHost(_ host: Substring) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 255, !host.hasPrefix("-") else { return false }
        return host.utf8.allSatisfy {
            isASCIIAlphanumeric($0) || [UInt8(ascii: "."), UInt8(ascii: "-"), UInt8(ascii: "_"),
                                        UInt8(ascii: ":"), UInt8(ascii: "%"), UInt8(ascii: "["),
                                        UInt8(ascii: "]")].contains($0)
        }
    }

    private static func isASCIIAlphanumeric(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }
}
