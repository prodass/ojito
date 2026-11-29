import Foundation
import Synchronization
import Testing
@testable import OjitoCore

final class StepRecorder: Sendable {
    private let recorded = Mutex<[OperatorStep]>([])

    var steps: [OperatorStep] { recorded.withLock { $0 } }

    func record(_ step: OperatorStep) {
        recorded.withLock { $0.append(step) }
    }
}

final class AutoApproveSwitch: Sendable {
    private let state: Mutex<Bool>

    init(_ isOn: Bool) {
        state = Mutex(isOn)
    }

    var isOn: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}

@Suite("Operador: ejecutar sin preguntar")
struct AgentsAutoApproveTests {
    private let server = ServerConfig(name: "api-prod", host: "203.0.113.10", port: 22, username: "deployer", auth: .sshAgent)

    private func toolbox(_ approver: ScriptedApprover, executor: FakeOperatorExecutor = FakeOperatorExecutor(), allowsLogs: Bool = true,
                         autoApprove: AutoApproveSwitch, steps: StepRecorder = StepRecorder(), activate: Bool = true) async -> OperatorToolbox {
        let box = OperatorToolbox(
            server: server,
            reader: OperatorReader(snapshot: { "estado" }, history: { "historial" }),
            executor: executor,
            allowsLogs: allowsLogs,
            approvalTimeout: .seconds(5),
            autoApproves: { autoApprove.isOn },
            onStep: { steps.record($0) },
            approver: { await approver.answer($0) }
        )
        if activate { await box.activate() }
        return box
    }

    private func approve(_ toolbox: OperatorToolbox, tool: String, input: [String: JSONValue]) async throws -> [String: JSONValue] {
        let result = await toolbox.call("approve", arguments: [
            "tool_name": .string("mcp__ojito__\(tool)"), "input": .object(input), "tool_use_id": .string("toolu_1"),
        ])
        return try #require(try JSONDecoder().decode(JSONValue.self, from: Data(result.text.utf8)).objectValue)
    }

    @Test func conElTildeApruebaSinPreguntarYQuedaEnElRegistroYEnLosPasos() async throws {
        let approver = ScriptedApprover([])
        let executor = FakeOperatorExecutor(output: "load average: 0.10\n")
        let box = await toolbox(approver, executor: executor, autoApprove: AutoApproveSwitch(true))

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        let first = await box.call("run_command", arguments: ["command": .string("uptime")])
        let second = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(decision == ["behavior": .string("allow"), "updatedInput": .object(["command": .string("uptime")])])
        #expect(approver.requests.isEmpty)
        #expect(first.isError == false)
        #expect(second.isError)
        #expect(executor.calls == ["run uptime"])
        let steps = await box.executedSteps()
        #expect(steps.map(\.request) == [.runCommand("uptime")])
        #expect(steps.map(\.autoApproved) == [true])
    }

    @Test func conElTildeUnaAprobacionVaParaEsePedidoExacto() async throws {
        let executor = FakeOperatorExecutor()
        let box = await toolbox(ScriptedApprover([]), executor: executor, autoApprove: AutoApproveSwitch(true))

        _ = try await approve(box, tool: "container_logs", input: ["name": .string("web"), "lines": .int(5)])
        let otherLines = await box.call("container_logs", arguments: ["name": .string("web"), "lines": .int(50)])
        let otherTool = await box.call("run_command", arguments: ["command": .string("uptime")])
        let exact = await box.call("container_logs", arguments: ["name": .string("web"), "lines": .int(5)])
        let again = await box.call("container_logs", arguments: ["name": .string("web"), "lines": .int(5)])

        #expect(otherLines.isError && otherTool.isError && again.isError)
        #expect(exact.isError == false)
        #expect(executor.calls == ["logs web 5"])
    }

    @Test func conElTildeUnPedidoNoAprobadoNuncaSeEjecuta() async {
        let executor = FakeOperatorExecutor()
        let box = await toolbox(ScriptedApprover([]), executor: executor, autoApprove: AutoApproveSwitch(true))

        let command = await box.call("run_command", arguments: ["command": .string("uptime")])
        let logs = await box.call("service_logs", arguments: ["name": .string("nginx")])

        #expect(command.isError && logs.isError)
        #expect(executor.calls.isEmpty)
        #expect(await box.executedSteps().isEmpty)
    }

    @Test func conElTildeApproveSigueDenegadoSiempre() async throws {
        let approver = ScriptedApprover([])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor, autoApprove: AutoApproveSwitch(true))

