import Foundation
import Testing
@testable import OjitoCore

@Suite("AgentRunner")
struct AgentsRunnerTests {
    private let serverID = UUID()

    private func preferences(enabled: Bool = true, claudePath: String?) -> AgentPreferences {
        var preferences = AgentPreferences()
        preferences.claudePath = claudePath
        preferences.setEnabled(enabled, for: serverID)
        return preferences
    }

    private func runner(_ launcher: FakeAgentLauncher, dir: borrowing TemporaryDirectory,
                        timeout: Duration = .seconds(5), outputLimit: Int = 1 << 20) -> AgentRunner {
        AgentRunner(
            launcher: launcher,
            locator: ClaudeLocator(home: dir.url.appending(path: "home"), systemCandidates: []),
            workspace: dir.url.appending(path: "support/agent"),
            environment: AgentCommand.environment(home: "/Users/demo", user: "demo"),
            timeout: timeout,
            outputLimit: outputLimit
        )
    }

    @Test func conElServidorSinHabilitarNoLanzaNada() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("success")))

        await #expect(throws: AgentFailure.serverNotEnabled) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(enabled: false, claudePath: claude.path))
        }
        #expect(launcher.launches.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: dir.url.appending(path: "support/agent").path))
    }

    @Test func sinClaudeNoLanzaNada() async throws {
        let dir = try TemporaryDirectory()
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: []))

        await #expect(throws: AgentFailure.claudeNotFound) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: nil))
        }
        #expect(launcher.launches.isEmpty)
    }

    @Test func conUnaRutaElegidaInvalidaAvisaYNoLanzaNada() async throws {
        let dir = try TemporaryDirectory()
        try dir.executable("home/.local/bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: []))
        let missing = dir.url.appending(path: "no-existe").path

        await #expect(throws: AgentFailure.claudePathInvalid(missing)) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: missing))
        }
        #expect(launcher.launches.isEmpty)
    }

    @Test func lanzaElComandoAisladoConEntornoMinimoYCwdFijo() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("success").map { $0 + Data("\n".utf8) }))

        _ = try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))

        let launch = try #require(launcher.launches.first)
        let workspace = dir.url.appending(path: "support/agent")
        let permissions = try FileManager.default.attributesOfItem(atPath: workspace.path)[.posixPermissions] as? Int
        #expect(launcher.launches.count == 1)
        #expect(launch.executable.path == claude.resolvingSymlinksInPath().path)
        #expect(launch.arguments == AgentCommand.arguments(systemPrompt: AgentPrompt.system))
        #expect(launch.environment == AgentCommand.environment(home: "/Users/demo", user: "demo"))
        #expect(launch.workingDirectory == workspace)
        #expect(launch.input == AgentCommand.input("contexto"))
        #expect(permissions == 0o700)
    }

    @Test func elCwdExistenteSeAjustaA700() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let workspace = dir.url.appending(path: "support/agent")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("success").map { $0 + Data("\n".utf8) }))

        _ = try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))

        #expect(try FileManager.default.attributesOfItem(atPath: workspace.path)[.posixPermissions] as? Int == 0o700)
    }

    @Test func devuelveElReporteAunqueLlegueEnPedazos() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let whole = try AgentFixture.data("success")
        let chunks = stride(from: 0, to: whole.count, by: 37).map { Data(whole[$0..<min($0 + 37, whole.count)]) }
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: chunks))

        let answer = try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))

        #expect(answer == .findings([AgentFinding(
            finding: "El disco raíz está casi lleno", evidence: "/ al 92 %",
            action: "Limpiá imágenes viejas con docker image prune", risk: .medium
        )]))
    }

    @Test func unaAPIKeyTerminaElProcesoConErrorClaro() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("apikey").map { $0 + Data("\n".utf8) }))

        await #expect(throws: AgentFailure.apiKeyDetected) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
        #expect(launcher.terminateCount >= 1)
    }

    @Test func unInitConHerramientasHeredadasTerminaElProceso() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("inherited").map { $0 + Data("\n".utf8) }))

        await #expect(throws: AgentFailure.self) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
        #expect(launcher.terminateCount >= 1)
    }

    @Test func unResultSinInitPrevioFallaCerrado() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let result = try #require(try AgentFixture.lines("success").last)
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: [result + Data("\n".utf8)]))

        await #expect(throws: AgentFailure.notIsolated("no llegó el init")) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
        #expect(launcher.terminateCount >= 1)
    }

    @Test func unErrorDelCLIDevuelveSusCampos() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("error").map { $0 + Data("\n".utf8) }))

        await #expect(throws: AgentFailure.cliError(subtype: "error_during_execution", status: 500, message: "API Error: 500 Internal server error")) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
    }

    @Test func elLimiteDeLaSuscripcionSeInformaAparte() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: try AgentFixture.lines("limit").map { $0 + Data("\n".utf8) }))

        await #expect(throws: AgentFailure.subscriptionLimit) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
    }

    @Test func sinResultUsaElExitCodeYStderr() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let process = FakeAgentProcess(chunks: [], status: 1, stderr: "Invalid API key · Please run /login\n")
        let launcher = FakeAgentLauncher(process: process)

        await #expect(throws: AgentFailure.exited(code: 1, detail: "Invalid API key · Please run /login")) {
            try await runner(launcher, dir: dir).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
    }

    @Test func elTimeoutTerminaElProceso() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let init_ = try #require(try AgentFixture.lines("success").first)
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: [init_ + Data("\n".utf8)], finishes: false))

        await #expect(throws: AgentFailure.timedOut) {
            try await runner(launcher, dir: dir, timeout: .milliseconds(50)).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
        #expect(launcher.terminateCount >= 1)
    }

    @Test func cancelarTerminaElProceso() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: [], finishes: false))
        let runner = runner(launcher, dir: dir)
        let prefs = preferences(claudePath: claude.path)
        let id = serverID

        let task = Task { try await runner.analyze("contexto", for: id, preferences: prefs) }
        while launcher.launches.isEmpty { await Task.yield() }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(launcher.terminateCount >= 1)
    }

    @Test func laSalidaQueSuperaElLimiteTerminaElProceso() async throws {
        let dir = try TemporaryDirectory()
        let claude = try dir.executable("bin/claude")
        let big = Data(repeating: 0x61, count: 4096)
        let launcher = FakeAgentLauncher(process: FakeAgentProcess(chunks: [big, big], finishes: false))

        await #expect(throws: AgentFailure.outputTooLarge) {
            try await runner(launcher, dir: dir, outputLimit: 6000).analyze("contexto", for: serverID, preferences: preferences(claudePath: claude.path))
        }
        #expect(launcher.terminateCount >= 1)
    }
}
