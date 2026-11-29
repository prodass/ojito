import Foundation

public enum LogSource: Hashable, Sendable {
    case container(String)
    case service(String)

    public var name: String {
        switch self {
        case .container(let name), .service(let name): name
        }
    }
}

public protocol LogStreaming: Sendable {
    func follow(_ source: LogSource, on server: ServerConfig) -> AsyncThrowingStream<[String], any Error>
}

public struct SSHLogStream: LogStreaming {
    public static let initialLines = 200

    private let pool: SSHConnectionPool
    private let interval: Duration

    public init(pool: SSHConnectionPool, interval: Duration = .seconds(2)) {
        self.pool = pool
        self.interval = interval
    }

    public func follow(_ source: LogSource, on server: ServerConfig) -> AsyncThrowingStream<[String], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [String].self)
        let task = Task { [pool, interval] in
            var cursor: String?
            do {
                while true {
                    let result = try await Self.run(source.command(after: cursor), pool: pool, on: server)
                    try source.requireSuccess(result)
                    let batch = source.parse(result.stdout, after: cursor)
                    cursor = batch.cursor ?? cursor
                    if !batch.lines.isEmpty { continuation.yield(batch.lines) }
                    try await Task.sleep(for: interval)
                }
            } catch is CancellationError {
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private static func run(_ command: String, pool: SSHConnectionPool, on server: ServerConfig) async throws -> CommandResult {
        do {
            return try await pool.run(command, on: server, timeout: .seconds(10))
        } catch {
            throw LiveError.mapped(error)
        }
    }
}

extension LogSource {
    static let journalCursorPrefix = "-- cursor: "
    static let journalNoEntries = "-- No entries --"

    func command(after cursor: String?) -> String {
        let quoted = ShellQuote.quote(name)
        switch self {
        case .container:
            let window = cursor.map { "--since \(ShellQuote.quote($0))" } ?? "--tail \(SSHLogStream.initialLines)"
            return "docker logs --timestamps \(window) -- \(quoted) 2>&1"
        case .service:
            let window = cursor.map { "--after-cursor \(ShellQuote.quote($0))" } ?? "--lines \(SSHLogStream.initialLines)"
            return "journalctl --unit \(quoted) \(window) --output cat --no-pager --show-cursor 2>&1"
        }
    }

    func operatorCommand(lines: Int) -> String {
        let quoted = ShellQuote.quote(name)
        switch self {
        case .container:
            return "docker logs --tail \(max(lines, 0)) -- \(quoted)"
        case .service:
            return "journalctl --unit \(quoted) --lines \(max(lines, 0)) --output cat --no-pager"
        }
    }

    func requireSuccess(_ result: CommandResult) throws {
        guard result.exitCode != 0 else { return }
        switch self {
        case .container:
            try SSHActions.requireDockerSuccess(CommandResult(
                stdout: result.stdout, stderr: result.stderr.isEmpty ? result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : result.stderr,
                exitCode: result.exitCode))
        case .service:
            throw ActionError.commandFailed(exitCode: result.exitCode, stderr: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func parse(_ output: String, after cursor: String?) -> (lines: [String], cursor: String?) {
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            .dropLast(output.hasSuffix("\n") ? 1 : 0)
        switch self {
        case .container:
            var latest: String?
            var result: [String] = []
            for line in lines {
                let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count >= 1, parts[0].count >= 20, parts[0].hasSuffix("Z"), parts[0].first?.isNumber == true else {
                    result.append(line)
                    continue
                }
                let stamp = String(parts[0])
                if let cursor, stamp <= cursor { continue }
                latest = stamp
                result.append(parts.count == 2 ? String(parts[1]) : "")
            }
            return (result, latest)
        case .service:
            var next: String?
            var result: [String] = []
            for line in lines {
                if line.hasPrefix(Self.journalCursorPrefix) {
                    next = String(line.dropFirst(Self.journalCursorPrefix.count))
                } else if line != Self.journalNoEntries {
                    result.append(line)
                }
            }
            return (result, next)
        }
    }
}