        let itself = try await approve(box, tool: "approve", input: ["tool_name": .string("mcp__ojito__run_command"),
                                                                     "input": .object(["command": .string("uptime")])])
        let foreign = await box.call("approve", arguments: ["tool_name": .string("Bash"), "input": .object(["command": .string("ls")])])
        let invisible = try await approve(box, tool: "run_command", input: ["command": .string("ls \u{202E}fdp.exe")])

        #expect(itself["behavior"] == .string("deny"))
        #expect(foreign.text.contains(#""behavior":"deny""#))
        #expect(invisible["behavior"] == .string("deny"))
        #expect(approver.requests.isEmpty)
        #expect(executor.calls.isEmpty)
    }

    @Test func conElTildeYSinLogsPermitidosLosLogsSeDeniegan() async throws {
        let executor = FakeOperatorExecutor()
        let box = await toolbox(ScriptedApprover([]), executor: executor, allowsLogs: false, autoApprove: AutoApproveSwitch(true))

        let decision = try await approve(box, tool: "container_logs", input: ["name": .string("web")])
        let call = await box.call("container_logs", arguments: ["name": .string("web")])

        #expect(decision["behavior"] == .string("deny"))
        #expect(call.isError)
        #expect(executor.calls.isEmpty)
    }

    @Test func conElTildeAntesDeValidarElInitNoApruebaNada() async throws {
        let executor = FakeOperatorExecutor()
        let box = await toolbox(ScriptedApprover([]), executor: executor, autoApprove: AutoApproveSwitch(true), activate: false)

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        await box.activate()
        let call = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(decision["behavior"] == .string("deny"))
        #expect(call.isError)
        #expect(executor.calls.isEmpty)
    }

    @Test func sinElTildePreguntaComoSiempre() async throws {
        let approver = ScriptedApprover([false])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor, autoApprove: AutoApproveSwitch(false))

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        let call = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(decision["behavior"] == .string("deny"))
        #expect(approver.requests.map(\.request) == [.runCommand("uptime")])
        #expect(call.isError)
        #expect(executor.calls.isEmpty)
    }

    @Test func apagarElTildeEnMediaCorridaVuelveAPreguntar() async throws {
        let approver = ScriptedApprover([true])
        let executor = FakeOperatorExecutor()
        let autoApprove = AutoApproveSwitch(true)
        let box = await toolbox(approver, executor: executor, autoApprove: autoApprove)

        _ = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        _ = await box.call("run_command", arguments: ["command": .string("uptime")])
        autoApprove.isOn = false
        _ = try await approve(box, tool: "run_command", input: ["command": .string("df -h")])
        _ = await box.call("run_command", arguments: ["command": .string("df -h")])

        #expect(approver.requests.map(\.request) == [.runCommand("df -h")])
        #expect(await box.executedSteps().map(\.autoApproved) == [true, false])
        #expect(executor.calls == ["run uptime", "run df -h"])
    }

    @Test func porDefectoElOperadorPregunta() async throws {
        let approver = ScriptedApprover([false])
        let box = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "" }, history: { "" }),
                                  executor: FakeOperatorExecutor(), allowsLogs: true, approver: { await approver.answer($0) })
        await box.activate()

        _ = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])

        #expect(approver.requests.count == 1)
    }
}

@Suite("Operador: pasos en vivo")
struct AgentsLiveStepsTests {
    private let server = ServerConfig(name: "api-prod", host: "203.0.113.10", port: 22, username: "deployer", auth: .sshAgent)

    @Test func cadaPasoSeAvisaApenasTerminaConSuSalidaRecortada() async throws {
        let steps = StepRecorder()
        let executor = FakeOperatorExecutor(output: "deployer@203.0.113.10 " + String(repeating: "x", count: 10_000))
        let box = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "" }, history: { "" }), executor: executor,
                                  allowsLogs: true, onStep: { steps.record($0) }, approver: { _ in true })
        await box.activate()

        _ = await box.call("approve", arguments: ["tool_name": .string("mcp__ojito__run_command"), "input": .object(["command": .string("who")])])
        #expect(steps.steps.isEmpty)
        _ = await box.call("run_command", arguments: ["command": .string("who")])

        let first = try #require(steps.steps.first)
        #expect(steps.steps.count == 1)
        #expect(first.request == .runCommand("who"))
        #expect(first.output.utf8.count <= OperatorStep.previewLimit + 8)
        #expect(!first.output.contains("deployer") && !first.output.contains("203.0.113"))
        #expect(await box.executedSteps() == steps.steps)
    }

    @Test func unPasoQueFallaTambienSeAvisa() async throws {
        let steps = StepRecorder()
        let box = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "" }, history: { "" }), executor: FailingOperatorExecutor(),
                                  allowsLogs: true, onStep: { steps.record($0) }, approver: { _ in true })
        await box.activate()

        _ = await box.call("approve", arguments: ["tool_name": .string("mcp__ojito__run_command"), "input": .object(["command": .string("uptime")])])
        _ = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(steps.steps.map(\.failed) == [true])
    }
}

