protocol SSHSession: AnyObject, Sendable {
    var isConnected: Bool { get }
    func run(_ command: String, stdin: String?) async throws -> CommandResult
    func close() async
}

typealias SSHConnector = @Sendable (ServerConfig) async throws -> any SSHSession
