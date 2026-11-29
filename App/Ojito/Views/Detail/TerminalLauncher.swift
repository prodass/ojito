import AppKit
import OjitoCore

enum TerminalLauncher {
    struct NoTerminalApp: LocalizedError {
        var errorDescription: String? { "No hay ninguna app registrada para abrir conexiones ssh://." }
    }

    struct InvalidAddress: LocalizedError {
        var errorDescription: String? { "La dirección del servidor no forma una URL ssh:// válida." }
    }

    private static let scriptLifetime: Duration = .seconds(60)

    static func url(for server: ServerConfig) -> URL? {
        var components = URLComponents()
        components.scheme = "ssh"
        components.user = server.username
        if server.host.contains(":") {
            guard let host = bracketedIPv6(server.host) else { return nil }
            components.encodedHost = host
        } else {
            components.host = server.host
        }
        components.port = server.port
        return components.url
    }

    private static let zoneCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    static func bracketedIPv6(_ host: String) -> String? {
        let parts = host.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
        let address = parts[0]
        guard address.count(where: { $0 == ":" }) >= 2,
              address.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else { return nil }
        guard parts.count == 2 else { return "[\(address)]" }
        guard !parts[1].isEmpty, let zone = parts[1].addingPercentEncoding(withAllowedCharacters: zoneCharacters) else { return nil }
        return "[\(address)%25\(zone)]"
    }

    static func script(for server: ServerConfig, keyPath: String) -> String {
        let ssh = ShellQuote.join([
            "ssh", "-p", String(server.port),
            "-i", (keyPath as NSString).expandingTildeInPath,
            "--", "\(server.username)@\(server.host)",
        ])
        return "#!/bin/sh\nrm -f -- \"$0\"\nexec \(ssh)\n"
    }

    @MainActor
    static func openSSH(to server: ServerConfig) async throws {
        guard let url = url(for: server) else { throw InvalidAddress() }
        guard case let .privateKeyFile(path) = server.auth else {
            guard NSWorkspace.shared.urlForApplication(toOpen: url) != nil else { throw NoTerminalApp() }
            _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        let script = try writeScript(script(for: server, keyPath: path))
        do {
            let app = try terminalApp(for: script, sshURL: url)
            _ = try await NSWorkspace.shared.open([script], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            try? FileManager.default.removeItem(at: script)
            throw error
        }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: scriptLifetime)
            try? FileManager.default.removeItem(at: script)
        }
    }

    private static func writeScript(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(AppIdentity.name)-ssh-\(UUID().uuidString).command")
        guard FileManager.default.createFile(atPath: url.path, contents: Data(contents.utf8), attributes: [.posixPermissions: 0o700]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    private static func terminalApp(for script: URL, sshURL: URL) throws -> URL {
        let workspace = NSWorkspace.shared
        if let sshApp = workspace.urlForApplication(toOpen: sshURL)?.standardizedFileURL,
           workspace.urlsForApplications(toOpen: script).contains(where: { $0.standardizedFileURL == sshApp }) {
            return sshApp
        }
        guard let fallback = workspace.urlForApplication(toOpen: script) else { throw NoTerminalApp() }
        return fallback
    }
}