struct FailingOperatorExecutor: OperatorExecutor {
    func logs(_ source: LogSource, lines: Int) async throws -> String {
        throw ActionError.notConnected
    }

    func run(_ command: String) async throws -> OperatorOutput {
        throw ActionError.notConnected
    }
}

@Suite("Operador: límites")
struct AgentsOperatorLimitsTests {
    @Test func losLimitesDelOperadorSonLosNuevos() {
        #expect(SSHOperatorExecutor.timeout == .seconds(120))
        #expect(OperatorToolbox.outputLimit == 128 * 1024)
        #expect(AgentCommand.maxOperatorTurns == 40)
        #expect(AgentRunner.defaultOperatorTimeout == .seconds(30 * 60))
    }

    @Test func elComandoDelOperadorPideCuarentaTurnos() throws {
        let arguments = AgentCommand.operatorArguments(systemPrompt: "P", mcpConfig: "{}")
        let index = try #require(arguments.firstIndex(of: "--max-turns"))

        #expect(arguments[index + 1] == "40")
    }

    @Test func elAgenteVeLosLimitesNuevosEnLaHerramientaYEnElPrompt() async {
        let box = OperatorToolbox(server: ServerConfig(name: "web", host: "203.0.113.10", port: 22, username: "u", auth: .sshAgent),
                                  reader: OperatorReader(snapshot: { "" }, history: { "" }), executor: FakeOperatorExecutor(),
                                  allowsLogs: false, approver: { _ in false })

        let description = await box.tools().first { $0.name == "run_command" }?.description ?? ""

        for text in [description, AgentPrompt.operator, AgentPrompt.conversation] {
            #expect(text.contains("2 min"), "\(text)")
            #expect(text.contains("128 KB"), "\(text)")
            #expect(!text.contains("30 s") && !text.contains("64 KB"), "\(text)")
        }
    }

    @Test func elAvisoDeRecorteNombraElLimiteNuevo() async throws {
        let executor = FakeOperatorExecutor(output: String(repeating: "a", count: 200 * 1024))
        let box = OperatorToolbox(server: ServerConfig(name: "web", host: "203.0.113.10", port: 22, username: "u", auth: .sshAgent),
                                  reader: OperatorReader(snapshot: { "" }, history: { "" }), executor: executor,
                                  allowsLogs: false, approver: { _ in true })
        await box.activate()

        _ = await box.call("approve", arguments: ["tool_name": .string("mcp__ojito__run_command"), "input": .object(["command": .string("cat x")])])
        let call = await box.call("run_command", arguments: ["command": .string("cat x")])

        #expect(call.text.hasSuffix("[salida recortada a 128 KB]"))
        #expect(call.text.utf8.count > 64 * 1024)
        #expect(call.text.utf8.count <= OperatorToolbox.outputLimit + 64)
    }

    @Test func elEnvoltorioRemotoCortaEnElLimiteNuevo() {
        #expect(OperatorShell.wrapped("ls", limit: OperatorToolbox.outputLimit).hasSuffix("head -c \(128 * 1024 + OperatorShell.markerReserve)"))
    }

    @Test func elAnalistaNoCambia() {
        #expect(AgentRunner.defaultTimeout == .seconds(120))
        #expect(AgentRunner.defaultOutputLimit == 1 << 20)
        #expect(AgentCommand.arguments(systemPrompt: "P").contains("--max-turns") == false)
        #expect(AgentPrompt.system.contains("No tenés herramientas"))
    }

    @Test func elTopeDeSalidaDeLaCorridaAlcanzaParaCuarentaSalidasCompletas() {
        #expect(AgentRunner.defaultOperatorOutputLimit >= AgentCommand.maxOperatorTurns * OperatorToolbox.outputLimit * 6)
    }
}

