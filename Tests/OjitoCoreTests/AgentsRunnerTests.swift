import Foundation
import Synchronization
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

final class SocketProbingLauncher: AgentLauncher {
    struct Probe: Sendable {
        var launch: AgentLaunch
        var socketPath: String
        var socketMode: Int?
        var responses: [String]
    }

    private let lines: [String]
    private let messages: [String]
    private let finishes: Bool
    private let recorded = Recorded()

    final class Recorded: Sendable {
        private let probes = Mutex<[Probe]>([])
        func append(_ probe: Probe) { probes.withLock { $0.append(probe) } }
        func setResponses(_ responses: [String]) { probes.withLock { $0[$0.count - 1].responses = responses } }
        var all: [Probe] { probes.withLock { $0 } }
    }

    init(lines: [String], messages: [String], finishes: Bool = true) {
        self.lines = lines
        self.messages = messages
        self.finishes = finishes
    }

    var probes: [Probe] { recorded.all }

    func launch(_ launch: AgentLaunch) throws -> any AgentProcess {
        let index = try #require(launch.arguments.firstIndex(of: "--mcp-config"))
        let config = try JSONDecoder().decode(JSONValue.self, from: Data(launch.arguments[index + 1].utf8))
        let args = try #require(config.objectValue?["mcpServers"]?.objectValue?["ojito"]?.objectValue?["args"]?.arrayValue)
        let path = try #require(args.last?.stringValue)
        let mode = (try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int
        let client = try SocketClient(path: path)
        let (output, continuation) = AsyncStream.makeStream(of: Data.self)
        let messages = messages
        let lines = lines
        let finishes = finishes
        let recorded = recorded
        recorded.append(Probe(launch: launch, socketPath: path, socketMode: mode, responses: []))
        DispatchQueue.global().async {
            if let first = lines.first { continuation.yield(Data((first + "\n").utf8)) }
            for _ in 0..<100 {
                client.send(#"{"jsonrpc":"2.0","id":99,"method":"tools/call","params":{"name":"get_snapshot"}}"# + "\n")
                guard client.readLineBlocking()?.contains(#""isError":true"#) == true else { break }
                usleep(20_000)
            }
            var responses: [String] = []
            for message in messages {
                client.send(message + "\n")
                responses.append(client.readLineBlocking() ?? "")
            }
            recorded.setResponses(responses)
            for line in lines.dropFirst() { continuation.yield(Data((line + "\n").utf8)) }
            if finishes { continuation.finish() }
        }
        return StreamedAgentProcess(output: output)
    }
}

struct StreamedAgentProcess: AgentProcess {
    let output: AsyncStream<Data>

    func terminate() {}

    func exit() async -> AgentExit {
        AgentExit(status: 0, stderr: "")
    }
}

@Suite("AgentRunner en modo operador")
struct AgentsRunnerOperatorTests {
    private let server = ServerConfig(name: "api-prod", host: "203.0.113.10", port: 22, username: "deployer", auth: .sshAgent)
    private static let operatorInit = #"{"type":"system","subtype":"init","apiKeySource":"none","permissionMode":"default","tools":["mcp__ojito__get_snapshot","mcp__ojito__get_history","mcp__ojito__run_command"],"mcp_servers":[{"name":"ojito","status":"connected"}]}"#
    private static let result = #"{"type":"result","subtype":"success","is_error":false,"result":"{\"findings\":[{\"finding\":\"Uptime normal\",\"evidence\":\"load 0.1\",\"action\":\"\",\"risk\":\"low\"}]}"}"#

    private func preferences(claude: URL) -> AgentPreferences {
        var preferences = AgentPreferences(claudePath: claude.path)
        preferences.setEnabled(true, for: server.id)
        return preferences
    }

    private func toolbox(executor: FakeOperatorExecutor) -> OperatorToolbox {
        OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "estado" }, history: { "historial" }),
                        executor: executor, allowsLogs: false, approver: { _ in true })
    }

    private func runner(_ launcher: any AgentLauncher, workspace: URL, claudeHome: URL) -> AgentRunner {
        AgentRunner(launcher: launcher, locator: ClaudeLocator(home: claudeHome, systemCandidates: []), workspace: workspace,
                    environment: AgentCommand.environment(home: "/Users/demo", user: "demo"))
    }

