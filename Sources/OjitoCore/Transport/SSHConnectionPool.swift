import Foundation
import os

public actor SSHConnectionPool {
    private enum Slot {
        case connecting(attempt: UUID, config: ServerConfig, task: Task<any SSHSession, any Error>)
        case connected(config: ServerConfig, session: any SSHSession)
    }

    private struct Backoff {
        var failures: Int
        var retryAt: ContinuousClock.Instant
        var replay: (any Error)?
    }

    public static let connectTimeout: Duration = .seconds(10)
    static let livenessCommand = "true"
    static let remoteTimeoutExitCode = 124

    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "ssh")

    private let connector: SSHConnector
    private let now: @Sendable () -> ContinuousClock.Instant
    private let livenessTimeout: Duration
    private let knownHosts: KnownHostsStore?
    private let journal: ConnectionJournal?
    private var slots: [UUID: Slot] = [:]
    private var backoffs: [UUID: Backoff] = [:]
    private var probing: Set<ObjectIdentifier> = []

    public init(credentials: any CredentialStore, knownHosts: KnownHostsStore, journal: ConnectionJournal? = nil) {
        let connector = CitadelConnector(credentials: credentials, knownHosts: knownHosts, timeout: Self.connectTimeout)
        self.init(connect: { try await connector.connect($0) }, now: { .now }, knownHosts: knownHosts, journal: journal)
    }

    init(
        connect: @escaping SSHConnector,
        now: @escaping @Sendable () -> ContinuousClock.Instant,
        livenessTimeout: Duration = .seconds(5),
        knownHosts: KnownHostsStore? = nil,
        journal: ConnectionJournal? = nil
    ) {
        self.connector = connect
        self.now = now
        self.livenessTimeout = livenessTimeout
        self.knownHosts = knownHosts
        self.journal = journal
    }

    public func run(
        _ command: String,
        stdin: String? = nil,
        on server: ServerConfig,
        timeout: Duration = .seconds(5),
        ignoringBackoff: Bool = false
    ) async throws -> CommandResult {
        let session = try await session(for: server, ignoringBackoff: ignoringBackoff)
        let remoteLimit = Duration.seconds(max(1, (timeout - .seconds(1)).components.seconds))
        let startedAt = now()
        let result: CommandResult
        do {
            result = try await withDeadline(timeout) {
                try await session.run(command, stdin: stdin, remoteLimit: remoteLimit)
            }
        } catch ActionError.timeout {
            Self.logger.notice("Timeout ejecutando un comando en \(server.name, privacy: .private)")
            await checkLiveness(of: session, server: server.id)
            throw ActionError.timeout
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.logger.error("Se cayó el canal con \(server.name, privacy: .private): \(error, privacy: .private)")
            await checkLiveness(of: session, server: server.id)
            throw ActionError.notConnected
        }
        guard result.exitCode == Self.remoteTimeoutExitCode,
              let stderr = RemoteCommand.stderrWithoutTimeoutMark(result.stderr) else { return result }
        guard now() - startedAt < remoteLimit else {
            Self.logger.notice("El servidor cortó un comando por tope en \(server.name, privacy: .private)")
            throw ActionError.timeout
        }
        return CommandResult(stdout: result.stdout, stderr: stderr, exitCode: result.exitCode)
    }

    public func trustNewHostKey(of server: ServerConfig) async throws {
        try knownHosts?.forget(host: server.host, port: server.port)
        await disconnect(server.id)
    }

    public func disconnect(_ id: UUID) async {
        backoffs[id] = nil
        switch slots.removeValue(forKey: id) {
        case .connected(let config, let session):
            await session.close()
            await journal?.record(.closed("Desconexión pedida"), for: config)
        case .connecting(_, _, let task):
            task.cancel()
        case nil:
            break
        }
    }

    func session(for server: ServerConfig, ignoringBackoff: Bool = false) async throws -> any SSHSession {
        switch slots[server.id] {
        case .connected(let config, let session) where Self.sameEndpoint(config, server) && session.isConnected:
            return session
        case .connected(let config, let session):
            slots[server.id] = nil
            Task { await session.close() }
            await journal?.record(.closed(session.isConnected ? "Cambió la configuración" : "Se cortó la conexión"), for: config)
        case .connecting(_, let config, let task) where Self.sameEndpoint(config, server):
            return try await Self.mapped { try await task.value }
        case .connecting(_, _, let task):
            slots[server.id] = nil
            task.cancel()
        case nil:
            break
        }
        if !ignoringBackoff, let backoff = backoffs[server.id], now() < backoff.retryAt {
            throw backoff.replay ?? ActionError.notConnected
        }
        return try await connect(server)
    }

    private func connect(_ server: ServerConfig) async throws -> any SSHSession {
        let attempt = UUID()
        let connector = self.connector
        let task = Task { try await connector(server) }
        slots[server.id] = .connecting(attempt: attempt, config: server, task: task)
        await journal?.record(.connecting, for: server)
        do {
            let session = try await task.value
            guard isCurrent(attempt, server.id) else {
                await session.close()
                throw ActionError.notConnected
            }
            slots[server.id] = .connected(config: server, session: session)
            backoffs[server.id] = nil
            await journal?.record(.connected, for: server)
            Self.logger.info("Conectado a \(server.name, privacy: .private)")
            return session
        } catch {
            if isCurrent(attempt, server.id) {
                slots[server.id] = nil
                registerFailure(of: server.id, error: error)
            }
            await journal?.record(.failed(ConnectionEvent.failureDescription(for: error)), for: server)
            Self.logger.error("No se pudo conectar a \(server.name, privacy: .private): \(error, privacy: .private)")
            return try await Self.mapped { throw error }
        }
    }

    private func isCurrent(_ attempt: UUID, _ id: UUID) -> Bool {
        guard case .connecting(let current, _, _) = slots[id] else { return false }
        return current == attempt
    }

    private func registerFailure(of id: UUID, error: any Error) {
        if case ActionError.unsupported = error { return }
        let failures = (backoffs[id]?.failures ?? 0) + 1
        backoffs[id] = Backoff(
            failures: failures,
            retryAt: now() + ConnectionBackoff.delay(afterFailures: failures),
            replay: Self.replayable(error)
        )
    }

    private static func replayable(_ error: any Error) -> (any Error)? {
        if ConnectionRejection(error) != nil { return error }
        if case ActionError.unreachable = error { return error }
        return nil
    }

    private static func sameEndpoint(_ lhs: ServerConfig, _ rhs: ServerConfig) -> Bool {
        lhs.host == rhs.host && lhs.port == rhs.port && lhs.username == rhs.username && lhs.auth == rhs.auth
    }

    private func checkLiveness(of session: any SSHSession, server id: UUID) async {
        guard session.isConnected else {
            await discard(session, of: id)
            return
        }
        guard probing.insert(ObjectIdentifier(session)).inserted else { return }
        let timeout = livenessTimeout
        Task {
            let alive = (try? await withDeadline(timeout) { try await session.run(Self.livenessCommand, stdin: nil, remoteLimit: nil) }) != nil
            await self.finishProbe(of: session, server: id, alive: alive)
        }
    }

    private func finishProbe(of session: any SSHSession, server id: UUID, alive: Bool) async {
        probing.remove(ObjectIdentifier(session))
        guard !alive else { return }
        Self.logger.notice("La conexión dejó de responder; se descarta")
        await discard(session, of: id)
    }

    private func discard(_ session: any SSHSession, of id: UUID) async {
        if case .connected(let config, let current) = slots[id], current === session {
            slots[id] = nil
            await journal?.record(.closed("La conexión dejó de responder"), for: config)
        }
        await session.close()
    }

    private static func mapped<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch let error as ActionError {
            throw error
        } catch let error as HostKeyMismatchError {
            throw error
        } catch {
            throw ActionError.notConnected
        }
    }
}
