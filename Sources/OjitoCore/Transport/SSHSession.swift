protocol SSHSession: AnyObject, Sendable {
    var isConnected: Bool { get }
    func run(_ command: String, stdin: String?, remoteLimit: Duration?) async throws -> CommandResult
    func openPTY(_ size: TerminalSize) async throws -> any PTYChannel
    func close() async
}

extension SSHSession {
    func openPTY(_ size: TerminalSize) async throws -> any PTYChannel {
        throw ActionError.unsupported("Esta conexión no admite terminal interactiva.")
    }
}

typealias SSHConnector = @Sendable (ServerConfig) async throws -> any SSHSession

func openSession(
    timeout: Duration,
    _ open: @escaping @Sendable () async throws -> any SSHSession
) async throws -> any SSHSession {
    try await withDeadline(timeout, onLateSuccess: { await $0.close() }, open)
}
