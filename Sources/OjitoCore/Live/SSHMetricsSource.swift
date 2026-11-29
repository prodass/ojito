import Foundation

public actor SSHMetricsSource: MetricsSource {
    static func timeout(for mode: PollMode) -> Duration {
        switch mode {
        case .light: .seconds(5)
        case .full: .seconds(15)
        }
    }

    private let pool: SSHConnectionPool
    private let deltas = DeltaCalculator()
    private let now: @Sendable () -> Date

    public init(pool: SSHConnectionPool, now: @escaping @Sendable () -> Date = { .now }) {
        self.pool = pool
        self.now = now
    }

    public func fetch(_ server: ServerConfig, mode: PollMode) async throws -> MetricsSnapshot {
        let result: CommandResult
        do {
            result = try await pool.runCollector(mode, on: server, timeout: Self.timeout(for: mode))
        } catch {
            throw LiveError.mapped(error)
        }
        let raw: RawSample
        do {
            raw = try CollectorParser.parse(result.stdout)
        } catch where result.exitCode != 0 {
            throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr)
        }
        return await deltas.snapshot(from: raw, serverID: server.id, at: now())
    }

    public func forget(_ serverID: UUID) async {
        await pool.disconnect(serverID)
        await deltas.forget(serverID)
    }
}
