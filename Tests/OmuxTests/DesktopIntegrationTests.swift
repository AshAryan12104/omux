import AppKit
import Foundation
import OmuxSessions
import Testing
@testable import Omux

@MainActor
@Test func terminalProfilesDecodeAppleGhosttyAndExistingPalettes() throws {
    let color = NSColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 1)
    let archivedColor = try NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
    let mono = try #require(NSFont(name: "Menlo", size: 15))
    let archivedFont = try NSKeyedArchiver.archivedData(withRootObject: mono, requiringSecureCoding: true)
    let xml = try PropertyListSerialization.data(fromPropertyList: [
        "TextColor": archivedColor, "ANSIBlueColor": archivedColor, "Font": archivedFont,
        "CommandString": "would run in Apple Terminal",
    ], format: .xml, options: 0)
    let apple = try TerminalProfile.load(name: "Apple", extension: "terminal", data: xml)
    #expect(apple.fontSize == 15)
    #expect(apple.font(at: 16).fontName == mono.fontName)
    #expect(apple.foreground == apple.colors[4])
    #expect(apple.foreground != nil)

    let ghostty = try TerminalProfile.load(name: "Ghostty", extension: "conf",
        data: Data("palette = 255=#dbdbdb\nbackground = #141414\nfont-size = 17\npalette = 256=000000".utf8))
    #expect(ghostty.colors == [255: 0xdb_db_db])
    #expect(ghostty.fontSize == 17)
    #expect(ghostty.background == 0x14_14_14)
    #expect(TerminalProfile.stored(#"{"4":255}"#).colors == [4: 255])
}

@Test func sidebarHooksUpdateKeysIndependentlyAndKeepABoundedLog() throws {
    var state = LocalSidebarState()
    #expect(state.apply(LocalSidebarCommand(.status, key: "build", text: "Building")) == nil)
    #expect(state.apply(LocalSidebarCommand(.status, key: "deploy", text: "Queued")) == nil)
    #expect(state.apply(LocalSidebarCommand(.status, key: "build", text: "Done")) == nil)
    #expect(state.statuses.map(\.text) == ["Done", "Queued"])
    #expect(state.apply(LocalSidebarCommand(.progress, fraction: 1.5)) != nil)
    #expect(state.apply(LocalSidebarCommand(.progress, text: "Tests", fraction: 0.2)) == nil)
    for index in 0...100 { state.apply(LocalSidebarCommand(.log, key: "success", text: "Message \(index)")) }
    let decoded = try JSONDecoder().decode(LocalSidebarState.self, from: JSONEncoder().encode(state))
    #expect(decoded.progress?.fraction == 0.2)
    #expect(decoded.log.count == 100)
    #expect(decoded.log.first?.text == "Message 100")
}

@Test func additionalAgentProvidersValidateResumeIDs() {
    #expect(AgentProvider.pi.accepts(sessionID: "8a929af5-c021-41f0-aeb7-65a4b4e58157"))
    #expect(AgentProvider.amp.accepts(sessionID: "T-8a929af5-c021-41f0-aeb7-65a4b4e58157"))
    #expect(!AgentProvider.amp.accepts(sessionID: "--help"))
    #expect(!AgentProvider.pi.accepts(sessionID: "../session.jsonl"))
}

@Test func agentHookInstallerPreservesExistingSettingsAndIsIdempotent() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "omux-hook-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "settings.json")
    let source = Data(#"{"model":"custom","hooks":{"Stop":[{"hooks":[{"type":"command","command":"existing hook"}]}]}}"#.utf8)
    try source.write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    #expect(try AgentHookSettings.install(.claude, at: file))
    let installed = try Data(contentsOf: file)
    #expect(String(decoding: installed, as: UTF8.self).contains("existing hook"))
    #expect(String(decoding: installed, as: UTF8.self).contains("custom"))
    #expect(!(try AgentHookSettings.install(.claude, at: file)))
    #expect(try Data(contentsOf: file) == installed)
    #expect((try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue == 0o600)
}