    @Test func lanzaElOperadorConMCPPorSocketYDevuelveRespuestaYPasos() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let workspace = short.url.appending(path: "agent")
        let executor = FakeOperatorExecutor(output: "load average: 0.10\n")
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, Self.result], messages: [
            #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#,
            #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"approve","arguments":{"tool_name":"mcp__ojito__run_command","input":{"command":"uptime"},"tool_use_id":"t1"}}}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"run_command","arguments":{"command":"uptime"}}}"#,
        ])

        let report = try await runner(launcher, workspace: workspace, claudeHome: dir.url)
            .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: executor))

        let probe = try #require(launcher.probes.first)
        #expect(probe.launch.arguments == AgentCommand.operatorArguments(systemPrompt: AgentPrompt.operator, mcpConfig: MCPBridge.config(socket: probe.socketPath)))
        #expect(probe.launch.input == AgentCommand.input("contexto"))
        #expect(URL(filePath: probe.socketPath).deletingLastPathComponent().path == workspace.path)
        #expect(probe.socketMode == 0o600)
        #expect(probe.responses[1].contains(#"\"behavior\":\"allow\""#))
        #expect(probe.responses[2].contains("load average: 0.10"))
        #expect(!FileManager.default.fileExists(atPath: probe.socketPath))
        #expect(report.answer == .findings([AgentFinding(finding: "Uptime normal", evidence: "load 0.1", action: "", risk: .low)]))
        #expect(report.steps.map(\.request) == [.runCommand("uptime")])
        #expect(executor.calls == ["run uptime"])
    }

    @Test func unInitDeAnalistaFrenaAlOperadorYBorraElSocket() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let analystInit = String(decoding: try #require(try AgentFixture.lines("success").first), as: UTF8.self)
        let launcher = SocketProbingLauncher(lines: [analystInit, Self.result], messages: [])

        await #expect(throws: AgentFailure.notIsolated("tiene servidores MCP ajenos")) {
            try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
                .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: FakeOperatorExecutor()))
        }
        let probe = try #require(launcher.probes.first)
        #expect(!FileManager.default.fileExists(atPath: probe.socketPath))
    }

    @Test func unInitConHerramientasAjenasFrenaAlOperador() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let inherited = Self.operatorInit.replacingOccurrences(of: #""mcp__ojito__run_command""#, with: #""mcp__ojito__run_command","Bash""#)
        let launcher = SocketProbingLauncher(lines: [inherited, Self.result], messages: [])

        await #expect(throws: AgentFailure.notIsolated("tiene herramientas fuera de Ojito")) {
            try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
                .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: FakeOperatorExecutor()))
        }
    }

    @Test func alArrancarBorraSocketsHuerfanosDeCorridasAnteriores() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let workspace = short.url.appending(path: "agent")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let orphan = workspace.appending(path: "mcp-0rphan00.sock").path
        makeOrphanSocket(at: orphan)
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, Self.result], messages: [])

        _ = try await runner(launcher, workspace: workspace, claudeHome: dir.url)
            .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: FakeOperatorExecutor()))

        #expect(!FileManager.default.fileExists(atPath: orphan))
    }

    private static let maxTurns = #"{"type":"result","subtype":"error_max_turns","is_error":true,"result":"sin turnos"}"#
    private static let approveAndRun = [
        #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"approve","arguments":{"tool_name":"mcp__ojito__run_command","input":{"command":"uptime"},"tool_use_id":"t1"}}}"#,
        #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"run_command","arguments":{"command":"uptime"}}}"#,
    ]

    @Test func siLaCorridaFallaConservaLosPasosYaEjecutados() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let executor = FakeOperatorExecutor(output: "load average: 0.10\n")
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, Self.maxTurns], messages: Self.approveAndRun)

        do {
            _ = try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
                .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: executor))
            Issue.record("debía fallar")
        } catch let AgentFailure.interrupted(message, steps) {
            #expect(steps.map(\.request) == [.runCommand("uptime")])
            #expect(message == AgentFailure.cliError(subtype: "error_max_turns", status: nil, message: "sin turnos").errorDescription)
        }
    }

    @Test func siNoSeEjecutoNadaElErrorOriginalSePropagaSinEnvolver() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, Self.maxTurns], messages: [])

        await #expect(throws: AgentFailure.cliError(subtype: "error_max_turns", status: nil, message: "sin turnos")) {
            try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
                .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: FakeOperatorExecutor()))
        }
    }

    @Test func elOperadorAceptaMasSalidaQueElAnalista() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let padding = #"{"type":"user","pad":""# + String(repeating: "a", count: AgentRunner.defaultOutputLimit + 1024) + #""}"#
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, padding, Self.result], messages: [])

        let report = try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
            .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: FakeOperatorExecutor()))

        #expect(AgentRunner.defaultOperatorOutputLimit > AgentRunner.defaultOutputLimit)
        #expect(AgentRunner.defaultOutputLimit == 1 << 20)
        #expect(report.answer == .findings([AgentFinding(finding: "Uptime normal", evidence: "load 0.1", action: "", risk: .low)]))
    }

    @Test func elOperadorTambienCortaAlPasarSuPropioLimite() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let padding = #"{"type":"user","pad":""# + String(repeating: "a", count: 4096) + #""}"#
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, padding, Self.result], messages: [])
        let limited = AgentRunner(launcher: launcher, locator: ClaudeLocator(home: dir.url, systemCandidates: []),
                                  workspace: short.url.appending(path: "agent"),
                                  environment: AgentCommand.environment(home: "/Users/demo", user: "demo"), operatorOutputLimit: 3000)

        await #expect(throws: AgentFailure.outputTooLarge) {
            try await limited.investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox(executor: FakeOperatorExecutor()))
        }
    }

    @Test func elOperadorTambienRespetaElOptInPorServidor() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let launcher = SocketProbingLauncher(lines: [], messages: [])

        await #expect(throws: AgentFailure.serverNotEnabled) {
            try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
                .investigate("contexto", for: server.id, preferences: AgentPreferences(claudePath: claude.path), toolbox: toolbox(executor: FakeOperatorExecutor()))
        }
        #expect(launcher.probes.isEmpty)
    }
}
