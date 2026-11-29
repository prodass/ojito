import Foundation
import Synchronization
import Testing
@testable import OjitoCore

final class FakeOperatorExecutor: OperatorExecutor {
    private let recorded = Mutex<[String]>([])
    private let output: String

    init(output: String = "ok\n") {
        self.output = output
    }

    var calls: [String] { recorded.withLock { $0 } }

    func logs(_ source: LogSource, lines: Int) async throws -> String {
        recorded.withLock { $0.append("logs \(source.name) \(lines)") }
        return output
    }

    func run(_ command: String) async throws -> OperatorOutput {
        recorded.withLock { $0.append("run \(command)") }
        return OperatorOutput(text: output, exitCode: 0)
    }
}

final class ScriptedApprover: Sendable {
    private let answers: Mutex<[Bool?]>
    private let asked = Mutex<[OperatorApproval]>([])

    init(_ answers: [Bool?]) {
        self.answers = Mutex(answers)
    }

    var requests: [OperatorApproval] { asked.withLock { $0 } }

    func answer(_ approval: OperatorApproval) async -> Bool {
        asked.withLock { $0.append(approval) }
        let next = answers.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        guard let next else {
            try? await Task.sleep(for: .seconds(60))
            return true
        }
        return next
    }
}

@Suite("Operador: herramientas y aprobación")
struct AgentsOperatorToolboxTests {
    private let server = ServerConfig(name: "api-prod", host: "203.0.113.10", port: 22, username: "deployer", auth: .sshAgent)

    private func toolbox(_ approver: ScriptedApprover, executor: FakeOperatorExecutor = FakeOperatorExecutor(),
                         allowsLogs: Bool = true, timeout: Duration = .seconds(5)) async -> OperatorToolbox {
        let box = OperatorToolbox(
            server: server,
            reader: OperatorReader(snapshot: { "Servidor: api-prod en 203.0.113.10" }, history: { "Historial: CPU máx 90 %" }),
            executor: executor,
            allowsLogs: allowsLogs,
            approvalTimeout: timeout,
            approver: { await approver.answer($0) }
        )
        await box.activate()
        return box
    }

    private func approve(_ toolbox: OperatorToolbox, tool: String, input: [String: JSONValue]) async throws -> [String: JSONValue] {
        let result = await toolbox.call("approve", arguments: [
            "tool_name": .string("mcp__ojito__\(tool)"), "input": .object(input), "tool_use_id": .string("toolu_1"),
        ])
        #expect(result.isError == false)
        return try #require(try JSONDecoder().decode(JSONValue.self, from: Data(result.text.utf8)).objectValue)
    }

    @Test func listaLasHerramientasConApproveYSinParametroDeServidor() async {
        let tools = await toolbox(ScriptedApprover([])).tools()

        #expect(Set(tools.map(\.name)) == ["get_snapshot", "get_history", "container_logs", "service_logs", "run_command", "approve"])
        for tool in tools {
            #expect(tool.inputSchema.objectValue?["properties"]?.objectValue?["server"] == nil)
        }
    }

    @Test func sinPermisoDeLogsNoListaNiAceptaLogs() async throws {
        let approver = ScriptedApprover([true])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor, allowsLogs: false)

        let names = await box.tools().map(\.name)
        let decision = try await approve(box, tool: "container_logs", input: ["name": .string("web")])
        let call = await box.call("container_logs", arguments: ["name": .string("web")])

