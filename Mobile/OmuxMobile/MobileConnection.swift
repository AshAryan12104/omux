import Foundation
import Observation
import OmuxSessions
import Security

@MainActor @Observable
final class MobileConnection {
    enum State {
        case disconnected, connecting, connected
    }

    var pairingLink: String
    private(set) var state: State = .disconnected
    private(set) var terminals: [TerminalSessionInfo] = []
    private(set) var screen: TerminalSnapshot?
    private(set) var sending = false
    private(set) var connectionError: String?
    private(set) var inputError: String?
    private(set) var remembersMac: Bool
    private(set) var retriesAccountConnection = false

    @ObservationIgnored private let client = RemoteTerminalClient()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var selected: UUID?
    @ObservationIgnored private var inputRequest: UUID?

    init() {
        let saved = PairingKeychain.load()
        pairingLink = saved ?? ""
        remembersMac = saved != nil
        client.onDisconnect = { [weak self] error in
            if self?.state == .connected { self?.reset(error: error.localizedDescription) }
        }
    }

    func connect() {
        connect(links: [pairingLink], remember: true)
    }

    func connect(to device: AccountDevice) {
        connect(links: device.pairingLinks, remember: false)
    }

    private func connect(links: [String], remember: Bool) {
        guard state == .disconnected else { return }
        let pairings = links.prefix(8).compactMap { try? SessionPairing(link: $0) }
        guard !pairings.isEmpty else {
            connectionError = RemoteSessionError.invalidPairing.localizedDescription
            return
        }
        state = .connecting
        retriesAccountConnection = !remember
        connectionError = nil
        let attempt = generation
        refreshTask = Task { [weak self, client] in
            var lastError: any Error = RemoteSessionError.disconnected
            for pairing in pairings {
                guard self?.generation == attempt, !Task.isCancelled else { return }
                do {
                    try await client.connect(to: pairing)
                    try await self?.refresh(on: attempt)
                    guard self?.generation == attempt, !Task.isCancelled else { return }
                    if remember, PairingKeychain.save(pairing.link) { self?.remembersMac = true }
                    while !Task.isCancelled, let self, self.generation == attempt {
                        try await Task.sleep(for: .milliseconds(750))
                        try await self.refresh(on: attempt)
                    }
                    return
                } catch {
                    lastError = error
                    if self?.state == .connected { break }
                    client.disconnect()
                }
            }
            guard let self, self.generation == attempt, !Task.isCancelled else { return }
            self.reset(error: remember ? lastError.localizedDescription : "Can’t reach this Mac. Check that it’s awake and connected to Tailscale or the same Wi-Fi.")
        }
    }

    func disconnect() {
        retriesAccountConnection = false
        reset(error: nil)
    }

    func forgetMac() {
        if PairingKeychain.remove() {
            pairingLink = ""
            remembersMac = false
            connectionError = nil
        } else {
            connectionError = "The saved pairing could not be removed."
        }
    }

    func select(_ id: UUID?) {
        guard selected != id else { return }
        selected = id
        screen = nil
        inputError = nil
    }

    func send(_ bytes: Data, to id: UUID) async -> Bool {
        guard state == .connected, !sending,
              terminals.contains(where: { $0.id == id && $0.isRunning }) else { return false }

        let request = UUID()
        inputRequest = request
        sending = true
        inputError = nil
        defer {
            if inputRequest == request {
                sending = false
                inputRequest = nil
            }
        }
        do {
            try await client.send(bytes, to: id)
            return true
        } catch {
            if inputRequest == request, selected == id {
                inputError = "Delivery could not be confirmed. Check the terminal before retrying."
            }
            return false
        }
    }

    private func refresh(on attempt: UUID) async throws {
        let sessions = try await client.sessions()
        guard generation == attempt else { return }
        terminals = sessions
        state = .connected
        guard let id = selected, sessions.contains(where: { $0.id == id }) else {
            screen = nil
            return
        }
        // A pane can close on the Mac between listing sessions and requesting its screen.
        let snapshot = try? await client.screen(for: id)
        if generation == attempt, selected == id, let snapshot {
            screen = snapshot
        }
    }

    private func reset(error: String?) {
        generation = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        client.disconnect()
        select(nil)
        terminals = []
        sending = false
        inputRequest = nil
        state = .disconnected
        connectionError = error
    }
}

private enum PairingKeychain {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.omux.mobile",
            kSecAttrAccount as String: "paired-mac"
        ]
    }

    static func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ link: String) -> Bool {
        let data = Data(link.utf8)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }

        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func remove() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
