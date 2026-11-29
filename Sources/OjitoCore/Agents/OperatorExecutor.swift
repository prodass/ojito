import Foundation

public protocol OperatorExecutor: Sendable {
    func logs(_ source: LogSource, lines: Int) async throws -> String
    func run(_ command: String) async throws -> OperatorOutput
}

public struct SSHOperatorExecutor: OperatorExecutor {
    public static let timeout: Duration = .seconds(120)

    private let pool: SSHConnectionPool
    private let server: ServerConfig

    public init(pool: SSHConnectionPool, server: ServerConfig) {
        self.pool = pool
        self.server = server
    }

    public func logs(_ source: LogSource, lines: Int) async throws -> String {
        let output = try await run(source.operatorCommand(lines: lines))
        if let exitCode = output.exitCode {
            try source.requireSuccess(CommandResult(stdout: output.text, stderr: "", exitCode: exitCode))
        }
        switch source {
        case .container:
            return output.text
        case .service:
            return source.parse(output.text, after: nil).lines.joined(separator: "\n")
        }
    }

    public func run(_ command: String) async throws -> OperatorOutput {
        let result = try await remote(OperatorShell.wrapped(command, limit: OperatorToolbox.outputLimit))
        return OperatorShell.parse(result.stdout)
    }

    private func remote(_ command: String) async throws -> CommandResult {
        do {
            return try await pool.run(command, on: server, timeout: Self.timeout)
        } catch {
            throw LiveError.mapped(error)
        }
    }
}

public struct DemoOperatorExecutor: OperatorExecutor {
    public init() {}

    public func logs(_ source: LogSource, lines: Int) async throws -> String {
        try await MockMetricsSource().containerLogs(source.name, lines: lines, on: MockMetricsSource.servers[0])
    }

    public func run(_ command: String) async throws -> OperatorOutput {
        OperatorOutput(text: "Modo demo: Ojito no ejecutó el comando y devuelve este texto fijo.\n", exitCode: nil)
    }
}

enum OperatorShell {
    static let marker = "__OJITO_EXIT__:"
    static let markerReserve = 64

    static func wrapped(_ command: String, limit: Int) -> String {
        "{ sh -c \(ShellQuote.quote(command)) </dev/null 2>&1; printf '\\n\(marker)%s\\n' \"$?\"; } | head -c \(limit + markerReserve)"
    }

    static func parse(_ stdout: String) -> OperatorOutput {
        guard stdout.hasSuffix("\n"), let start = stdout.range(of: "\n" + marker, options: .backwards) else {
            return OperatorOutput(text: stdout, exitCode: nil)
        }
        let code = stdout[start.upperBound...].trimmingCharacters(in: .newlines)
        guard let exitCode = Int(code) else { return OperatorOutput(text: stdout, exitCode: nil) }
        return OperatorOutput(text: String(stdout[..<start.lowerBound]), exitCode: exitCode)
    }
}
