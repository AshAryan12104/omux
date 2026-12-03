import Foundation
import OmuxSessions
import Observation

@Observable
final class DesktopDeviceSharing {
    private static let preference = "AccountDeviceAccessEnabled"
    private(set) var enabled: Bool
    private(set) var status: String?
    @ObservationIgnored private let id: UUID
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.preference) as? Bool ?? true
        let key = "AccountDeviceID"
        let id = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(id.uuidString, forKey: key)
        self.id = id
    }

    func enable() {
        enabled = true
        defaults.set(true, forKey: Self.preference)
    }

    func disable() {
        enabled = false
        status = "Automatic device access is off."
        defaults.set(false, forKey: Self.preference)
    }

    func run(account: BrowserAccount, host: RemoteSessionHost, sessions: SessionHub) async {
        guard let project = account.project, let owner = account.identity?.id else { return }
        let directory = AccountDevices(project: project)
        var announced: Set<UUID> = []
        while !Task.isCancelled, account.identity?.id == owner {
            if enabled {
                do {
                    let session = try await account.validSession()
                    try Task.checkCancellation()
                    guard enabled, account.identity?.id == owner else { continue }
                    if host.port == nil, !host.starting { host.start() }
                    let links = MobileAccessView.ipv4Addresses().prefix(8).compactMap { host.pairing(for: $0)?.link }
                    if !links.isEmpty {
                        let name = String((Host.current().localizedName ?? "Mac").prefix(120))
                        try await directory.publish(AccountDevice(id: id, name: name.isEmpty ? "Mac" : name,
                                                                  pairingLinks: links),
                                                    session: session)
                        if enabled { status = "Available to devices signed in to your Omnix account." }
                        let active = sessions.sessions.filter { $0.isRunning && $0.attentionID != nil }
                        announced.formIntersection(active.compactMap(\.attentionID))
                        for terminal in active {
                            guard enabled, !Task.isCancelled, account.identity?.id == owner else { break }
                            guard let event = terminal.attentionID, announced.insert(event).inserted else { continue }
                            try? await directory.publishAttention(terminal, deviceID: id, token: session.accessToken)
                        }
                    } else if !host.starting, enabled {
                        status = "Connect this Mac to Wi-Fi, Ethernet, or Tailscale to share it with your account."
                    }
                } catch is CancellationError {
                    return
                } catch {
                    if enabled { status = "Couldn’t update account discovery. QR pairing is available from Mobile Access." }
                }
            }
            try? await Task.sleep(for: host.starting ? .milliseconds(250) : .seconds(10))
        }
    }

    func unpublish(account: BrowserAccount) async {
        guard let project = account.project, let session = try? await account.validSession(), !enabled else { return }
        await unpublish(project: project, session: session)
    }

    func unpublish(project: SupabaseProject, session: SupabaseAccountSession) async {
        try? await AccountDevices(project: project).remove(id: id, token: session.accessToken)
    }
}
