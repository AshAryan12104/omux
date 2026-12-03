import Foundation

public struct TerminalAppearance: Codable, Sendable, Equatable {
    public struct Run: Codable, Sendable, Equatable {
        public let offset: Int
        public let length: Int
        public let foreground: UInt32?
        public let background: UInt32?
        public let style: UInt8?

        public init(offset: Int, length: Int, foreground: UInt32?, background: UInt32?, style: UInt8?) {
            self.offset = offset
            self.length = length
            self.foreground = foreground
            self.background = background
            self.style = style
        }
    }

    public let text: String
    public let foreground: UInt32
    public let background: UInt32
    public let runs: [Run]

    public init(text: String, foreground: UInt32, background: UInt32, runs: [Run]) {
        self.text = text
        self.foreground = foreground
        self.background = background
        self.runs = runs
    }
}
