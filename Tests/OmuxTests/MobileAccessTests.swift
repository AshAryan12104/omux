import Foundation
@testable import OmuxSessions
import Testing
@testable import Omux

@MainActor
@Test func pairedClientCanAnswerAShellPromptAndHostCanRevokeAccess() async throws {
    let hub = SessionHub()
    let host = RemoteSessionHost(hub: hub)
    let session = TerminalSession(directory: FileManager.default.temporaryDirectory, workspaceID: UUID(), hub: hub)
    let client = RemoteTerminalClient()
    defer {
        client.disconnect()
        host.stop()
        session.close()
    }

    host.start()
    for _ in 0..<60 where host.starting {
        try await Task.sleep(for: .milliseconds(30))
    }
    let pairing = try #require(host.pairing(for: "127.0.0.1"))
    #expect(try SessionPairing(link: pairing.link) == pairing)
    #expect(throws: RemoteSessionError.self) { try SessionPairing(link: pairing.link + "x") }

    let mismatched = try SessionPairing(host: pairing.host, port: pairing.port, key: SessionPairing.newKey())
    let unpaired = RemoteTerminalClient()
    await #expect(throws: (any Error).self) { try await unpaired.connect(to: mismatched) }
    #expect(host.clientCount == 0)

    try await client.connect(to: SessionPairing(link: pairing.link))
    #expect(try await client.sessions().map(\.id) == [session.id])
    #expect(host.clientCount == 1)
    session.view.feed(text: "\u{1b}[2J\u{1b}[H\u{1b}[31mred \u{1b}[38;2;25;140;203m🐈\u{1b}[0m")
    let colored = try await client.screen(for: session.id, includeAppearance: true)
    let appearance = try #require(colored.appearance)
    #expect(appearance.text.hasPrefix("red 🐈"))
    #expect(appearance.runs.contains { $0.offset == 0 && $0.length == 4 && $0.foreground != nil })
    #expect(appearance.runs.contains { $0.offset == 4 && $0.length == 2 && $0.foreground == 0x19_8c_cb })
    #expect(try await client.screen(for: session.id).appearance == nil)
    try await client.send(Data("printf '\\nPHONE_PROMPT:'; read answer; printf '\\nPHONE_REPLY=%s\\n' \"$answer\"\r".utf8), to: session.id)
    #expect(try await screenContains("PHONE_PROMPT:", client: client, session: session.id))
    session.reportActivity(.blocked, newEvent: true)
    let attention = try #require(try await client.sessions().first?.attentionID)
    let receipt = UUID()
    #expect(!(try await client.acceptedReply(to: session.id, attention: attention, replyID: receipt)))
    await #expect(throws: RemoteSessionError.self) {
        try await client.reply(Data("wrong\r".utf8), to: session.id, attention: UUID(), replyID: UUID())
    }
    try await client.reply(Data("yes\r".utf8), to: session.id, attention: attention, replyID: receipt)
    #expect(try await screenContains("PHONE_REPLY=yes", client: client, session: session.id))
    client.disconnect()
    try await client.connect(to: pairing)
    #expect(try await client.acceptedReply(to: session.id, attention: attention, replyID: receipt))
    try await client.reply(Data("duplicate\r".utf8), to: session.id, attention: attention, replyID: receipt)
    await #expect(throws: RemoteSessionError.self) {
        try await client.reply(Data("another\r".utf8), to: session.id, attention: attention, replyID: UUID())
    }
    #expect(try await client.sessions().first?.attentionID == nil)
    #expect(!(try await client.screen(for: session.id).lines.joined().contains("duplicate")))

    session.close()
    #expect(try await client.sessions().isEmpty)
    await #expect(throws: RemoteSessionError.self) { try await client.screen(for: session.id) }
    await #expect(throws: RemoteSessionError.self) { try await client.send(Data([13]), to: session.id) }

    host.stop()
    #expect(host.pairing(for: "127.0.0.1") == nil)
    #expect(host.clientCount == 0)
    await #expect(throws: (any Error).self) { try await client.sessions() }
}

@MainActor
private func screenContains(_ text: String, client: RemoteTerminalClient, session: UUID) async throws -> Bool {
    for _ in 0..<180 {
        let snapshot = try await client.screen(for: session)
        if snapshot.lines.contains(where: { $0.trimmingCharacters(in: .whitespaces) == text }) {
            return true
        }
        try await Task.sleep(for: .milliseconds(30))
    }
    return false
}

