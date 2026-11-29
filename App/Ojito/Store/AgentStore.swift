import Foundation
import Observation
import OjitoCore

@MainActor
@Observable
final class AgentStore {
    struct Run: Equatable {
        enum Phase: Equatable {
            case preparing
            case running
            case finished(AgentReport)
            case failed(String, steps: [OperatorStep])
        }

        var mode: AgentMode
        var focus: String?
        var phase: Phase

        var isActive: Bool {
            switch phase {
            case .preparing, .running: true
            case .finished, .failed: false
            }
        }
    }

    struct Disclosure: Identifiable {
        enum Purpose {
            case analysis(AgentMode, focus: String?)
            case chat(question: String, includesTerminal: Bool)
        }

        let id = UUID()
        let server: ServerConfig
        let purpose: Purpose
        let context: String
    }

    struct Conversation: Equatable {
        struct Entry: Identifiable, Equatable {
            enum Phase: Equatable {
                case running
                case answered(AgentAnswer)
                case failed(String)
            }

            let id = UUID()
            let question: String
            let includesTerminal: Bool
            var phase: Phase
            var steps: [OperatorStep] = []
            var readOnly = false
        }

        var entries: [Entry] = []
        var commands: [CommandKey: CommandRun] = [:]

        var isRunning: Bool {
            entries.last?.phase == .running
        }

        var turns: [AgentTurn] {
            entries.compactMap { entry in
                guard case .answered(let answer) = entry.phase else { return nil }
                return AgentTurn(question: entry.question, answer: AgentConversation.summary(of: answer))
            }
        }
    }

    struct CommandKey: Hashable {
        let entry: UUID
        let finding: Int
    }

    enum CommandRun: Equatable {
        case awaitingApproval
        case running
        case finished(OperatorStep)
        case denied
        case failed(String)

        var isActive: Bool {
            switch self {
            case .awaitingApproval, .running: true
            case .finished, .denied, .failed: false
            }
        }
    }

    private(set) var preferences: AgentPreferences
    private(set) var claudeLocation: URL?
    private(set) var runs: [UUID: Run] = [:]
    private(set) var approvals: [OperatorApproval] = []
    private(set) var conversations: [UUID: Conversation] = [:]
    var pendingDisclosure: Disclosure?
    var showsAgentSettings = false

    @ObservationIgnored private let runner: AgentRunner?
    @ObservationIgnored private let locator = ClaudeLocator()
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var chatTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var commandTasks: [CommandKey: Task<Void, Never>] = [:]
    @ObservationIgnored private var answers: [UUID: CheckedContinuation<Bool, Never>] = [:]

    init(runner: AgentRunner?, defaults: UserDefaults?) {
        self.runner = runner
        self.defaults = defaults
        preferences = defaults.map(AgentPreferences.load) ?? AgentPreferences()
        refreshLocation()
    }

    static func bootstrap() -> AgentStore {
        let runner = (try? AgentWorkspace.directory()).map { AgentRunner(workspace: $0) }
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        return AgentStore(runner: runner, defaults: isPreview ? nil : .standard)
    }

    func run(for serverID: UUID) -> Run? {
        runs[serverID]
    }

    func isEnabled(_ serverID: UUID) -> Bool {
        preferences.isEnabled(serverID)
    }

    func setEnabled(_ enabled: Bool, for serverID: UUID) {
        update { $0.setEnabled(enabled, for: serverID) }
        if !enabled {
            cancel(serverID)
            endConversation(serverID)
        }
    }

    var allowsLogs: Bool {
        preferences.allowsLogs
    }

    func setAllowsLogs(_ allowed: Bool) {
        update { $0.allowsLogs = allowed }
    }

    func runsWithoutAsking(_ serverID: UUID) -> Bool {
        preferences.runsWithoutAsking(serverID)
    }

    func setRunsWithoutAsking(_ enabled: Bool, for serverID: UUID) {
        update { $0.setRunsWithoutAsking(enabled, for: serverID) }
    }

    var customClaudePath: String? {
        preferences.claudePath
    }

    var customPathIsInvalid: Bool {
        ClaudeLocator.isSet(preferences.claudePath) && claudeLocation == nil
    }

