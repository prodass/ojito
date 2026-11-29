import Foundation

public enum CollectorInvocation {
    public enum ScriptError: Error, Sendable {
        case missingResource
    }

    public static let defaultSections: Set<MetricSection> = [.core, .disk, .os, .docker, .restarts, .services]

    public static func command(sections: Set<MetricSection>, services: [String], recorder: RecorderQuery = .init()) -> String {
        let list = MetricSection.allCases.filter(sections.contains).map(\.rawValue).joined(separator: ",")
        var environment = ["OJITO_SECTIONS=" + list]
        if sections.contains(.recorder) {
            environment += [
                "OJITO_RECORDER_SINCE=\(recorder.since)",
                "OJITO_RECORDER_DAY=\(recorder.utcDay)",
                "OJITO_RECORDER_MAX=\(recorder.limit)",
            ]
            if recorder.checksCron { environment.append("OJITO_RECORDER_CRON=1") }
        }
        return "env " + ShellQuote.join(environment) + " sh -s --" + services.map { " " + ShellQuote.quote($0) }.joined()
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
    public func runCollector(
        _ sections: Set<MetricSection> = CollectorInvocation.defaultSections,
        on server: ServerConfig,
        timeout: Duration = .seconds(5),
        ignoringBackoff: Bool = false,
        recorder: RecorderQuery = .init()
    ) async throws -> CommandResult {
        try await run(
            CollectorInvocation.command(sections: sections, services: server.monitoredServices, recorder: recorder),
            stdin: try CollectorInvocation.script(),
            on: server,
            timeout: timeout,
            ignoringBackoff: ignoringBackoff
        )
    }
}
