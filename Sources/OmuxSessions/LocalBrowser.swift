#if os(macOS)
import Foundation

public struct LocalBrowserCommand: Codable, Sendable {
    public enum Action: String, Codable, Sendable {
        case list, open, navigate, back, forward, reload, inspect, click, fill
    }

    public let action: Action
    public let tab: UUID?
    public let value: String?
    public let text: String?

    public init(_ action: Action, tab: UUID? = nil, value: String? = nil, text: String? = nil) {
        self.action = action
        self.tab = tab
        self.value = value
        self.text = text
    }
}

public struct LocalBrowserTab: Codable, Sendable {
    public let id: UUID
    public let workspaceID: UUID
    public let title: String
    public let url: URL?

    public init(id: UUID, workspaceID: UUID, title: String, url: URL?) {
        self.id = id
        self.workspaceID = workspaceID
        self.title = title
        self.url = url
    }
}

public struct LocalPageInspection: Codable, Sendable {
    public let count: Int
    public let tag: String?
    public let role: String?
    public let text: String?
    public let html: String?

    public init(count: Int, tag: String?, role: String?, text: String?, html: String?) {
        self.count = count
        self.tag = tag
        self.role = role
        self.text = text
        self.html = html
    }
}
#endif
