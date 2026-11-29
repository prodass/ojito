import Foundation

public actor SSHMetricsSource: MetricsSource {
    static let slowSections: Set<MetricSection> = [.stats, .processes, .nginx]

    static func timeout(for sections: Set<MetricSection>) -> Duration {
        sections.isDisjoint(with: slowSections) ? .seconds(5) : .seconds(15)
    }

    private let pool: SSHConnectionPool
    private let journal: ConnectionJournal?
    private let deltas = DeltaCalculator()
    private let now: @Sendable () -> Date

    public init(pool: SSHConnectionPool, journal: ConnectionJournal? = nil, now: @escaping @Sendable () -> Date = { .now }) {
        self.pool = pool
        self.journal = journal
        self.now = now
    }

    public func fetch(_ server: ServerConfig, sections: Set<MetricSection>, userInitiated: Bool) async throws -> MetricsSnapshot {
        let started = ContinuousClock.now
        let raw: RawSample
        do {
            raw = try await collect(sections, on: server, userInitiated: userInitiated)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            await journal?.recordPoll(sections, duration: ContinuousClock.now - started, failure: error, for: server)
            throw error
        }
        await journal?.recordPoll(sections, duration: ContinuousClock.now - started, for: server)
        return await deltas.snapshot(from: raw, serverID: server.id, at: now())
    }

    private func collect(_ sections: Set<MetricSection>, on server: ServerConfig, userInitiated: Bool) async throws -> RawSample {
        let result: CommandResult
        do {
            result = try await pool.runCollector(sections, on: server, timeout: Self.timeout(for: sections), ignoringBackoff: userInitiated)
        } catch {
            throw LiveError.mapped(error)
        }
        do {
            return try CollectorParser.parse(result.stdout)
        } catch where result.exitCode != 0 {
            throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr)
        }
    }

    public func forget(_ serverID: UUID) async {
        await pool.disconnect(serverID)
        await deltas.forget(serverID)
    }
}
