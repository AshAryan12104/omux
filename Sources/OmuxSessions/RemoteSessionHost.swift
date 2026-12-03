import Foundation
import Network
import Observation

@MainActor
@Observable
public final class RemoteSessionHost {
    public private(set) var port: UInt16?
    public private(set) var starting = false
    public private(set) var clientCount = 0
    public private(set) var error: String?

    @ObservationIgnored private let hub: SessionHub
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var key: Data?
    @ObservationIgnored private var peers: [UUID: RemotePeer] = [:]
    @ObservationIgnored private var connected: Set<UUID> = []
    @ObservationIgnored private var uploads: [UUID: RemoteAttachment] = [:]

    public init(hub: SessionHub) {
        self.hub = hub
    }

    public func start() {
        guard listener == nil else { return }
        error = nil
        let key = SessionPairing.newKey()
        do {
            let listener = try NWListener(using: RemoteTLS.parameters(key: key))
            self.listener = listener
            self.key = key
            starting = true
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolated {
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        self.port = listener.port?.rawValue
                        self.starting = false
                    case .failed(let failure), .waiting(let failure):
                        self.stop()
                        self.error = "Couldn’t start mobile access. \(failure.localizedDescription)"
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                MainActor.assumeIsolated {
                    guard let self, let listener, self.listener === listener else {
                        connection.cancel()
                        return
                    }
                    self.accept(connection)
                }
            }
            listener.start(queue: .main)
        } catch {
            self.error = "Couldn’t start mobile access. \(error.localizedDescription)"
        }
    }

    public func stop() {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        let active = Array(peers.values)
        peers.removeAll()
        connected.removeAll()
        for upload in uploads.values { upload.discard() }
        uploads.removeAll()
        for peer in active { peer.close() }
        key = nil
        port = nil
        clientCount = 0
        starting = false
    }

    public func pairing(for host: String) -> SessionPairing? {
        guard let port, let key else { return nil }
        return try? SessionPairing(host: host, port: port, key: key)
    }

    private func accept(_ connection: NWConnection) {
        guard peers.count < 8 else { connection.cancel(); return }
        let id = UUID()
        let peer = RemotePeer(connection)
        peers[id] = peer
        peer.onReady = { [weak self] in
            guard let self else { return }
            self.connected.insert(id)
            self.clientCount = self.connected.count
        }
        peer.onClose = { [weak self] _ in
            guard let self else { return }
            self.peers.removeValue(forKey: id)
            self.uploads.removeValue(forKey: id)?.discard()
            self.connected.remove(id)
            self.clientCount = self.connected.count
        }
        peer.onFrame = { [weak self, weak peer] frame in
            guard let self, let peer else { return }
            do {
                let request = try JSONDecoder().decode(RemoteRequest.self, from: frame)
                try peer.send(self.reply(to: request, peerID: id))
            } catch {
                peer.close(RemoteSessionError.invalidMessage)
            }
        }
        peer.start()
    }

    private func reply(to request: RemoteRequest, peerID: UUID) -> RemoteReply {
        var reply = RemoteReply(id: request.id)
        switch request.operation {
        case .list:
            reply.sessions = hub.sessions
        case .screen:
            if let id = request.sessionID, let screen = hub.snapshot(for: id, includeAppearance: request.includeAppearance == true) {
                reply.screen = screen
            }
            else { reply.error = "This terminal is no longer available." }
        case .input:
            guard let id = request.sessionID, let bytes = request.bytes, !bytes.isEmpty else {
                reply.error = "No terminal input was sent."
                return reply
            }
            do { try hub.send(bytes, to: id, attention: request.attentionID) }
            catch SessionInputError.staleAttention { reply.error = "This Codex request changed. Review the current terminal." }
            catch SessionInputError.inputTooLarge { reply.error = "This input is too large." }
            catch { reply.error = "This terminal is no longer running." }
        case .attachmentStart, .attachmentChunk, .attachmentFinish, .attachmentCancel:
            do { try handleAttachment(request, peerID: peerID) }
            catch {
                uploads.removeValue(forKey: peerID)?.discard()
                reply.error = (error as? RemoteSessionError)?.errorDescription ?? "The Mac couldn’t save this attachment."
            }
        case .reply, .receipt:
            guard let id = request.sessionID, let attention = request.attentionID, let replyID = request.replyID else {
                reply.error = "This agent request is unavailable."
                return reply
            }
            if request.operation == .receipt {
                reply.accepted = hub.acceptedReply(replyID, to: id, attention: attention)
            } else {
                do {
                    try hub.reply(request.bytes ?? Data(), to: id, attention: attention, request: replyID)
                    reply.accepted = true
                } catch SessionInputError.staleAttention {
                    reply.error = "This prompt changed. Review the current terminal before replying."
                } catch SessionInputError.replyAlreadyAccepted {
                    reply.error = "A reply to this prompt was already accepted."
                } catch SessionInputError.inputTooLarge {
                    reply.error = "Enter a reply of up to 64 KiB."
                } catch {
                    reply.error = "This terminal is no longer running."
                }
            }
        }
        return reply
    }

    private func handleAttachment(_ request: RemoteRequest, peerID: UUID) throws {
        if request.operation == .attachmentCancel {
            uploads.removeValue(forKey: peerID)?.discard()
            return
        }
        guard let id = request.sessionID, hub.acceptsAttachment(to: id) else {
            throw RemoteSessionError.rejected("This terminal can’t receive a file.")
        }
        if request.operation == .attachmentStart {
            guard uploads[peerID] == nil else { throw RemoteSessionError.rejected("An attachment is already being sent.") }
            uploads[peerID] = try RemoteAttachment(sessionID: id, name: request.attachmentName)
            return
        }
        guard let upload = uploads[peerID], upload.sessionID == id else {
            throw RemoteSessionError.rejected("The attachment transfer is no longer available.")
        }
        if request.operation == .attachmentChunk {
            try upload.append(request.bytes)
        } else {
            try upload.finish()
            guard hub.insertAttachment(upload.file, to: id) else {
                throw RemoteSessionError.rejected("The file couldn’t be pasted into this terminal.")
            }
            uploads.removeValue(forKey: peerID)
        }
    }
}