    func setClaudePath(_ path: String?) {
        let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines)
        update { $0.claudePath = trimmed?.isEmpty == false ? trimmed : nil }
        refreshLocation()
    }

    func refreshLocation() {
        let located = locator.locate(custom: preferences.claudePath)
        if located != claudeLocation { claudeLocation = located }
    }

    func request(_ server: ServerConfig, mode: AgentMode, focus: String?, monitor: MonitorStore, openSettings: () -> Void) {
        guard isEnabled(server.id) else {
            showsAgentSettings = true
            openSettings()
            return
        }
        guard runs[server.id]?.isActive != true else { return }
        runs[server.id] = Run(mode: mode, focus: focus, phase: .preparing)
        tasks[server.id] = Task { [weak self] in
            let context = await Self.context(for: server, focus: focus, monitor: monitor)
            guard let self, !Task.isCancelled else { return }
            if preferences.acceptedDisclosure {
                start(server, mode: mode, focus: focus, context: context, monitor: monitor)
            } else {
                runs[server.id] = nil
                tasks[server.id] = nil
                pendingDisclosure = Disclosure(server: server, purpose: .analysis(mode, focus: focus), context: context)
            }
        }
    }

    func acceptDisclosure(_ disclosure: Disclosure, monitor: MonitorStore) {
        update { $0.acceptedDisclosure = true }
        pendingDisclosure = nil
        guard isEnabled(disclosure.server.id) else { return }
        switch disclosure.purpose {
        case let .analysis(mode, focus):
            start(disclosure.server, mode: mode, focus: focus, context: disclosure.context, monitor: monitor)
        case let .chat(question, includesTerminal):
            startChat(disclosure.server, question: question, includesTerminal: includesTerminal, message: disclosure.context, monitor: monitor)
        }
    }

    func declineDisclosure() {
        pendingDisclosure = nil
    }

    func cancel(_ serverID: UUID) {
        if runs[serverID]?.mode == .operator, runs[serverID]?.phase == .running {
            tasks[serverID]?.cancel()
            return
        }
        tasks.removeValue(forKey: serverID)?.cancel()
        if runs[serverID]?.isActive == true { runs[serverID] = nil }
    }

    func dismiss(_ serverID: UUID) {
        guard runs[serverID]?.isActive == false else { return }
        runs[serverID] = nil
    }

    func conversation(for serverID: UUID) -> Conversation? {
        conversations[serverID]
    }

    func isPreparingChat(_ serverID: UUID) -> Bool {
        chatTasks[serverID] != nil && conversations[serverID]?.isRunning != true
    }

    func send(_ question: String, server: ServerConfig, scrollback: [UInt8]?, monitor: MonitorStore, openSettings: () -> Void) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        guard isEnabled(server.id) else {
            showsAgentSettings = true
            openSettings()
            return
        }
        guard chatTasks[server.id] == nil else { return }
        let history = conversations[server.id]?.turns ?? []
        chatTasks[server.id] = Task { [weak self] in
            async let context = Self.context(for: server, focus: nil, monitor: monitor)
            async let terminal = Self.transcript(scrollback, server: server)
            let message = AgentConversation.message(context: await context, history: history, terminal: await terminal,
                                                    question: question, server: server)
            guard let self, !Task.isCancelled else { return }
            let includesTerminal = scrollback != nil
            if preferences.acceptedDisclosure, !includesTerminal {
                startChat(server, question: question, includesTerminal: false, message: message, monitor: monitor)
            } else {
                chatTasks[server.id] = nil
                pendingDisclosure = Disclosure(server: server, purpose: .chat(question: question, includesTerminal: includesTerminal),
                                               context: message)
            }
        }
    }

    func cancelChat(_ serverID: UUID) {
        if conversations[serverID]?.isRunning == true {
            chatTasks[serverID]?.cancel()
        } else {
            chatTasks.removeValue(forKey: serverID)?.cancel()
        }
    }

    func endConversation(_ serverID: UUID) {
        chatTasks.removeValue(forKey: serverID)?.cancel()
        let entries = Set(conversations[serverID]?.entries.map(\.id) ?? [])
        for key in commandTasks.keys where entries.contains(key.entry) {
            commandTasks.removeValue(forKey: key)?.cancel()
        }
        conversations[serverID] = nil
    }

    func runCommand(_ command: String, key: CommandKey, server: ServerConfig, monitor: MonitorStore) {
        guard isEnabled(server.id), let request = OperatorRequest.command(command), commandTasks[key] == nil,
              conversations[server.id]?.entries.contains(where: { $0.id == key.entry }) == true
        else { return }
        guard let executor = Self.executor(for: server, monitor: monitor) else {
            setCommand(.failed("No hay conexión SSH con este servidor."), for: key, on: server.id)
            return
        }
        setCommand(.awaitingApproval, for: key, on: server.id)
        let approval = OperatorApproval(serverName: server.name, request: request, requestedByUser: true)
        commandTasks[key] = Task { [weak self] in
            guard let allowed = await self?.ask(approval), !Task.isCancelled, let self else { return }
            guard allowed else {
                setCommand(.denied, for: key, on: server.id)
                commandTasks[key] = nil
                return
            }
            setCommand(.running, for: key, on: server.id)
            let run: CommandRun
            do {
                run = .finished(.userCommand(command, output: try await executor.run(command)))
            } catch {
                run = .failed(ActionFailure.message(for: error))
            }
            guard !Task.isCancelled else { return }
            setCommand(run, for: key, on: server.id)
            commandTasks[key] = nil
        }
    }

    private func setCommand(_ run: CommandRun, for key: CommandKey, on serverID: UUID) {
        guard conversations[serverID]?.entries.contains(where: { $0.id == key.entry }) == true else { return }
        conversations[serverID]?.commands[key] = run
    }

    private func startChat(_ server: ServerConfig, question: String, includesTerminal: Bool, message: String, monitor: MonitorStore) {
        var entry = Conversation.Entry(question: question, includesTerminal: includesTerminal, phase: .running)
        let entryID = entry.id
        let serverID = server.id
        let toolbox = toolbox(for: server, monitor: monitor, onStep: { [weak self] step in
            await self?.recordStep(step, entry: entryID, on: serverID)
        })
        entry.readOnly = toolbox == nil
        conversations[serverID, default: Conversation()].entries.append(entry)
        guard let runner else {
            finishChat(entryID, on: serverID, phase: .failed("No pude preparar la carpeta del agente en Application Support."))
            return
        }
        let preferences = preferences
        chatTasks[serverID] = Task { [weak self] in
            let phase: Conversation.Entry.Phase
            var steps: [OperatorStep]?
            do {
                if let toolbox {
                    let report = try await runner.investigate(message, for: serverID, preferences: preferences, toolbox: toolbox,
                                                              systemPrompt: AgentPrompt.conversation)
                    phase = .answered(report.answer)
                    steps = report.steps
                } else {
                    phase = .answered(try await runner.analyze(message, for: serverID, preferences: preferences,
                                                               systemPrompt: AgentPrompt.readOnlyConversation))
                }
            } catch let AgentFailure.interrupted(reason, executed) {
                phase = .failed(reason)
                steps = executed
            } catch is CancellationError {
                phase = .failed(AgentFailure.cancelledByUser)
            } catch {
                phase = .failed(error.localizedDescription)
            }
            guard let self else { return }
            finishChat(entryID, on: serverID, phase: phase, steps: steps)
            refreshLocation()
        }
    }

    private func recordStep(_ step: OperatorStep, entry entryID: UUID, on serverID: UUID) {
        guard let index = conversations[serverID]?.entries.firstIndex(where: { $0.id == entryID }),
              conversations[serverID]?.entries[index].phase == .running
        else { return }
        conversations[serverID]?.entries[index].steps.append(step)
    }

    private func finishChat(_ entryID: UUID, on serverID: UUID, phase: Conversation.Entry.Phase, steps: [OperatorStep]? = nil) {
        guard let index = conversations[serverID]?.entries.firstIndex(where: { $0.id == entryID }) else { return }
        chatTasks[serverID] = nil
        conversations[serverID]?.entries[index].phase = phase
        if let steps { conversations[serverID]?.entries[index].steps = steps }
    }

    private nonisolated static func transcript(_ scrollback: [UInt8]?, server: ServerConfig) async -> String? {
        guard let scrollback else { return nil }
        return TerminalTranscript.recentText(scrollback, server: server)
    }

    func resolve(_ approval: OperatorApproval, allowed: Bool) {
        approvals.removeAll { $0.id == approval.id }
        answers.removeValue(forKey: approval.id)?.resume(returning: allowed)
    }

    private func ask(_ approval: OperatorApproval) async -> Bool {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(returning: false)
                    return
                }
                answers[approval.id] = continuation
                approvals.append(approval)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.resolve(approval, allowed: false) }
        }
    }

    private func start(_ server: ServerConfig, mode: AgentMode, focus: String?, context: String, monitor: MonitorStore) {
        guard let runner else {
            runs[server.id] = Run(mode: mode, focus: focus, phase: .failed("No pude preparar la carpeta del agente en Application Support.", steps: []))
            return
        }
        let preferences = preferences
        let toolbox: OperatorToolbox?
        switch mode {
        case .analyst:
            toolbox = nil
        case .operator:
            guard let operatorToolbox = self.toolbox(for: server, monitor: monitor) else {
                runs[server.id] = Run(mode: mode, focus: focus, phase: .failed("No hay conexión SSH con este servidor para investigar.", steps: []))
                return
            }
            toolbox = operatorToolbox
        }
        runs[server.id] = Run(mode: mode, focus: focus, phase: .running)
        tasks[server.id] = Task { [weak self] in
            let phase: Run.Phase
            do {
                if let toolbox {
                    phase = .finished(try await runner.investigate(context, for: server.id, preferences: preferences, toolbox: toolbox))
                } else {
                    let answer = try await runner.analyze(context, for: server.id, preferences: preferences)
                    phase = .finished(AgentReport(answer: answer, steps: []))
                }
            } catch let AgentFailure.interrupted(message, steps) {
                self?.finishRun(server.id, Run(mode: mode, focus: focus, phase: .failed(message, steps: steps)))
                return
            } catch is CancellationError {
                if mode == .operator { self?.finishRun(server.id, nil) }
                return
            } catch {
                phase = .failed(error.localizedDescription, steps: [])
            }
            guard let self, !Task.isCancelled else { return }
            finishRun(server.id, Run(mode: mode, focus: focus, phase: phase))
        }
    }

    private func finishRun(_ serverID: UUID, _ run: Run?) {
        runs[serverID] = run
        tasks[serverID] = nil
        refreshLocation()
    }

    private func update(_ change: (inout AgentPreferences) -> Void) {
        var next = preferences
        change(&next)
        guard next != preferences else { return }
        preferences = next
        if let defaults { next.save(to: defaults) }
    }

    private func toolbox(for server: ServerConfig, monitor: MonitorStore,
                         onStep: @escaping OperatorToolbox.StepHandler = { _ in }) -> OperatorToolbox? {
        guard let executor = Self.executor(for: server, monitor: monitor) else { return nil }
        let serverID = server.id
        return OperatorToolbox(
            server: server,
            reader: Self.reader(for: server, monitor: monitor),
            executor: executor,
            allowsLogs: preferences.allowsLogs,
            autoApproves: { [weak self] in await self?.runsWithoutAsking(serverID) ?? false },
            onStep: onStep,
            approver: { [weak self] approval in await self?.ask(approval) ?? false }
        )
    }

    private static func executor(for server: ServerConfig, monitor: MonitorStore) -> (any OperatorExecutor)? {
        if monitor.isDemo { return DemoOperatorExecutor() }
        return monitor.livePool.map { SSHOperatorExecutor(pool: $0, server: server) }
    }

    private static func reader(for server: ServerConfig, monitor: MonitorStore) -> OperatorReader {
        OperatorReader(
            snapshot: { await context(for: server, focus: nil, monitor: monitor) },
            history: { await history(for: server, monitor: monitor) }
        )
    }

    static func context(for server: ServerConfig, focus: String?, monitor: MonitorStore) async -> String {
        let live = monitor.live(server.id)
        let cpu = await monitor.series(.cpu, for: server.id, range: .hour1)
        let memory = await monitor.series(.memory, for: server.id, range: .hour1)
        return AgentContext.text(for: AgentContext.Input(
            server: server,
            status: monitor.status(of: server.id),
            snapshot: live.snapshot,
            alerts: monitor.activeAlerts,
            events: live.events,
            cpuHistory: cpu,
            memoryHistory: memory,
            focus: focus,
            now: .now
        ))
    }

    static func history(for server: ServerConfig, monitor: MonitorStore) async -> String {
        let cpu = await monitor.series(.cpu, for: server.id, range: .hours24)
        let memory = await monitor.series(.memory, for: server.id, range: .hours24)
        return AgentContext.historySummary(server: server, cpu: cpu, memory: memory, events: monitor.live(server.id).events, now: .now)
    }
}
