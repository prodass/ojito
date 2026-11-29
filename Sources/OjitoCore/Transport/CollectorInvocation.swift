import Foundation

public enum CollectorInvocation {
    public enum ScriptError: Error, Sendable {
        case missingResource
    }

    public static func command(mode: PollMode, services: [String]) -> String {
        let modeArgument = switch mode {
        case .light: "light"
        case .full: "full"
        }
        return "sh -s -- " + ShellQuote.join([modeArgument] + services)
    }

    private static let loadedScript = Result { try String(contentsOf: scriptURL(), encoding: .utf8) }

    public static func script() throws -> String {
        try loadedScript.get()
    }

    static func scriptURL() throws -> URL {
        guard let url = Bundle.module.url(forResource: "collector", withExtension: "sh") else {
            throw ScriptError.missingResource
        }
        return url
    }
}

extension SSHConnectionPool {
    public func runCollector(_ mode: PollMode, on server: ServerConfig, timeout: Duration = .seconds(5)) async throws -> CommandResult {
        try await run(
            CollectorInvocation.command(mode: mode, services: server.monitoredServices),
            stdin: try CollectorInvocation.script(),
            on: server,
            timeout: timeout
        )
    }
}