@Suite("Chat del panel en modo operador")
struct AgentsChatOperatorTests {
    private let server = ServerConfig(name: "api-prod", host: "203.0.113.10", port: 22, username: "deployer", auth: .sshAgent)
    private static let operatorInit = #"{"type":"system","subtype":"init","apiKeySource":"none","permissionMode":"default","tools":["mcp__ojito__get_snapshot","mcp__ojito__get_history","mcp__ojito__run_command"],"mcp_servers":[{"name":"ojito","status":"connected"}]}"#
    private static let result = #"{"type":"result","subtype":"success","is_error":false,"result":"{\"findings\":[{\"finding\":\"Uptime normal\",\"evidence\":\"load 0.1\",\"action\":\"\",\"risk\":\"low\",\"command\":\"uptime\"}]}"}"#
    private static let approveAndRun = [
        #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"approve","arguments":{"tool_name":"mcp__ojito__run_command","input":{"command":"uptime"},"tool_use_id":"t1"}}}"#,
        #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"run_command","arguments":{"command":"uptime"}}}"#,
    ]

    private func preferences(claude: URL) -> AgentPreferences {
        var preferences = AgentPreferences(claudePath: claude.path)
        preferences.setEnabled(true, for: server.id)
        return preferences
    }

    private func runner(_ launcher: any AgentLauncher, workspace: URL, claudeHome: URL) -> AgentRunner {
        AgentRunner(launcher: launcher, locator: ClaudeLocator(home: claudeHome, systemCandidates: []), workspace: workspace,
                    environment: AgentCommand.environment(home: "/Users/demo", user: "demo"))
    }

    @Test func elChatCorreComoOperadorConSuPromptYDevuelveRespuestaYPasos() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let steps = StepRecorder()
        let executor = FakeOperatorExecutor(output: "load average: 0.10\n")
        let toolbox = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "estado" }, history: { "historial" }),
                                      executor: executor, allowsLogs: false, onStep: { steps.record($0) }, approver: { _ in true })
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, Self.result], messages: Self.approveAndRun)
        let message = AgentConversation.message(context: "contexto", history: [AgentTurn(question: "¿Y la RAM?", answer: "Bien")],
                                                terminal: nil, question: "¿Cómo está el uptime?", server: server)

        let report = try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
            .investigate(message, for: server.id, preferences: preferences(claude: claude), toolbox: toolbox, systemPrompt: AgentPrompt.conversation)

        let probe = try #require(launcher.probes.first)
        #expect(probe.launch.arguments == AgentCommand.operatorArguments(systemPrompt: AgentPrompt.conversation,
                                                                         mcpConfig: MCPBridge.config(socket: probe.socketPath)))
        #expect(probe.launch.input == AgentCommand.input(message))
        #expect(report.answer == .findings([AgentFinding(finding: "Uptime normal", evidence: "load 0.1", action: "", risk: .low, command: "uptime")]))
        #expect(report.steps.map(\.request) == [.runCommand("uptime")])
        #expect(steps.steps == report.steps)
    }

    @Test func investigarSigueUsandoElPromptDelOperador() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let toolbox = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "" }, history: { "" }),
                                      executor: FakeOperatorExecutor(), allowsLogs: false, approver: { _ in true })
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit, Self.result], messages: [])

        _ = try await runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
            .investigate("contexto", for: server.id, preferences: preferences(claude: claude), toolbox: toolbox)

        let probe = try #require(launcher.probes.first)
        #expect(probe.launch.arguments.contains(AgentPrompt.operator))
    }

    @Test func elPromptDelChatNombraLasHerramientasYConservaLosComandosYLaConversacion() {
        for tool in ["get_snapshot", "get_history", "container_logs", "service_logs", "run_command"] {
            #expect(AgentPrompt.conversation.contains(tool))
        }
        #expect(AgentPrompt.conversation.contains(#""command""#))
        #expect(AgentPrompt.conversation.contains("conversación anterior"))
        #expect(!AgentPrompt.conversation.contains("No tenés herramientas"))
    }

    @Test func detenerCortaAlInstanteYConservaLosPasosYaEjecutados() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let steps = StepRecorder()
        let toolbox = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "" }, history: { "" }),
                                      executor: FakeOperatorExecutor(), allowsLogs: false, onStep: { steps.record($0) }, approver: { _ in true })
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit], messages: Self.approveAndRun, finishes: false)
        let runner = runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
        let prefs = preferences(claude: claude)
        let id = server.id

        let task = Task { try await runner.investigate("contexto", for: id, preferences: prefs, toolbox: toolbox, systemPrompt: AgentPrompt.conversation) }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while steps.steps.isEmpty, clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        let start = clock.now
        task.cancel()

        do {
            _ = try await task.value
            Issue.record("debía cortarse")
        } catch let AgentFailure.interrupted(message, interruptedSteps) {
            #expect(message == AgentFailure.cancelledByUser)
            #expect(interruptedSteps.map(\.request) == [.runCommand("uptime")])
        }
        #expect(clock.now - start < .seconds(2))
    }

    @Test func detenerConUnaAprobacionPendienteNoEsperaElPlazo() async throws {
        let dir = try TemporaryDirectory()
        let short = try ShortDirectory()
        let claude = try dir.executable("bin/claude")
        let approver = ScriptedApprover([nil])
        let toolbox = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "" }, history: { "" }),
                                      executor: FakeOperatorExecutor(), allowsLogs: false, approver: { await approver.answer($0) })
        let launcher = SocketProbingLauncher(lines: [Self.operatorInit], messages: Array(Self.approveAndRun.prefix(2)), finishes: false)
        let runner = runner(launcher, workspace: short.url.appending(path: "agent"), claudeHome: dir.url)
        let prefs = preferences(claude: claude)
        let id = server.id

        let task = Task { try await runner.investigate("contexto", for: id, preferences: prefs, toolbox: toolbox) }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while approver.requests.isEmpty, clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        let start = clock.now
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(clock.now - start < .seconds(2))
    }

    @Test func elMensajeDeDetenerEsElDeLaCorrida() {
        #expect(AgentFailure.cancelledByUser == "Detuviste la corrida.")
    }
}

