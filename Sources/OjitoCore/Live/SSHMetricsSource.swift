import Foundation

public actor SSHMetricsSource: MetricsSource {
    struct RecorderPoll: Sendable {
        let snapshot: MetricsSnapshot
        let batch: RecorderBatch?
    }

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
        try await fetchWithRecorder(server, sections: sections, query: .init(), userInitiated: userInitiated).snapshot
    }

    func fetchWithRecorder(_ server: ServerConfig, sections: Set<MetricSection>, query: RecorderQuery,
                           userInitiated: Bool, timeout: Duration? = nil) async throws -> RecorderPoll {
        let started = ContinuousClock.now
        let raw: RawSample, batch: RecorderBatch?
        do {
            (raw, batch) = try await collect(sections, query: query, on: server, userInitiated: userInitiated,
                                             timeout: timeout ?? Self.timeout(for: sections))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            await journal?.recordPoll(sections, duration: ContinuousClock.now - started, failure: error, for: server)
            throw error
        }
        await journal?.recordPoll(sections, duration: ContinuousClock.now - started, for: server)
        let snapshot = await deltas.snapshot(from: raw, serverID: server.id, at: now())
        return RecorderPoll(snapshot: snapshot, batch: batch)
    }

    private func collect(_ sections: Set<MetricSection>, query: RecorderQuery, on server: ServerConfig,
                         userInitiated: Bool, timeout: Duration) async throws -> (RawSample, RecorderBatch?) {
        let result: CommandResult
        do {
            result = try await pool.runCollector(sections, on: server, timeout: timeout, ignoringBackoff: userInitiated, recorder: query)
        } catch {
            throw LiveError.mapped(error)
        }
        do {
            var raw = try CollectorParser.parse(result.stdout)
            let batch: RecorderBatch?
            if sections.contains(.recorder), let lines = try CollectorParser.split(result.stdout)["RECORDER"] {
                batch = RecorderBatch.parse(lines.map(String.init))
                if batch != nil { raw.sections.insert(.recorder) }
            } else {
                batch = nil
            }
            return (raw, batch)
        } catch where result.exitCode != 0 {
            throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr)
        }
    }

    public func forget(_ serverID: UUID) async {
        await pool.disconnect(serverID)
        await deltas.forget(serverID)
    }
}
