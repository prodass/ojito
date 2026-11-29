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
    private var statsTargets: [UUID: [String]] = [:]

    public init(pool: SSHConnectionPool, now: @escaping @Sendable () -> Date = { .now }) {
        self.pool = pool
        self.now = now
    }

    public func fetch(_ server: ServerConfig, mode: PollMode) async throws -> MetricsSnapshot {
        let result: CommandResult
        do {
            result = try await pool.run(
                collectorCommand(mode, for: server),
                stdin: try CollectorInvocation.script(),
                on: server,
                timeout: Self.timeout(for: mode))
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

    /// Contenedores cuyos `docker stats` se piden en el poll `.full`. Vacío = ninguno.
    public func setStatsTargets(_ containerIDs: Set<String>, for serverID: UUID) {
        let valid = containerIDs.filter(Self.isContainerID).sorted()
        statsTargets[serverID] = valid.isEmpty ? nil : valid
    }

    public func forget(_ serverID: UUID) async {
        statsTargets[serverID] = nil
        await pool.disconnect(serverID)
        await deltas.forget(serverID)
    }

    private func collectorCommand(_ mode: PollMode, for server: ServerConfig) -> String {
        let command = CollectorInvocation.command(mode: mode, services: server.monitoredServices)
        guard mode == .full, let targets = statsTargets[server.id] else { return command }
        return "OJITO_STATS=\(ShellQuote.quote(targets.joined(separator: " "))) \(command)"
    }

    static func isContainerID(_ text: String) -> Bool {
        (12...64).contains(text.count) && text.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }
}