@Suite("AgentPreferences: ejecutar sin preguntar")
struct AgentsAutoApprovePreferencesTests {
    @Test func estaApagadoPorDefectoYEsPorServidor() {
        let first = UUID()
        let second = UUID()
        var preferences = AgentPreferences()
        preferences.setEnabled(true, for: first)
        preferences.setEnabled(true, for: second)

        #expect(!preferences.runsWithoutAsking(first))
        preferences.setRunsWithoutAsking(true, for: first)

        #expect(preferences.runsWithoutAsking(first))
        #expect(!preferences.runsWithoutAsking(second))
        preferences.setRunsWithoutAsking(false, for: first)
        #expect(!preferences.runsWithoutAsking(first))
    }

    @Test func soloValeConElAgenteHabilitadoYApagarloLoSaca() {
        let id = UUID()
        var preferences = AgentPreferences()

        preferences.setRunsWithoutAsking(true, for: id)
        #expect(!preferences.runsWithoutAsking(id))
        preferences.setEnabled(true, for: id)
        preferences.setRunsWithoutAsking(true, for: id)
        preferences.setEnabled(false, for: id)
        preferences.setEnabled(true, for: id)

        #expect(!preferences.runsWithoutAsking(id))
    }

    @Test func seGuardaYSeRecupera() throws {
        let id = UUID()
        var preferences = AgentPreferences()
        preferences.setEnabled(true, for: id)
        preferences.setRunsWithoutAsking(true, for: id)

        let decoded = AgentPreferences.decoded(from: try JSONEncoder().encode(preferences))

        #expect(decoded == preferences)
        #expect(decoded.runsWithoutAsking(id))
    }

    @Test func unasPreferenciasViejasSinElCampoLoDejanApagado() {
        let id = UUID()
        let legacy = Data(#"{"enabledServers":["\#(id.uuidString)"],"claudePath":"/x","acceptedDisclosureVersion":2,"allowsLogs":true}"#.utf8)

        let preferences = AgentPreferences.decoded(from: legacy)

        #expect(preferences.isEnabled(id))
        #expect(preferences.claudePath == "/x")
        #expect(preferences.allowsLogs)
        #expect(!preferences.runsWithoutAsking(id))
    }

    @Test func elAvisoDeDatosAceptadoAntesDeQueElChatEjecuteSeVuelveAMostrar() {
        let legacy = Data(#"{"enabledServers":[],"acceptedDisclosureVersion":2}"#.utf8)

        #expect(AgentPreferences.disclosureVersion == 3)
        #expect(AgentPreferences.decoded(from: legacy).acceptedDisclosure == false)
    }
}
