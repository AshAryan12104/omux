#if os(macOS)
import Darwin
import Foundation
import Network

public struct LocalCommand: Codable, Sendable {
    public enum Operation: String, Codable, Sendable {
        case workspaces, terminals, open, select, split, screen, input, notify, status, agentHook, events, browser, sidebar, ping
    }

    public let operation: Operation
    public let value: String?
    public let id: UUID?
    public let bytes: Data?
    public let agentEvent: AgentHookEvent?
    public let browser: LocalBrowserCommand?
    public let sidebar: LocalSidebarCommand?

    public init(_ operation: Operation, value: String? = nil, id: UUID? = nil, bytes: Data? = nil,
                agentEvent: AgentHookEvent? = nil, browser: LocalBrowserCommand? = nil, sidebar: LocalSidebarCommand? = nil) {
        self.operation = operation
        self.value = value
        self.id = id
        self.bytes = bytes
        self.agentEvent = agentEvent
        self.browser = browser
        self.sidebar = sidebar
    }
}

public struct LocalWorkspaceInfo: Codable, Sendable {
    public let id: UUID
    public let title: String
    public let folder: String
    public let panes: Int
    public let windowID: UUID?
    public let selected: Bool

    public init(id: UUID, title: String, folder: String, panes: Int, windowID: UUID? = nil, selected: Bool) {
        self.id = id
        self.title = title
        self.folder = folder
        self.panes = panes
        self.windowID = windowID
        self.selected = selected
    }
}

public struct LocalCommandReply: Codable, Sendable {
    public let workspaces: [LocalWorkspaceInfo]?
    public let terminals: [TerminalSessionInfo]?
    public let screen: TerminalSnapshot?
    public let event: TerminalEvent?
    public let browserTabs: [LocalBrowserTab]?
    public let page: LocalPageInspection?
    public let sidebar: LocalSidebarState?
    public let pong: Bool?
    public let error: String?

    public init(workspaces: [LocalWorkspaceInfo]? = nil, terminals: [TerminalSessionInfo]? = nil,
                screen: TerminalSnapshot? = nil, event: TerminalEvent? = nil, error: String? = nil,
                browserTabs: [LocalBrowserTab]? = nil, page: LocalPageInspection? = nil,
                sidebar: LocalSidebarState? = nil, pong: Bool? = nil) {
        self.workspaces = workspaces
        self.terminals = terminals
        self.screen = screen
        self.event = event
        self.error = error
        self.browserTabs = browserTabs
        self.page = page
        self.sidebar = sidebar
        self.pong = pong
    }
}

public enum LocalControlError: LocalizedError {
    case unavailable
    case unsafeDirectory
    case busy
    case timeout

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Open the updated Omux app and try again."
        case .unsafeDirectory: "The local control directory could not be secured."
        case .busy: "Another Omux process owns the local control socket."
        case .timeout: "Omux did not respond to the local command."
        }
    }
}

@MainActor
public final class LocalControlHost {
    public static let defaultDirectory = FileManager.default.temporaryDirectory.appending(path: "omux-control", directoryHint: .isDirectory)
    private let directory: URL
    private let handle: (LocalCommand) async -> LocalCommandReply
    private let events: (() -> AsyncStream<TerminalEvent>)?
    private var listener: NWListener?
    private var peers: [UUID: RemotePeer] = [:]
    private var subscriptions: [UUID: Task<Void, Never>] = [:]
    private var requests: [UUID: Task<Void, Never>] = [:]
    private var lock: Int32 = -1
    public private(set) var isReady = false
    public private(set) var failure: (any Error)?

    public init(directory: URL = LocalControlHost.defaultDirectory, events: (() -> AsyncStream<TerminalEvent>)? = nil,
                handle: @escaping (LocalCommand) async -> LocalCommandReply) {
        self.directory = directory
        self.events = events
        self.handle = handle
    }

