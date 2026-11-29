import Foundation

public struct SSHActions: ServerActions {
    public typealias ProviderLookup = @Sendable (ServerConfig) throws -> (any ProviderClient)?

    static let sudoRequiredMessage = "Hace falta sudo sin contraseña (NOPASSWD) para este usuario, o conectarse como root."
    static let dockerDeniedMessage = "El usuario no tiene permiso para usar Docker. Agregalo al grupo docker."
    static let osNameCommand = "grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null || uname -sr"
    static let unknownOSName = "Sistema desconocido"

    private let pool: SSHConnectionPool
    private let providers: ProviderLookup

    public init(pool: SSHConnectionPool, credentials: any CredentialStore, transport: any HTTPTransport = URLSessionTransport()) {
        self.init(pool: pool) { server in
            guard let ref = server.provider,
                  let token = try credentials.get(CredentialKey(serverID: server.id, kind: .providerToken)) else { return nil }
            return ProviderClientFactory.make(kind: ref.kind, token: token, transport: transport)
        }
    }

    init(pool: SSHConnectionPool, providers: @escaping ProviderLookup) {
        self.pool = pool
        self.providers = providers
    }

    public func restartContainer(_ name: String, on server: ServerConfig) async throws {
        let result = try await run("docker restart -- \(ShellQuote.quote(name))", on: server, timeout: .seconds(30))
        try Self.requireDockerSuccess(result)
    }

    public func stopContainer(_ name: String, on server: ServerConfig) async throws {
        let result = try await run("docker stop -- \(ShellQuote.quote(name))", on: server, timeout: .seconds(30))
        try Self.requireDockerSuccess(result)
    }

    public func startContainer(_ name: String, on server: ServerConfig) async throws {
        let result = try await run("docker start -- \(ShellQuote.quote(name))", on: server, timeout: .seconds(30))
        try Self.requireDockerSuccess(result)
    }

    public func containerLogs(_ name: String, lines: Int, on server: ServerConfig) async throws -> String {
        let command = "docker logs --tail \(max(lines, 0)) -- \(ShellQuote.quote(name)) 2>&1"
        let result = try await run(command, on: server, timeout: .seconds(10))
        try Self.requireDockerSuccess(result)
        return result.stdout
    }

    public func restartService(_ name: String, on server: ServerConfig) async throws {
        let command = Self.privileged("systemctl restart -- \(ShellQuote.quote(name))")
        let result = try await run(command, on: server, timeout: .seconds(30))
        try Self.requirePrivilegedSuccess(result)
    }

    public func reboot(_ server: ServerConfig) async throws {
        let check: CommandResult
        do {
            check = try await run(Self.privileged("true"), on: server, timeout: .seconds(5))
        } catch let error as ActionError where error.isUnreachable {
            try await rebootThroughProvider(server, otherwise: error)
            return
        }
        try Self.requirePrivilegedSuccess(check)
        do {
            let result = try await run(Self.privileged("reboot"), on: server, timeout: .seconds(5))
            try Self.requirePrivilegedSuccess(result)
        } catch let error as ActionError where error.isUnreachable {
            return
        }
    }

    public func testConnection(_ server: ServerConfig) async throws -> String {
        let result = try await run(Self.osNameCommand, on: server, timeout: .seconds(5))
        guard result.exitCode == 0 else {
            throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr)
        }
        let firstLine = result.stdout.split(whereSeparator: \.isNewline).first
        return firstLine.flatMap { CollectorParser.osName([$0]) } ?? Self.unknownOSName
    }

    private func rebootThroughProvider(_ server: ServerConfig, otherwise sshError: ActionError) async throws {
        guard let ref = server.provider, let client = try providers(server) else { throw sshError }
        try await client.reboot(ref)
    }

    private func run(_ command: String, on server: ServerConfig, timeout: Duration) async throws -> CommandResult {
        do {
            return try await pool.run(command, on: server, timeout: timeout)
        } catch {
            throw LiveError.mapped(error)
        }
    }

    static func privileged(_ command: String) -> String {
        #"if [ "$(id -u)" -eq 0 ]; then \#(command); else sudo -n \#(command); fi"#
    }

    private static func requirePrivilegedSuccess(_ result: CommandResult) throws {
        guard result.exitCode != 0 else { return }
        if result.stderr.contains("sudo:") { throw ActionError.permissionDenied(sudoRequiredMessage) }
        throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr)
    }

    static func requireDockerSuccess(_ result: CommandResult) throws {
        guard result.exitCode != 0 else { return }
        let output = (result.stderr + result.stdout).lowercased()
        if output.contains("permission denied"), output.contains("docker") {
            throw ActionError.permissionDenied(dockerDeniedMessage)
        }
        throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr.isEmpty ? result.stdout : result.stderr)
    }
}
