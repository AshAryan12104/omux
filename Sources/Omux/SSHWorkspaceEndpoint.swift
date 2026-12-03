import CryptoKit
import Darwin
import Foundation

nonisolated struct SSHWorkspaceEndpoint: Equatable, Sendable {
    let destination: String
    let port: Int?

    func socket() throws -> String {
        let base = FileManager.default.temporaryDirectory.appending(path: "omxs", directoryHint: .isDirectory)
        if mkdir(base.path, 0o700) != 0, errno != EEXIST { throw SSHWorkspaceError.controlDirectory }
        var info = stat()
        guard lstat(base.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == getuid(), info.st_mode & 0o077 == 0 else { throw SSHWorkspaceError.controlDirectory }
        let bytes = SHA256.hash(data: Data("\(destination)\n\(port.map(String.init) ?? "-")".utf8))
        let name = bytes.prefix(9).map { String(format: "%02x", $0) }.joined()
        let path = base.appending(path: name).path
        guard path.utf8.count + 17 < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
            throw SSHWorkspaceError.controlDirectory
        }
        return path.replacingOccurrences(of: "%", with: "%%")
    }

    func terminalArguments(extra: [String] = [], remote: [String] = []) -> [String] {
        let base = ["-o", "ServerAliveInterval=30", "-o", "ServerAliveCountMax=3"]
        let multiplex = (try? socket()).map {
            ["-S", $0, "-o", "ControlMaster=auto", "-o", "ControlPersist=60s"]
        } ?? []
        return base + multiplex + extra + endpointArguments + remote
    }

    func subsystemArguments() throws -> [String] {
        try multiplexedArguments(options: ["-s"], command: ["sftp"])
    }

    func multiplexedArguments(options: [String] = [], command: [String]) throws -> [String] {
        try ["-S", socket(), "-T", "-o", "BatchMode=yes", "-o", "ControlMaster=no",
             "-o", "ClearAllForwardings=yes", "-o", "ProxyCommand=/usr/bin/false"] + options + endpointArguments + command
    }

    func forwardArguments(_ forward: SSHPortForward, cancel: Bool) throws -> [String] {
        try ["-F", "/dev/null", "-S", socket(), "-O", cancel ? "cancel" : "forward", "-o", "ExitOnForwardFailure=yes",
             "-L", "127.0.0.1:\(forward.local):127.0.0.1:\(forward.remote)"] + endpointArguments
    }

    private var endpointArguments: [String] {
        (port.map { ["-p", String($0)] } ?? []) + ["--", destination]
    }
}

nonisolated struct SSHPortForward: Identifiable, Equatable, Sendable {
    let local: UInt16
    let remote: UInt16
    var id: UInt16 { local }
}

nonisolated enum SSHWorkspaceError: LocalizedError {
    case controlDirectory, disconnected, protocolError, status(UInt32), tooLarge, unsupportedFile
    case changedOnDisk, unsupportedAtomicSave, forwardFailed(String), timeout

    var errorDescription: String? {
        switch self {
        case .controlDirectory: "Omux couldn’t create its private SSH control socket."
        case .disconnected: "Connect and sign in in the SSH terminal, then try again."
        case .protocolError: "The server returned an invalid SFTP response."
        case .status(let code): "The server rejected the SFTP request (status \(code))."
        case .tooLarge: "The remote item exceeds the supported size."
        case .unsupportedFile: "The editor supports regular UTF-8 files up to 2 MB."
        case .changedOnDisk: "The remote file changed since you opened it. Copy your edits and reopen the file."
        case .unsupportedAtomicSave: "This server can’t safely replace a file through SFTP."
        case .forwardFailed(let detail):
            detail.isEmpty ? "SSH couldn’t change the tunnel. Check the connection and local port." : detail
        case .timeout: "The SSH operation timed out."
        }
    }
}
