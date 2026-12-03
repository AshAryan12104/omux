import Foundation
import Network

@MainActor
public final class RemoteTerminalClient {
    private var peer: RemotePeer?
    private var ready: CheckedContinuation<Void, any Error>?
    private var pending: [UUID: CheckedContinuation<RemoteReply, any Error>] = [:]
    private var timeouts: [UUID: Task<Void, Never>] = [:]
    private var connected = false
    public var onDisconnect: ((any Error) -> Void)?

    public init() {}

    public func connect(to pairing: SessionPairing) async throws {
        disconnect()
        guard let port = NWEndpoint.Port(rawValue: pairing.port) else { throw RemoteSessionError.invalidPairing }
        let link = NWConnection(host: NWEndpoint.Host(pairing.host), port: port, using: RemoteTLS.parameters(key: pairing.key))
        let peer = RemotePeer(link)
        self.peer = peer
        peer.onReady = { [weak self] in
            guard let self else { return }
            self.connected = true
            self.ready?.resume()
            self.ready = nil
        }
        peer.onClose = { [weak self] failure in
            guard let self else { return }
            let wasConnected = self.connected
            self.connected = false
            self.peer = nil
            self.ready?.resume(throwing: failure)
            self.ready = nil
            for timeout in self.timeouts.values { timeout.cancel() }
            self.timeouts.removeAll()
            for request in self.pending.values { request.resume(throwing: failure) }
            self.pending.removeAll()
            if wasConnected { self.onDisconnect?(failure) }
        }
        peer.onFrame = { [weak self] data in
            guard let self else { return }
            do {
                let reply = try JSONDecoder().decode(RemoteReply.self, from: data)
                let request = self.pending.removeValue(forKey: reply.id)
                self.timeouts.removeValue(forKey: reply.id)?.cancel()
                request?.resume(returning: reply)
            } catch {
                self.peer?.close(RemoteSessionError.invalidMessage)
            }
        }
        try await withCheckedThrowingContinuation { continuation in
            ready = continuation
            peer.start()
        }
    }

    public func disconnect() {
        connected = false
        peer?.close()
    }

    public func sessions() async throws -> [TerminalSessionInfo] {
        let reply = try await request(.list)
        guard let sessions = reply.sessions else { throw RemoteSessionError.invalidMessage }
        return sessions
    }

    public func screen(for id: UUID, includeAppearance: Bool = false) async throws -> TerminalSnapshot {
        let reply = try await request(.screen, sessionID: id, includeAppearance: includeAppearance ? true : nil)
        guard let screen = reply.screen else { throw RemoteSessionError.invalidMessage }
        return screen
    }

    public func send(_ bytes: Data, to id: UUID) async throws {
        _ = try await request(.input, sessionID: id, bytes: bytes)
    }

    public func reply(_ bytes: Data, to id: UUID, attention: UUID, replyID: UUID) async throws {
        let response = try await request(.reply, sessionID: id, bytes: bytes, attentionID: attention, replyID: replyID)
        guard response.accepted == true else { throw RemoteSessionError.invalidMessage }
    }

    public func acceptedReply(to id: UUID, attention: UUID, replyID: UUID) async throws -> Bool {
        let response = try await request(.receipt, sessionID: id, attentionID: attention, replyID: replyID)
        guard let accepted = response.accepted else { throw RemoteSessionError.invalidMessage }
        return accepted
    }

    func request(_ operation: RemoteRequest.Operation, sessionID: UUID? = nil, bytes: Data? = nil,
                 attentionID: UUID? = nil, replyID: UUID? = nil,
                 includeAppearance: Bool? = nil, attachmentName: String? = nil,
                 previewPort: UInt16? = nil) async throws -> RemoteReply {
        guard connected, let peer, pending.count < 8 else { throw RemoteSessionError.disconnected }
        let id = UUID()
        let request = RemoteRequest(id: id, operation: operation, sessionID: sessionID, bytes: bytes,
                                    attentionID: attentionID, replyID: replyID, includeAppearance: includeAppearance,
                                    attachmentName: attachmentName, previewPort: previewPort)
        let reply = try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            timeouts[id] = Task { [weak self, weak peer] in
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled, self?.pending[id] != nil { peer?.close(RemoteSessionError.timeout) }
            }
            do { try peer.send(request) }
            catch {
                timeouts.removeValue(forKey: id)?.cancel()
                pending.removeValue(forKey: id)?.resume(throwing: error)
            }
        }
        if let error = reply.error { throw RemoteSessionError.rejected(error) }
        return reply
    }
}