        #expect(!names.contains("container_logs") && !names.contains("service_logs"))
        #expect(decision["behavior"] == .string("deny"))
        #expect(call.isError)
        #expect(approver.requests.isEmpty)
        #expect(executor.calls.isEmpty)
    }

    @Test func lecturaSinAprobacion() async {
        let approver = ScriptedApprover([])
        let box = await toolbox(approver)

        let snapshot = await box.call("get_snapshot", arguments: [:])
        let history = await box.call("get_history", arguments: [:])

        #expect(snapshot == MCPToolResult(text: "Servidor: api-prod en [oculto]", isError: false))
        #expect(history.text == "Historial: CPU máx 90 %")
        #expect(approver.requests.isEmpty)
    }

    @Test func permitirUnaVezDevuelveElInputYEjecutaUnaSolaVez() async throws {
        let approver = ScriptedApprover([true])
        let executor = FakeOperatorExecutor(output: "load average: 0.10\n")
        let box = await toolbox(approver, executor: executor)

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        let first = await box.call("run_command", arguments: ["command": .string("uptime")])
        let second = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(decision == ["behavior": .string("allow"), "updatedInput": .object(["command": .string("uptime")])])
        #expect(approver.requests.map(\.request) == [.runCommand("uptime")])
        #expect(approver.requests.first?.serverName == "api-prod")
        #expect(approver.requests.first?.detail == "uptime")
        #expect(first.isError == false)
        #expect(first.text.contains("load average: 0.10"))
        #expect(second.isError)
        #expect(executor.calls == ["run uptime"])
        #expect(await box.executedSteps().map(\.request) == [.runCommand("uptime")])
    }

    @Test func denegarNoEjecuta() async throws {
        let approver = ScriptedApprover([false])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor)

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("rm -rf /tmp/x")])
        let call = await box.call("run_command", arguments: ["command": .string("rm -rf /tmp/x")])

        #expect(decision["behavior"] == .string("deny"))
        #expect(decision["message"]?.stringValue?.isEmpty == false)
        #expect(call.isError)
        #expect(executor.calls.isEmpty)
    }

    @Test func sinRespuestaSeDeniegaAlVencerElPlazo() async throws {
        let approver = ScriptedApprover([nil])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor, timeout: .milliseconds(50))
        let clock = ContinuousClock()
        let start = clock.now

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])

        #expect(decision["behavior"] == .string("deny"))
        #expect(clock.now - start < .seconds(5))
        #expect(await box.call("run_command", arguments: ["command": .string("uptime")]).isError)
        #expect(executor.calls.isEmpty)
    }

    @Test func antesDeValidarElInitNoApruebaNiEjecutaNada() async throws {
        let approver = ScriptedApprover([true])
        let executor = FakeOperatorExecutor()
        let box = OperatorToolbox(server: server, reader: OperatorReader(snapshot: { "estado" }, history: { "historial" }),
                                  executor: executor, allowsLogs: true, approver: { await approver.answer($0) })

        let decision = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        let snapshot = await box.call("get_snapshot", arguments: [:])
        let tools = await box.tools()

        #expect(decision["behavior"] == .string("deny"))
        #expect(snapshot.isError)
        #expect(!tools.isEmpty)
        #expect(approver.requests.isEmpty)
        #expect(executor.calls.isEmpty)
    }

    @Test func elPlazoPorDefectoEsDeCincoMinutos() {
        #expect(OperatorToolbox.defaultApprovalTimeout == .seconds(300))
    }

    @Test func runCommandSinAprobacionPreviaSeRechaza() async {
        let executor = FakeOperatorExecutor()
        let box = await toolbox(ScriptedApprover([]), executor: executor)

        let call = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(call.isError)
        #expect(executor.calls.isEmpty)
    }

    @Test func unComandoDistintoAlAprobadoSeRechaza() async throws {
        let executor = FakeOperatorExecutor()
        let box = await toolbox(ScriptedApprover([true]), executor: executor)

        _ = try await approve(box, tool: "run_command", input: ["command": .string("uptime")])
        let other = await box.call("run_command", arguments: ["command": .string("uptime; reboot")])
        let approved = await box.call("run_command", arguments: ["command": .string("uptime")])

        #expect(other.isError)
        #expect(approved.isError == false)
        #expect(executor.calls == ["run uptime"])
    }

    @Test func losLogsTambienNecesitanAprobacionYQuedanAcotados() async throws {
        let executor = FakeOperatorExecutor()
        let approver = ScriptedApprover([true, true])
        let box = await toolbox(approver, executor: executor)

        let unapproved = await box.call("service_logs", arguments: ["name": .string("nginx")])
        _ = try await approve(box, tool: "container_logs", input: ["name": .string("web"), "lines": .int(5000)])
        let logs = await box.call("container_logs", arguments: ["name": .string("web"), "lines": .int(5000)])
        _ = try await approve(box, tool: "service_logs", input: ["name": .string("nginx")])
        _ = await box.call("service_logs", arguments: ["name": .string("nginx")])

        #expect(unapproved.isError)
        #expect(logs.isError == false)
        #expect(executor.calls == ["logs web \(OperatorRequest.maxLogLines)", "logs nginx \(OperatorRequest.defaultLogLines)"])
        #expect(approver.requests.first?.detail.contains("web") == true)
    }

    @Test func approveNoPuedeAprobarseASiMismoNiPreguntaAlUsuario() async throws {
        let approver = ScriptedApprover([true])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor)

        let decision = try await approve(box, tool: "approve", input: ["tool_name": .string("mcp__ojito__run_command"), "input": .object(["command": .string("uptime")])])
        let call = await box.call("approve", arguments: [:])

        #expect(decision["behavior"]?.stringValue == "deny")
        #expect(approver.requests.isEmpty)
        #expect(try #require(try JSONDecoder().decode(JSONValue.self, from: Data(call.text.utf8)).objectValue)["behavior"]?.stringValue == "deny")
        #expect(executor.calls.isEmpty)
    }

    @Test func unaAprobacionDeLogsNoSirveParaUnPedidoConOtrosParametros() async throws {
        let approver = ScriptedApprover([true])
        let executor = FakeOperatorExecutor()
        let box = await toolbox(approver, executor: executor)

        _ = try await approve(box, tool: "container_logs", input: ["name": .string("web"), "lines": .int(5)])
        let otherLines = await box.call("container_logs", arguments: ["name": .string("web"), "lines": .int(50)])
        let otherName = await box.call("container_logs", arguments: ["name": .string("db"), "lines": .int(5)])
        let otherTool = await box.call("service_logs", arguments: ["name": .string("web"), "lines": .int(5)])
        let exact = await box.call("container_logs", arguments: ["name": .string("web"), "lines": .int(5)])

        #expect(otherLines.isError && otherName.isError && otherTool.isError)
        #expect(exact.isError == false)
        #expect(executor.calls == ["logs web 5"])
    }

    @Test func unComandoConCaracteresInvisiblesSeDeniegaSinPreguntar() async throws {
        let approver = ScriptedApprover([true, true, true])
        let box = await toolbox(approver)

        for command in ["ls \u{202E}fdp.exe", "uptime\r rm -rf /", "echo \u{200B}hola", "ls \u{1B}[2K"] {
            let decision = try await approve(box, tool: "run_command", input: ["command": .string(command)])
            #expect(decision["behavior"] == .string("deny"), "\(command.debugDescription)")
        }
        let multiline = try await approve(box, tool: "run_command", input: ["command": .string("df -h\n\tfree -m")])

        #expect(multiline["behavior"] == .string("allow"))
        #expect(approver.requests.count == 1)
    }

    @Test func unComandoConRellenoSeDeniegaSinPreguntar() async throws {
        let approver = ScriptedApprover([true, true])
        let box = await toolbox(approver)
        let padded = ["uptime\n\n\n\n\nrm -rf /tmp/x", "uptime\n \n\t\n  \n\nreboot", "ls\u{3164}\u{3164}; reboot",
                      "ls\u{00A0}-la", "ls\u{2003}-la", "ls \u{115F}x", "ls \u{2800}x", "ls \u{FFA0}x"]

        for command in padded {
            let decision = try await approve(box, tool: "run_command", input: ["command": .string(command)])
            #expect(decision["behavior"] == .string("deny"), "\(command.debugDescription)")
        }
        let three = try await approve(box, tool: "run_command", input: ["command": .string("df -h\n\n\n\nfree -m")])

        #expect(three["behavior"] == .string("allow"))
        #expect(approver.requests.count == 1)
    }

    @Test func laAprobacionCuentaLineasYCaracteresDelPedido() {
        let approval = OperatorApproval(serverName: "web", request: .runCommand("df -h\nfree -m"))
        let single = OperatorApproval(serverName: "web", request: .runCommand("uptime"))

        #expect(approval.lineCount == 2)
        #expect(approval.characterCount == 13)
        #expect(single.lineCount == 1)
        #expect(single.characterCount == 6)
    }

    @Test func approveDeUnaHerramientaAjenaSeDeniegaSinPreguntar() async throws {
        let approver = ScriptedApprover([true])
        let box = await toolbox(approver)

        let result = await box.call("approve", arguments: ["tool_name": .string("Bash"), "input": .object(["command": .string("ls")])])
        let decision = try #require(try JSONDecoder().decode(JSONValue.self, from: Data(result.text.utf8)).objectValue)

        #expect(decision["behavior"] == .string("deny"))
        #expect(approver.requests.isEmpty)
    }

    @Test func laSalidaQuedaAcotadaA64KB() async throws {
        let executor = FakeOperatorExecutor(output: String(repeating: "ñ", count: 100_000))
        let box = await toolbox(ScriptedApprover([true]), executor: executor)

        _ = try await approve(box, tool: "run_command", input: ["command": .string("cat big")])
        let call = await box.call("run_command", arguments: ["command": .string("cat big")])

        #expect(call.text.utf8.count <= OperatorToolbox.outputLimit + 200)
        #expect(call.text.contains("recortada"))
        let step = try #require(await box.executedSteps().first)
        #expect(step.output.utf8.count <= OperatorStep.previewLimit + 8)
    }

    @Test func laSalidaPasaPorElFiltroDePrivacidad() async throws {
        let executor = FakeOperatorExecutor(output: "deployer@203.0.113.10 desde 2001:db8::1\n")
        let box = await toolbox(ScriptedApprover([true]), executor: executor)

        _ = try await approve(box, tool: "run_command", input: ["command": .string("last")])
        let call = await box.call("run_command", arguments: ["command": .string("last")])

        for secret in ["deployer", "203.0.113", "2001:db8"] {
            #expect(!call.text.contains(secret))
        }
    }

    @Test func recortaUTF8SinRomperCaracteres() {
        let bounded = OperatorToolbox.bounded(String(repeating: "ñ", count: 10), limit: 5)

        #expect(bounded.text == "ññ")
        #expect(bounded.truncated)
    }
}