@MainActor
@Test func pairedAttachmentOnlyPastesACompletedFileToTheChosenTerminal() async throws {
    let hub = SessionHub()
    let host = RemoteSessionHost(hub: hub)
    let client = RemoteTerminalClient()
    let otherClient = RemoteTerminalClient()
    defer { client.disconnect(); otherClient.disconnect(); host.stop() }

    let terminal = TerminalSessionInfo(id: UUID(), workspaceID: UUID(), title: "Local",
                                       directory: "/tmp", columns: 80, rows: 24, isRunning: true)
    let other = TerminalSessionInfo(id: UUID(), workspaceID: UUID(), title: "SSH",
                                    directory: "/tmp", columns: 80, rows: 24, isRunning: true)
    var received: [URL] = []
    hub.register(terminal, screen: { [] }, attach: { file in
        received.append(file)
        return true
    }, write: { _ in })
    defer {
        for file in received { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }
    hub.register(other, screen: { [] }, write: { _ in })
    host.start()
    for _ in 0..<60 where host.starting { try await Task.sleep(for: .milliseconds(30)) }
    let pairing = try #require(host.pairing(for: "127.0.0.1"))
    try await client.connect(to: pairing)
    try await otherClient.connect(to: pairing)
    let sessions = try await client.sessions()
    #expect(sessions.first(where: { $0.id == terminal.id })?.supportsAttachments == true)
    #expect(sessions.first(where: { $0.id == other.id })?.supportsAttachments == nil)

    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.attachmentStart, sessionID: terminal.id, attachmentName: "../outside")
    }
    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.attachmentStart, sessionID: other.id, attachmentName: "file.png")
    }
    _ = try await client.request(.attachmentStart, sessionID: terminal.id, attachmentName: "Screenshot’s copy.png")
    await #expect(throws: RemoteSessionError.self) {
        try await otherClient.request(.attachmentFinish, sessionID: terminal.id)
    }
    let first = Data(repeating: 0x89, count: 256 * 1024)
    let second = Data([0x50, 0x4e, 0x47])
    _ = try await client.request(.attachmentChunk, sessionID: terminal.id, bytes: first)
    _ = try await client.request(.attachmentChunk, sessionID: terminal.id, bytes: second)
    #expect(received.isEmpty)
    _ = try await client.request(.attachmentFinish, sessionID: terminal.id)
    let receivedFile = try #require(received.first)
    #expect(receivedFile.lastPathComponent == "Screenshot’s copy.png")
    #expect(try Data(contentsOf: receivedFile) == first + second)
    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.attachmentFinish, sessionID: terminal.id)
    }
    #expect(received.count == 1)

    _ = try await client.request(.attachmentStart, sessionID: terminal.id, attachmentName: "Cancelled.png")
    _ = try await client.request(.attachmentChunk, sessionID: terminal.id, bytes: Data([1]))
    _ = try await client.request(.attachmentCancel, sessionID: terminal.id)
    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.attachmentFinish, sessionID: terminal.id)
    }
    #expect(received.count == 1)
}

@MainActor
@Test func codexQuestionsAndPermissionChoicesUseTheCurrentNativeAction() async throws {
    let hub = SessionHub()
    let session = TerminalSession(directory: FileManager.default.temporaryDirectory, workspaceID: UUID(), hub: hub)
    let host = RemoteSessionHost(hub: hub)
    let client = RemoteTerminalClient()
    defer { client.disconnect(); host.stop(); session.close() }

    host.start()
    for _ in 0..<60 where host.starting { try await Task.sleep(for: .milliseconds(30)) }
    try await client.connect(to: #require(host.pairing(for: "127.0.0.1")))

    session.view.feed(text: "\u{1b}]7501;state=blocked:app=other:kind=question\u{1b}\\")
    #expect(hub.sessions.first?.attentionID == nil)
    session.view.feed(text: "\u{1b}]7501;state=blocked:")
    #expect(hub.sessions.first?.attentionID == nil)
    session.view.feed(text: "app=codex:kind=question\u{1b}\\")
    let question = try #require(try await client.sessions().first)
    #expect(question.activity == .blocked)
    #expect(question.codexAction == .question)
    let token = try #require(question.attentionID)

    session.view.feed(text: "\u{1b}]7501;state=blocked:app=codex:kind=question\u{1b}\\")
    #expect(hub.sessions.first?.attentionID == token)
    let shiftLeft = Data("\u{1b}[1;2D".utf8)
    _ = try await client.request(.input, sessionID: session.id, bytes: shiftLeft, attentionID: token)
    await #expect(throws: RemoteSessionError.self) {
        try await client.reply(Data("yes\r".utf8), to: session.id, attention: token, replyID: UUID())
    }
    #expect(hub.sessions.first?.attentionID == token)

    session.view.feed(text: "\u{1b}]7501;state=blocked:app=codex:kind=permission\u{1b}\\")
    let permission = try #require(try await client.sessions().first)
    #expect(permission.codexAction == .permission)
    #expect(permission.attentionID != token)
    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.input, sessionID: session.id, bytes: Data([13]), attentionID: token)
    }

    session.view.feed(text: "\u{1b}]7501;state=clear\u{1b}\\")
    #expect(hub.sessions.first?.activity == nil)
    #expect(hub.sessions.first?.codexAction == nil)
    #expect(hub.sessions.first?.attentionID == nil)

    session.view.feed(text: "\u{1b}]2;[ ! ] Action Required | project\u{7}")
    #expect(hub.sessions.first?.attentionID == nil)
    session.view.feed(text: "\u{1b}]7501;state=working:app=codex\u{1b}\\")
    let queuedWhileWorking = try #require(hub.sessions.first?.attentionID)
    #expect(hub.sessions.first?.codexAction == .question)
    session.view.feed(text: "\u{1b}]2;[ . ] Action Required | project\u{7}")
    #expect(hub.sessions.first?.attentionID == queuedWhileWorking)
    session.view.feed(text: "\u{1b}]2;project\u{7}")
    #expect(hub.sessions.first?.activity == .working)
    #expect(hub.sessions.first?.attentionID == nil)
}

@MainActor
@Test func phonePreviewListsOnlySharedPortsAndRejectsRevokedPorts() async throws {
    let host = RemoteSessionHost(hub: SessionHub())
    let client = RemoteTerminalClient()
    defer { client.disconnect(); host.stop() }
    host.start()
    for _ in 0..<60 where host.starting { try await Task.sleep(for: .milliseconds(30)) }

    let pairing = try #require(host.pairing(for: "127.0.0.1"))
    try await client.connect(to: pairing)
    #expect(try await client.request(.previewList).previewPorts == [])
    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.previewOpen, previewPort: 3_000)
    }

    host.sharePreview(3_000)
    host.sharePreview(pairing.port)
    #expect(try await client.request(.previewList).previewPorts == [3_000])
    host.stopPreview(3_000)
    #expect(try await client.request(.previewList).previewPorts == [])
    await #expect(throws: RemoteSessionError.self) {
        try await client.request(.previewOpen, previewPort: 3_000)
    }
}
