import Foundation

public struct AgentReport: Equatable, Sendable {
    public var answer: AgentAnswer
    public var steps: [OperatorStep]

    public init(answer: AgentAnswer, steps: [OperatorStep]) {
        self.answer = answer
        self.steps = steps
    }
}

public actor AgentRunner {
    public static let defaultTimeout: Duration = .seconds(120)
    public static let defaultOperatorTimeout: Duration = .seconds(30 * 60)
    public static let defaultOutputLimit = 1 << 20
    public static let defaultOperatorOutputLimit = 32 << 20
    static let detailLimit = 300

    private let launcher: any AgentLauncher
    private let locator: ClaudeLocator
    private let workspace: URL
    private let environment: [String: String]
    private let timeout: Duration
    private let operatorTimeout: Duration
    private let outputLimit: Int
    private let operatorOutputLimit: Int

    public init(
        launcher: any AgentLauncher = SystemAgentLauncher(),
        locator: ClaudeLocator = ClaudeLocator(),
        workspace: URL,
        environment: [String: String] = AgentCommand.environment(),
        timeout: Duration = AgentRunner.defaultTimeout,
        operatorTimeout: Duration = AgentRunner.defaultOperatorTimeout,
        outputLimit: Int = AgentRunner.defaultOutputLimit,
        operatorOutputLimit: Int = AgentRunner.defaultOperatorOutputLimit
    ) {
        self.launcher = launcher
        self.locator = locator
        self.workspace = workspace
        self.environment = environment
        self.timeout = timeout
        self.operatorTimeout = operatorTimeout
        self.outputLimit = outputLimit
        self.operatorOutputLimit = operatorOutputLimit
    }

    public func analyze(_ context: String, for serverID: UUID, preferences: AgentPreferences,
                        systemPrompt: String = AgentPrompt.system) async throws -> AgentAnswer {
        let executable = try prepare(serverID, preferences: preferences)
        let arguments = AgentCommand.arguments(systemPrompt: systemPrompt)
        return AgentAnswer.parse(try await run(executable, arguments: arguments, context: context, mode: .analyst, timeout: timeout))
    }

    public func investigate(_ context: String, for serverID: UUID, preferences: AgentPreferences, toolbox: OperatorToolbox,
                            systemPrompt: String = AgentPrompt.operator) async throws -> AgentReport {
        let executable = try prepare(serverID, preferences: preferences)
        UnixSocketListener.removeOrphans(in: workspace)
        let listener: UnixSocketListener
        do {
            listener = try UnixSocketListener(directory: workspace)
        } catch {
            throw AgentFailure.launchFailed("no pude abrir el canal de herramientas de Ojito")
        }
        let server = Task { await MCPServer(listener: listener, tools: toolbox).serve() }
        defer {
            listener.close()
            server.cancel()
        }
        let arguments = AgentCommand.operatorArguments(systemPrompt: systemPrompt, mcpConfig: MCPBridge.config(socket: listener.path))
        let text: String
        do {
            text = try await run(executable, arguments: arguments, context: context, mode: .operator, timeout: operatorTimeout) {
                await toolbox.activate()
            }
        } catch {
            let steps = await toolbox.executedSteps()
            guard !steps.isEmpty else { throw error }
            throw AgentFailure.interrupted(error is CancellationError ? AgentFailure.cancelledByUser : error.localizedDescription, steps: steps)
        }
        return AgentReport(answer: AgentAnswer.parse(text), steps: await toolbox.executedSteps())
    }

    private func prepare(_ serverID: UUID, preferences: AgentPreferences) throws -> URL {
        guard preferences.isEnabled(serverID) else { throw AgentFailure.serverNotEnabled }
        guard let executable = locator.locate(custom: preferences.claudePath) else {
            throw ClaudeLocator.isSet(preferences.claudePath) ? AgentFailure.claudePathInvalid(preferences.claudePath ?? "") : AgentFailure.claudeNotFound
        }
        try Task.checkCancellation()
        try AgentWorkspace.prepare(workspace)
        return executable
    }

    private func run(_ executable: URL, arguments: [String], context: String, mode: AgentMode, timeout: Duration,
                     onIsolated: @escaping @Sendable () async -> Void = {}) async throws -> String {
        let launch = AgentLaunch(
            executable: executable,
            arguments: arguments,
            environment: environment,
            workingDirectory: workspace,
            input: AgentCommand.input(context)
        )
        let process: any AgentProcess
        do {
            process = try launcher.launch(launch)
        } catch {
            throw AgentFailure.launchFailed(error.localizedDescription)
        }
        let outputLimit = mode == .operator ? operatorOutputLimit : outputLimit
        do {
            let text = try await withTaskCancellationHandler {
                try await Self.supervise(process, mode: mode, timeout: timeout, outputLimit: outputLimit, onIsolated: onIsolated)
            } onCancel: {
                process.terminate()
            }
            process.terminate()
            return text
        } catch {
            process.terminate()
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    private static func supervise(_ process: any AgentProcess, mode: AgentMode, timeout: Duration, outputLimit: Int,
                                  onIsolated: @escaping @Sendable () async -> Void) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await consume(process, mode: mode, outputLimit: outputLimit, onIsolated: onIsolated) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw AgentFailure.timedOut
            }
            defer { group.cancelAll() }
            guard let text = try await group.next() else { throw CancellationError() }
            return text
        }
    }

    private static func consume(_ process: any AgentProcess, mode: AgentMode, outputLimit: Int,
                                onIsolated: @Sendable () async -> Void) async throws -> String {
        var stream = StreamState(mode: mode)
        var received = 0
        var pending = Data()
        for await chunk in process.output {
            received += chunk.count
            guard received <= outputLimit else { throw AgentFailure.outputTooLarge }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = Data(pending[pending.startIndex..<newline])
                pending = Data(pending[pending.index(after: newline)...])
                let wasInitialized = stream.initialized
                if let text = try stream.handle(line) { return text }
                if !wasInitialized, stream.initialized { await onIsolated() }
            }
        }
        try Task.checkCancellation()
        if !pending.isEmpty, let text = try stream.handle(pending) { return text }
        let exit = await process.exit()
        let detail = String(exit.stderr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(detailLimit))
        throw AgentFailure.exited(code: exit.status, detail: detail.isEmpty ? nil : detail)
    }

    private struct StreamState {
        let mode: AgentMode
        var initialized = false
        var limitReached = false

        mutating func handle(_ line: Data) throws -> String? {
            switch AgentEventParser.parse(line) {
            case .initialized(let config):
                if let violation = config.violation(for: mode) { throw violation }
                initialized = true
                return nil
            case .rateLimit(let status):
                if status == "rejected" { limitReached = true }
                return nil
            case .result(let result):
                guard initialized else { throw AgentFailure.notIsolated("no llegó el init") }
                guard result.failed else { return result.text ?? "" }
                if limitReached || result.apiErrorStatus == 429 { throw AgentFailure.subscriptionLimit }
                let message = result.text.map { String($0.prefix(AgentRunner.detailLimit)) }
                throw AgentFailure.cliError(subtype: result.subtype, status: result.apiErrorStatus, message: message)
            case nil:
                return nil
            }
        }
    }
}
