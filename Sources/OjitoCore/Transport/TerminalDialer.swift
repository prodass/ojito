public actor TerminalDialer {
    private let connect: SSHConnector
    private let timeout: Duration

    public init(credentials: any CredentialStore, knownHosts: KnownHostsStore) {
        let connector = CitadelConnector(credentials: credentials, knownHosts: knownHosts, timeout: SSHConnectionPool.connectTimeout)
        self.init(connect: { try await connector.connect($0) })
    }

    init(connect: @escaping SSHConnector, timeout: Duration = SSHConnectionPool.connectTimeout) {
        self.connect = connect
        self.timeout = timeout
    }

    public func open(on server: ServerConfig, size: TerminalSize) async throws -> TerminalSession {
        let connection: any SSHSession
        do {
            connection = try await connect(server)
        } catch {
            throw Self.mapped(error)
        }
        do {
            let channel = try await withDeadline(timeout, onLateSuccess: { await $0.close() }) {
                try await connection.openPTY(size)
            }
            return TerminalSession(channel: channel, connection: connection)
        } catch {
            await connection.close()
            throw Self.mapped(error)
        }
    }

    private static func mapped(_ error: any Error) -> any Error {
        switch error {
        case is ActionError, is HostKeyMismatchError, is CancellationError: error
        default: ActionError.notConnected
        }
    }
}
