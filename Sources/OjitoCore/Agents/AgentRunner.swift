import Foundation

public actor AgentRunner {
    public static let defaultTimeout: Duration = .seconds(120)
    public static let defaultOutputLimit = 1 << 20
    static let detailLimit = 300

    private let launcher: any AgentLauncher
    private let locator: ClaudeLocator
    private let workspace: URL
    private let environment: [String: String]
    private let timeout: Duration
    private let outputLimit: Int

    public init(
        launcher: any AgentLauncher = SystemAgentLauncher(),
        locator: ClaudeLocator = ClaudeLocator(),
        workspace: URL,
        environment: [String: String] = AgentCommand.environment(),
        timeout: Duration = AgentRunner.defaultTimeout,
        outputLimit: Int = AgentRunner.defaultOutputLimit
    ) {
        self.launcher = launcher
        self.locator = locator
        self.workspace = workspace
        self.environment = environment
        self.timeout = timeout
        self.outputLimit = outputLimit
    }

    public func analyze(_ context: String, for serverID: UUID, preferences: AgentPreferences) async throws -> AgentAnswer {
        guard preferences.isEnabled(serverID) else { throw AgentFailure.serverNotEnabled }
        guard let executable = locator.locate(custom: preferences.claudePath) else {
            throw ClaudeLocator.isSet(preferences.claudePath) ? AgentFailure.claudePathInvalid(preferences.claudePath ?? "") : AgentFailure.claudeNotFound
        }
        try Task.checkCancellation()
        try AgentWorkspace.prepare(workspace)
        let launch = AgentLaunch(
            executable: executable,
            arguments: AgentCommand.arguments(systemPrompt: AgentPrompt.system),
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
        let timeout = timeout
        let outputLimit = outputLimit
        do {
            let text = try await withTaskCancellationHandler {
                try await Self.supervise(process, timeout: timeout, outputLimit: outputLimit)
            } onCancel: {
                process.terminate()
            }
            process.terminate()
            return AgentAnswer.parse(text)
        } catch {
            process.terminate()
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    private static func supervise(_ process: any AgentProcess, timeout: Duration, outputLimit: Int) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await consume(process, outputLimit: outputLimit) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw AgentFailure.timedOut
            }
            defer { group.cancelAll() }
            guard let text = try await group.next() else { throw CancellationError() }
            return text
        }
    }

    private static func consume(_ process: any AgentProcess, outputLimit: Int) async throws -> String {
        var stream = StreamState()
        var received = 0
        var pending = Data()
        for await chunk in process.output {
            received += chunk.count
            guard received <= outputLimit else { throw AgentFailure.outputTooLarge }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = Data(pending[pending.startIndex..<newline])
                pending = Data(pending[pending.index(after: newline)...])
                if let text = try stream.handle(line) { return text }
            }
        }
        try Task.checkCancellation()
        if !pending.isEmpty, let text = try stream.handle(pending) { return text }
        let exit = await process.exit()
        let detail = String(exit.stderr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(detailLimit))
        throw AgentFailure.exited(code: exit.status, detail: detail.isEmpty ? nil : detail)
    }

    private struct StreamState {
        var initialized = false
        var limitReached = false

        mutating func handle(_ line: Data) throws -> String? {
            switch AgentEventParser.parse(line) {
            case .initialized(let config):
                if let violation = config.violation(for: .analyst) { throw violation }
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
