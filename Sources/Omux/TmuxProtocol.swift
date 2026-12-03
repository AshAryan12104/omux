import Foundation

nonisolated struct TmuxLayout: Equatable, Sendable {
    struct Pane: Equatable, Identifiable, Sendable {
        let id: String
        let frame: CGRect
    }

    let size: CGSize
    let panes: [Pane]

    init?(_ layout: Substring) {
        guard layout.utf8.count <= 16_384, let separator = layout.firstIndex(of: ","),
              layout[..<separator].count == 4, UInt16(layout[..<separator], radix: 16) != nil else { return nil }
        var parser = Parser(bytes: Array(layout[layout.index(after: separator)...].utf8))
        guard let size = parser.cell(parent: nil, depth: 0)?.size, parser.index == parser.bytes.count,
              !parser.panes.isEmpty, Set(parser.panes.map(\.id)).count == parser.panes.count else { return nil }
        self.size = size
        panes = parser.panes
    }

    private struct Parser {
        let bytes: [UInt8]
        var index = 0
        var panes: [Pane] = []

        mutating func cell(parent: CGRect?, depth: Int) -> CGRect? {
            guard depth < 24, panes.count < 96,
                  let width = number(), width > 0, width <= 4096, consume(120),
                  let height = number(), height > 0, height <= 4096, consume(44),
                  let x = number(), consume(44), let y = number() else { return nil }
            let rect = CGRect(x: x, y: y, width: width, height: height)
            if let parent {
                guard parent.contains(rect) else { return nil }
            } else if x != 0 || y != 0 {
                return nil
            }
            if consume(44) {
                guard let id = number() else { return nil }
                panes.append(Pane(id: "%\(id)", frame: rect))
            } else {
                let closing: UInt8
                if consume(123) { closing = 125 }
                else if consume(91) { closing = 93 }
                else { return nil }
                repeat {
                    guard cell(parent: rect, depth: depth + 1) != nil else { return nil }
                } while consume(44)
                guard consume(closing) else { return nil }
            }
            return rect
        }

        mutating func number() -> Int? {
            let start = index
            var result = 0
            while index < bytes.count, (48...57).contains(bytes[index]) {
                guard index - start < 9 else { return nil }
                result = result * 10 + Int(bytes[index] - 48)
                index += 1
            }
            return start < index ? result : nil
        }

        mutating func consume(_ value: UInt8) -> Bool {
            guard index < bytes.count, bytes[index] == value else { return false }
            index += 1
            return true
        }
    }
}

nonisolated struct TmuxProtocol {
    enum Event {
        case reply(clientCommand: Bool, success: Bool, lines: [Data])
        case output(pane: String, bytes: Data)
        case notification(String)
    }

    private struct Reply {
        let header: Data
        let clientCommand: Bool
        var lines: [Data] = []
        var byteCount = 0
    }

    private var partial = Data()
    private var reply: Reply?

    mutating func feed(_ bytes: Data) -> [Event] {
        partial.append(bytes)
        var events: [Event] = []
        var cursor = partial.startIndex
        while let end = partial[cursor...].firstIndex(of: 10) {
            if let event = line(Data(partial[cursor..<end])) { events.append(event) }
            cursor = end + 1
        }
        partial.removeFirst(cursor - partial.startIndex)
        if partial.count > 2_000_000 { partial.removeAll() }
        return events
    }

    private mutating func line(_ line: Data) -> Event? {
        if var current = reply {
            reply = nil
            let end = line.starts(with: "%end ".utf8) && line.dropFirst(5) == current.header
            let error = line.starts(with: "%error ".utf8) && line.dropFirst(7) == current.header
            if end || error {
                return .reply(clientCommand: current.clientCommand, success: end, lines: current.lines)
            }
            if current.byteCount + line.count < 2_000_000, current.lines.count < 8192 {
                current.lines.append(line)
                current.byteCount += line.count
            }
            reply = current
            return nil
        }
        if line.starts(with: "%begin ".utf8) {
            let header = Data(line.dropFirst(7))
            let fields = String(decoding: header, as: UTF8.self).split(separator: " ")
            guard fields.count == 3, let flags = Int(fields[2]) else { return nil }
            reply = Reply(header: header, clientCommand: flags & 1 != 0)
            return nil
        }
        if line.starts(with: "%output ".utf8), let space = line.dropFirst(8).firstIndex(of: 32) {
            let id = String(decoding: line.dropFirst(8).prefix(upTo: space), as: UTF8.self)
            return .output(pane: id, bytes: Self.unescape(line.suffix(from: space + 1)))
        }
        return .notification(String(decoding: line, as: UTF8.self))
    }

    private static func unescape(_ input: Data.SubSequence) -> Data {
        let bytes = Array(input)
        var output = Data(capacity: bytes.count)
        var index = 0
        while index < bytes.count {
            if bytes[index] == 92, index + 3 < bytes.count,
               (48...51).contains(bytes[index + 1]), (48...55).contains(bytes[index + 2]),
               (48...55).contains(bytes[index + 3]) {
                let highDigit = bytes[index + 1] - 48
                let middleDigit = bytes[index + 2] - 48
                let lowDigit = bytes[index + 3] - 48
                let decodedByte = (highDigit << 6) | (middleDigit << 3) | lowDigit
                output.append(decodedByte)
                index += 4
            } else {
                output.append(bytes[index])
                index += 1
            }
        }
        return output
    }
}
