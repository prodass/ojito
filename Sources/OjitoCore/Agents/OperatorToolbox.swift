import Foundation

public actor OperatorToolbox: MCPToolProvider {
    public typealias Approver = @Sendable (OperatorApproval) async -> Bool
    public typealias AutoApproval = @Sendable () async -> Bool
    public typealias StepHandler = @Sendable (OperatorStep) async -> Void

    public static let defaultApprovalTimeout: Duration = .seconds(300)
    public static let outputLimit = 128 * 1024
    public static let outputLimitText = "\(outputLimit / 1024) KB"
    public static let commandTimeoutText = "\(SSHOperatorExecutor.timeout.components.seconds / 60) min"
    public static let approveTool = "approve"
    public static let readOnlyTools = ["get_snapshot", "get_history"]

    static let deniedByUser = "Denegado por el usuario en Ojito."
    static let timedOut = "El usuario no respondió en 5 minutos; Ojito lo denegó."
    static let logsDisabled = "El usuario no permite leer logs desde el agente."
    static let foreignTool = "Ojito solo autoriza sus propias herramientas con un pedido válido."
    static let notActive = "Ojito todavía no validó el arranque aislado del agente."

    private let server: ServerConfig
    private let reader: OperatorReader
    private let executor: any OperatorExecutor
    private let allowsLogs: Bool
    private let approvalTimeout: Duration
    private let autoApproves: AutoApproval
    private let onStep: StepHandler
    private let approver: Approver
    private var approved: [Grant] = []
    private var active = false
    private var steps: [OperatorStep] = []

    public init(server: ServerConfig, reader: OperatorReader, executor: any OperatorExecutor, allowsLogs: Bool,
                approvalTimeout: Duration = OperatorToolbox.defaultApprovalTimeout, autoApproves: @escaping AutoApproval = { false },
                onStep: @escaping StepHandler = { _ in }, approver: @escaping Approver) {
        self.server = server
        self.reader = reader
        self.executor = executor
        self.allowsLogs = allowsLogs
        self.approvalTimeout = approvalTimeout
        self.autoApproves = autoApproves
        self.onStep = onStep
        self.approver = approver
    }

    public func activate() {
        active = true
    }

    public func executedSteps() -> [OperatorStep] {
        steps
    }

    public func tools() -> [MCPTool] {
        var tools = [
            MCPTool(name: "get_snapshot", description: "Estado actual del servidor: métricas, alertas, contenedores, servicios y procesos.",
                    inputSchema: Self.schema([:])),
            MCPTool(name: "get_history", description: "Resumen del historial de CPU, memoria y eventos de las últimas 24 horas.",
                    inputSchema: Self.schema([:])),
        ]
        if allowsLogs {
            let lines = JSONValue.object(["type": .string("integer"), "minimum": .int(1), "maximum": .int(OperatorRequest.maxLogLines),
                                          "description": .string("Cantidad de líneas, por defecto \(OperatorRequest.defaultLogLines).")])
            tools.append(MCPTool(name: OperatorRequest.Tool.containerLogs.rawValue,
                                 description: "Últimas líneas de logs de un contenedor Docker. El usuario aprueba cada pedido.",
                                 inputSchema: Self.schema(["name": .object(["type": .string("string")]), "lines": lines], required: ["name"])))
            tools.append(MCPTool(name: OperatorRequest.Tool.serviceLogs.rawValue,
                                 description: "Últimas líneas del journal de un servicio systemd. El usuario aprueba cada pedido.",
                                 inputSchema: Self.schema(["name": .object(["type": .string("string")]), "lines": lines], required: ["name"])))
        }
        tools.append(MCPTool(name: OperatorRequest.Tool.runCommand.rawValue,
                             description: "Ejecuta un comando de shell en el servidor (sh, \(Self.commandTimeoutText) por comando, salida hasta \(Self.outputLimitText)). El usuario puede revisar cada comando exacto antes de que corra.",
                             inputSchema: Self.schema(["command": .object(["type": .string("string")])], required: ["command"])))
        tools.append(MCPTool(name: Self.approveTool, description: "Autorización de Ojito.",
                             inputSchema: Self.schema(["tool_name": .object(["type": .string("string")]), "input": .object(["type": .string("object")]),
                                                       "tool_use_id": .object(["type": .string("string")])])))
        return tools
    }

    public func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
        guard active else {
            return name == Self.approveTool ? Self.deny(Self.notActive) : MCPToolResult(text: Self.notActive, isError: true)
        }
        switch name {
        case "get_snapshot":
            return MCPToolResult(text: redact(await reader.snapshot()), isError: false)
        case "get_history":
            return MCPToolResult(text: redact(await reader.history()), isError: false)
        case Self.approveTool:
            return await approve(arguments)
        default:
            guard let request = OperatorRequest.parse(tool: name, input: arguments) else {
                return MCPToolResult(text: "Herramienta o parámetros inválidos.", isError: true)
            }
            return await execute(request)
        }
    }

    private func approve(_ arguments: [String: JSONValue]) async -> MCPToolResult {
        let input = arguments["input"]?.objectValue ?? [:]
        guard let toolName = arguments["tool_name"]?.stringValue, toolName.hasPrefix(AgentInit.operatorToolPrefix) else {
            return Self.deny(Self.foreignTool)
        }
        let tool = String(toolName.dropFirst(AgentInit.operatorToolPrefix.count))
        if Self.readOnlyTools.contains(tool) { return Self.allow(input) }
        guard let request = OperatorRequest.parse(tool: tool, input: input) else { return Self.deny(Self.foreignTool) }
        if request.isLogs, !allowsLogs { return Self.deny(Self.logsDisabled) }
        let automatic = await autoApproves()
        let reason = automatic ? request.sensitivity : nil
        if automatic, reason == nil {
            approved.append(Grant(request: request, automatic: true))
            return Self.allow(input)
        }
        switch await ask(OperatorApproval(serverName: server.name, request: request, reason: reason)) {
        case .allowed:
            approved.append(Grant(request: request, automatic: false))
            return Self.allow(input)
        case .denied:
            return Self.deny(Self.deniedByUser)
        case .timedOut:
            return Self.deny(Self.timedOut)
        }
    }

    private struct Grant {
        let request: OperatorRequest
        let automatic: Bool
    }

    private enum Decision: Sendable {
        case allowed, denied, timedOut
    }

    private func ask(_ approval: OperatorApproval) async -> Decision {
        let approver = approver
        let timeout = approvalTimeout
        return await withTaskGroup(of: Decision.self) { group in
            group.addTask { await approver(approval) ? .allowed : .denied }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return .timedOut
            }
            let first = await group.next() ?? .denied
            group.cancelAll()
            return Task.isCancelled ? .denied : first
        }
    }

    private func execute(_ request: OperatorRequest) async -> MCPToolResult {
        if request.isLogs, !allowsLogs { return MCPToolResult(text: Self.logsDisabled, isError: true) }
        guard let index = approved.firstIndex(where: { $0.request == request }) else {
            return MCPToolResult(text: "Ojito rechazó el pedido: no coincide con ninguno aprobado por el usuario.", isError: true)
        }
        let grant = approved.remove(at: index)
        let text: String
        let failed: Bool
        do {
            switch request {
            case let .containerLogs(name, lines):
                text = try await executor.logs(.container(name), lines: lines)
                failed = false
            case let .serviceLogs(name, lines):
                text = try await executor.logs(.service(name), lines: lines)
                failed = false
            case .runCommand(let command):
                let output = try await executor.run(command)
                text = output.text + (output.exitCode.map { "\n[código de salida: \($0)]" } ?? "")
                failed = output.exitCode.map { $0 != 0 } ?? false
            }
        } catch {
            let message = redact(error.localizedDescription)
            await record(OperatorStep(request: request, output: message, failed: true, autoApproved: grant.automatic))
            return MCPToolResult(text: "Falló: \(message)", isError: true)
        }
        let bounded = Self.bounded(redact(text), limit: Self.outputLimit)
        let result = bounded.truncated ? bounded.text + "\n[salida recortada a \(Self.outputLimitText)]" : bounded.text
        let preview = Self.bounded(bounded.text, limit: OperatorStep.previewLimit)
        await record(OperatorStep(request: request, output: preview.truncated ? preview.text + "\n…" : preview.text, failed: failed,
                                  autoApproved: grant.automatic))
        return MCPToolResult(text: result, isError: false)
    }

    private func record(_ step: OperatorStep) async {
        steps.append(step)
        await onStep(step)
    }

    private func redact(_ text: String) -> String {
        AgentContext.redact(text, for: server)
    }

    static func bounded(_ text: String, limit: Int) -> (text: String, truncated: Bool) {
        let utf8 = text.utf8
        guard utf8.count > limit else { return (text, false) }
        var end = utf8.index(utf8.startIndex, offsetBy: limit)
        while end.samePosition(in: text.unicodeScalars) == nil { utf8.formIndex(before: &end) }
        return (String(text[..<end]), true)
    }

    private static func schema(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        var schema: [String: JSONValue] = ["type": .string("object"), "properties": .object(properties), "additionalProperties": .bool(false)]
        if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
        return .object(schema)
    }

    private static func allow(_ input: [String: JSONValue]) -> MCPToolResult {
        MCPToolResult(text: JSONValue.object(["behavior": .string("allow"), "updatedInput": .object(input)]).compactText, isError: false)
    }

    private static func deny(_ message: String) -> MCPToolResult {
        MCPToolResult(text: JSONValue.object(["behavior": .string("deny"), "message": .string(message)]).compactText, isError: false)
    }
}
