import AppKit
import OjitoCore

enum TerminalLauncher {
    struct TerminalNotFound: LocalizedError {
        var errorDescription: String? { "No se encontró la app Terminal." }
    }

    private static let terminalBundleID = "com.apple.Terminal"

    static func command(for server: ServerConfig) -> String {
        var arguments = ["ssh", "-p", String(server.port)]
        if case let .privateKeyFile(path) = server.auth {
            arguments += ["-i", (path as NSString).expandingTildeInPath]
        }
        arguments += ["--", "\(server.username)@\(server.host)"]
        return ShellQuote.join(arguments)
    }

    @MainActor
    static func openSSH(to server: ServerConfig) async throws {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminalBundleID) else {
            throw TerminalNotFound()
        }
        let script = FileManager.default.temporaryDirectory
            .appending(path: "\(AppIdentity.name)-ssh-\(server.id.uuidString).command")
        try "#!/bin/sh\nexec \(command(for: server))\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        try await NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
