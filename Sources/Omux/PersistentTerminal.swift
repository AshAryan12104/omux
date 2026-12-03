import Foundation

struct PersistentTerminal {
    let executable: URL
    let directory: URL

    init?(id: UUID, helper: URL? = nil) {
        let fileManager = FileManager.default
        let candidates = [
            helper,
            Bundle.main.bundleURL.appending(path: "Contents/Helpers/omux-pty"),
            Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "omux-pty"),
            Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "omux-pty")
        ]
        guard let executable = candidates.compactMap({ $0 }).first(where: {
            fileManager.isExecutableFile(atPath: $0.path)
        }) else { return nil }

        let root = fileManager.temporaryDirectory.appending(path: "omux-terminals-v1", directoryHint: .isDirectory)
        do {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        self.executable = executable
        directory = root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    var shellPID: Int32? {
        let file = directory.appending(path: "shell-pid")
        guard let data = try? String(contentsOf: file, encoding: .utf8),
              let pid = Int32(data.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 else { return nil }
        return pid
    }

    func stop() {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["stop", directory.path]
        try? process.run()
    }
}
