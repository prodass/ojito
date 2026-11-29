protocol SSHSession: AnyObject, Sendable {
    var isConnected: Bool { get }
    func run(_ command: String, stdin: String?) async throws -> CommandResult
    func close() async
}

typealias SSHConnector = @Sendable (ServerConfig) async throws -> any SSHSession

func openSession(
    timeout: Duration,
    _ open: @escaping @Sendable () async throws -> any SSHSession
) async throws -> any SSHSession {
    try await withDeadline(timeout, onLateSuccess: { await $0.close() }, open)
}
