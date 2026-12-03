#if os(macOS)
import Foundation

public struct LocalSidebarCommand: Codable, Sendable {
    public enum Action: String, Codable, Sendable {
        case state, status, clearStatus = "clear-status", progress, clearProgress = "clear-progress"
        case log, clearLog = "clear-log"
    }

    public let action: Action
    public let terminalID: UUID?
    public let key: String?
    public let text: String?
    public let fraction: Double?

    public init(_ action: Action, terminalID: UUID? = nil, key: String? = nil, text: String? = nil, fraction: Double? = nil) {
        self.action = action
        self.terminalID = terminalID
        self.key = key
        self.text = text
        self.fraction = fraction
    }
}

public struct LocalSidebarState: Codable, Sendable {
    public struct Status: Codable, Identifiable, Sendable {
        public let id: String
        public let text: String
    }

    public struct Progress: Codable, Sendable {
        public let fraction: Double
        public let label: String
    }

    public struct Entry: Codable, Identifiable, Sendable {
        public enum Level: String, Codable, Sendable {
            case info, progress, success, warning, error
        }

        public let id: UUID
        public let date: Date
        public let level: Level
        public let text: String
    }

    public private(set) var statuses: [Status] = []
    public private(set) var progress: Progress?
    public private(set) var log: [Entry] = []

    public init() {}

    @discardableResult
    public mutating func apply(_ command: LocalSidebarCommand) -> String? {
        let text = command.text.map {
            String($0.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(240))
                .trimmingCharacters(in: .whitespaces)
        } ?? ""
        switch command.action {
        case .state:
            break
        case .status, .clearStatus:
            guard let key = command.key, !key.isEmpty, key.utf8.count <= 40,
                  key.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                      || (97...122).contains($0) || [45, 46, 95].contains($0) }) else {
                return "Use a status key of up to 40 letters, numbers, dots, hyphens, or underscores."
            }
            if command.action == .status {
                guard !text.isEmpty else { return "Enter status text." }
                statuses.removeAll { $0.id == key }
                statuses.insert(Status(id: key, text: text), at: 0)
                if statuses.count > 12 { statuses.removeLast() }
            } else {
                statuses.removeAll { $0.id == key }
            }
        case .progress:
            guard let fraction = command.fraction, (0...1).contains(fraction) else { return "Enter progress between 0 and 1." }
            progress = Progress(fraction: fraction, label: text)
        case .clearProgress:
            progress = nil
        case .log:
            guard !text.isEmpty, let level = Entry.Level(rawValue: command.key ?? "info") else {
                return "Enter a log message with a valid level."
            }
            log.insert(Entry(id: UUID(), date: .now, level: level, text: text), at: 0)
            if log.count > 100 { log.removeLast() }
        case .clearLog:
            log.removeAll()
        }
        return nil
    }
}
#endif