@Suite("Operador: ejecución remota")
struct AgentsOperatorRemoteTests {
    @Test func elComandoRemotoVaEntreComillasConStdinCerradoYAcotado() {
        let wrapped = OperatorShell.wrapped("echo 'hola'; uptime", limit: 1000)

        #expect(wrapped.contains("sh -c 'echo '\\''hola'\\''; uptime' </dev/null 2>&1"))
        #expect(wrapped.contains("head -c 1064"))
    }

    @Test func leeElExitCodeDelMarcador() {
        let output = OperatorShell.parse("salida\n\n\(OperatorShell.marker)3\n")

        #expect(output == OperatorOutput(text: "salida\n", exitCode: 3))
    }

    @Test func sinMarcadorLaSalidaFueRecortada() {
        #expect(OperatorShell.parse("mucha salida") == OperatorOutput(text: "mucha salida", exitCode: nil))
    }

    private func runLocally(_ script: String) async throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script]
        let output = Pipe()
        process.standardOutput = output
        let exit = exitStatus(of: process)
        try process.run()
        let reader = output.fileHandleForReading
        let data = await offPool { reader.readDataToEndOfFile() }
        for await _ in exit {}
        return String(decoding: data, as: UTF8.self)
    }

    @Test func elEnvoltorioDevuelveSalidaYCodigoConUnShellReal() async throws {
        let stdout = try await runLocally(OperatorShell.wrapped("echo 'hola'; echo error >&2; exit 3", limit: 1000))

        #expect(OperatorShell.parse(stdout) == OperatorOutput(text: "hola\nerror\n", exitCode: 3))
    }

    @Test func elEnvoltorioCortaUnaSalidaEnormeEnElServidor() async throws {
        let stdout = try await runLocally(OperatorShell.wrapped("yes ojito | head -c 500000", limit: 1000))

        #expect(stdout.utf8.count <= 1000 + OperatorShell.markerReserve)
        #expect(OperatorShell.parse(stdout).exitCode == nil)
    }

    @Test func enDemoNoEjecutaNada() async throws {
        let output = try await DemoOperatorExecutor().run("rm -rf /")

        #expect(output.text.contains("demo"))
        #expect(output.exitCode == nil)
    }
}