    public func start() throws {
        guard listener == nil else { return }
        failure = nil
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == getuid(), info.st_mode & 0o077 == 0 else { throw LocalControlError.unsafeDirectory }
        let lockPath = directory.appending(path: "lock").path
        lock = open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw LocalControlError.unsafeDirectory }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            close(lock)
            lock = -1
            throw LocalControlError.busy
        }
        do {
            let socket = directory.appending(path: "control.sock").path
            guard socket.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
                throw LocalControlError.unsafeDirectory
            }
            if lstat(socket, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid(),
                      unlink(socket) == 0 else { throw LocalControlError.unsafeDirectory }
            }
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .unix(path: socket)
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolated {
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready: self.isReady = true
                    case .failed(let error), .waiting(let error):
                        self.failure = error
                        self.stop()
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    if let self { self.accept(connection) }
                    else { connection.cancel() }
                }
            }
            listener.start(queue: .main)
        } catch {
            stop()
            throw error
        }
    }

    public func stop() {
        let closing = listener
        let closingLock = lock
        listener = nil
        lock = -1
        isReady = false
        closing?.newConnectionHandler = nil
        let active = Array(peers.values)
        peers.removeAll()
        for peer in active { peer.close() }
        if let closing {
            closing.stateUpdateHandler = { state in
                if case .cancelled = state { close(closingLock) }
            }
            closing.cancel()
        } else if closingLock >= 0 { close(closingLock) }
    }

    private func accept(_ connection: NWConnection) {
        guard isReady, peers.count < 8 else { connection.cancel(); return }
        let id = UUID()
        let peer = RemotePeer(connection, requiresTLS: false)
        peers[id] = peer
        peer.onFrame = { [weak self, weak peer] frame in
            guard let self, let peer else { return }
            do {
                let command = try JSONDecoder().decode(LocalCommand.self, from: frame)
                if command.operation == .events, let events = self.events {
                    guard self.subscriptions[id] == nil else { return }
                    self.subscriptions[id] = Task { [weak peer] in
                        for await event in events() where event.kind != .output {
                            guard let peer, !Task.isCancelled else { return }
                            do { try peer.send(LocalCommandReply(event: event)) }
                            catch { peer.close(error); return }
                        }
                    }
                } else {
                    guard self.requests[id] == nil, self.subscriptions[id] == nil else {
                        peer.close(RemoteSessionError.invalidMessage)
                        return
                    }
                    self.requests[id] = Task { [weak self, weak peer] in
                        guard let self else { return }
                        defer { self.requests.removeValue(forKey: id) }
                        let reply = await self.handle(command)
                        if !Task.isCancelled {
                            do { try peer?.send(reply) }
                            catch { peer?.close(error) }
                        }
                    }
                }
            } catch {
                peer.close(error)
            }
        }
        peer.onClose = { [weak self] _ in
            self?.subscriptions.removeValue(forKey: id)?.cancel()
            self?.requests.removeValue(forKey: id)?.cancel()
            self?.peers.removeValue(forKey: id)
        }
        peer.start()
    }

    public static func request(_ command: LocalCommand, directory: URL = defaultDirectory) async throws -> LocalCommandReply {
        let endpoint = NWEndpoint.unix(path: directory.appending(path: "control.sock").path)
        let connection = NWConnection(to: endpoint, using: .tcp)
        let peer = RemotePeer(connection, requiresTLS: false)
        let timeout = Task { [weak peer] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            peer?.close(LocalControlError.timeout)
        }
        defer { timeout.cancel(); peer.close() }
        return try await withCheckedThrowingContinuation { continuation in
            peer.onReady = { [weak peer] in
                do { try peer?.send(command) }
                catch { peer?.close(error) }
            }
            peer.onFrame = { [weak peer] frame in
                do {
                    let reply = try JSONDecoder().decode(LocalCommandReply.self, from: frame)
                    peer?.onClose = nil
                    peer?.close()
                    continuation.resume(returning: reply)
                } catch { peer?.close(error) }
            }
            peer.onClose = { failure in
                continuation.resume(throwing: failure is NWError ? LocalControlError.unavailable : failure)
            }
            peer.start()
        }
    }

    public static func eventStream(directory: URL = defaultDirectory) -> AsyncThrowingStream<TerminalEvent, any Error> {
        let endpoint = NWEndpoint.unix(path: directory.appending(path: "control.sock").path)
        let peer = RemotePeer(NWConnection(to: endpoint, using: .tcp), requiresTLS: false)
        return AsyncThrowingStream(bufferingPolicy: .bufferingNewest(128)) { continuation in
            peer.onReady = { [weak peer] in
                do { try peer?.send(LocalCommand(.events)) }
                catch { peer?.close(error) }
            }
            peer.onFrame = { [weak peer] frame in
                do {
                    let reply = try JSONDecoder().decode(LocalCommandReply.self, from: frame)
                    guard let event = reply.event else {
                        throw RemoteSessionError.rejected(reply.error ?? "Omux did not return a terminal event.")
                    }
                    continuation.yield(event)
                } catch { peer?.close(error) }
            }
            peer.onClose = { failure in
                continuation.finish(throwing: failure is NWError ? LocalControlError.unavailable : failure)
            }
            continuation.onTermination = { [peer] _ in Task { @MainActor in peer.close() } }
            peer.start()
        }
    }
}
#endif
