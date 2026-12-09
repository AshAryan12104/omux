import Foundation

public struct AccountDevice: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

public struct AccountDevices: Sendable {
    public let project: SupabaseProject
    private let api: SupabaseAuthAPI

    public init(project: SupabaseProject, fetch: SupabaseAuthAPI.Fetch? = nil) {
        self.project = project
        api = SupabaseAuthAPI(project: project, fetch: fetch)
    }

    public func list(token: String) async throws -> [AccountDevice] {
        let threshold = Date().addingTimeInterval(-90).formatted(.iso8601)
        let data = try await api.request(endpoint([
            .init(name: "select", value: "id,name"),
            .init(name: "seen_at", value: "gt.\(threshold)"),
            .init(name: "order", value: "seen_at.desc"),
            .init(name: "limit", value: "50")
        ]), token: token)
        return try JSONDecoder().decode([AccountDevice].self, from: data)
    }

    public func publish(_ device: AccountDevice, session: SupabaseAccountSession) async throws {
        let destination = endpoint([.init(name: "on_conflict", value: "owner_id,id")])
        var registration = Registration(id: device.id, ownerID: session.identity.id, name: device.name)
        let preference = "resolution=merge-duplicates,return=minimal"
        do {
            _ = try await api.request(destination, method: "POST", token: session.accessToken,
                                      body: JSONEncoder().encode(registration), preference: preference,
                                      detectLegacyDirectory: true)
        } catch DeviceDirectoryError.legacyPresenceSchema {
            // Older schemas require a nonempty array. This marker is deliberately not a pairing URL.
            registration.pairingLinks = ["presence-only"]
            _ = try await api.request(destination, method: "POST", token: session.accessToken,
                                      body: JSONEncoder().encode(registration), preference: preference)
        }
    }

    public func publishAttention(_ terminal: TerminalSessionInfo, deviceID: UUID, token: String) async throws {
        guard terminal.isRunning, let event = terminal.attentionID, let activity = terminal.activity,
              [.blocked, .done, .error].contains(activity) else { return }
        var body = [
            "action": "send", "device": deviceID.uuidString, "terminal": terminal.id.uuidString,
            "event": event.uuidString, "status": activity.rawValue
        ]
        if let action = terminal.codexAction, activity == .blocked {
            body["codexAction"] = action.rawValue
        }
        _ = try await api.request(project.url.appending(path: "functions/v1/omux-push"),
                                  method: "POST", token: token, body: JSONEncoder().encode(body))
    }

    public func remove(id: UUID, token: String) async throws {
        _ = try await api.request(endpoint([.init(name: "id", value: "eq.\(id.uuidString)")]),
                                  method: "DELETE", token: token)
    }

    private func endpoint(_ query: [URLQueryItem]) -> URL {
        project.url.appending(path: "rest/v1/omux_account_devices").appending(queryItems: query)
    }

    private struct Registration: Encodable {
        let id: UUID
        let ownerID: UUID
        let name: String
        var pairingLinks: [String]?
        enum CodingKeys: String, CodingKey {
            case id, name
            case ownerID = "owner_id"
            case pairingLinks = "pairing_links"
        }
    }
}
