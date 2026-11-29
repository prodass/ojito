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
        var hostKeyMismatch: HostKeyMismatchError?
    }

    public static let connectTimeout: Duration = .seconds(10)

    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "ssh")

    private let connector: SSHConnector
    private let now: @Sendable () -> ContinuousClock.Instant
    private var slots: [UUID: Slot] = [:]
    private var backoffs: [UUID: Backoff] = [:]

    public init(credentials: any CredentialStore, knownHosts: KnownHostsStore) {
        let connector = CitadelConnector(credentials: credentials, knownHosts: knownHosts, timeout: Self.connectTimeout)
        self.init(connect: { try await connector.connect($0) }, now: { .now })
    }

    init(connect: @escaping SSHConnector, now: @escaping @Sendable () -> ContinuousClock.Instant) {
        self.connector = connect
        self.now = now
    }

    public func run(
        _ command: String,
        stdin: String? = nil,
        on server: ServerConfig,
        timeout: Duration = .seconds(5)
    ) async throws -> CommandResult {
        let session = try await session(for: server)
        do {
            return try await withDeadline(timeout, onTimeout: { await session.close() }) {
                try await session.run(command, stdin: stdin)
            }
        } catch ActionError.timeout {
            Self.logger.notice("Timeout ejecutando un comando en \(server.name, privacy: .private)")
            await discard(session, of: server.id)
            throw ActionError.timeout
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.logger.error("Se cayó el canal con \(server.name, privacy: .private): \(error, privacy: .private)")
            await discard(session, of: server.id)
            throw ActionError.notConnected
        }
    }

    public func disconnect(_ id: UUID) async {
        backoffs[id] = nil
        switch slots.removeValue(forKey: id) {
        case .connected(_, let session):
            await session.close()
        case .connecting(_, _, let task):
            task.cancel()
        case nil:
            break
        }
    }

    private func session(for server: ServerConfig) async throws -> any SSHSession {
        switch slots[server.id] {
        case .connected(let config, let session) where Self.sameEndpoint(config, server) && session.isConnected:
            return session
        case .connected(_, let session):
            slots[server.id] = nil
            Task { await session.close() }
        case .connecting(_, let config, let task) where Self.sameEndpoint(config, server):
            return try await Self.mapped { try await task.value }
        case .connecting(_, _, let task):
            slots[server.id] = nil
            task.cancel()
        case nil:
            break
        }
        if let backoff = backoffs[server.id], now() < backoff.retryAt {
            throw backoff.hostKeyMismatch ?? ActionError.notConnected
        }
        return try await connect(server)
    }

    private func connect(_ server: ServerConfig) async throws -> any SSHSession {
        let attempt = UUID()
        let connector = self.connector
        let task = Task { try await connector(server) }
        slots[server.id] = .connecting(attempt: attempt, config: server, task: task)
        do {
            let session = try await task.value
            guard isCurrent(attempt, server.id) else {
                await session.close()
                throw ActionError.notConnected
            }
            slots[server.id] = .connected(config: server, session: session)
            backoffs[server.id] = nil
            Self.logger.info("Conectado a \(server.name, privacy: .private)")
            return session
        } catch {
            if isCurrent(attempt, server.id) {
                slots[server.id] = nil
                registerFailure(of: server.id, error: error)
            }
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
            hostKeyMismatch: error as? HostKeyMismatchError
        )
    }

    private static func sameEndpoint(_ lhs: ServerConfig, _ rhs: ServerConfig) -> Bool {
        lhs.host == rhs.host && lhs.port == rhs.port && lhs.username == rhs.username && lhs.auth == rhs.auth
    }

    private func discard(_ session: any SSHSession, of id: UUID) async {
        if case .connected(_, let current) = slots[id], current === session {
            slots[id] = nil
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
