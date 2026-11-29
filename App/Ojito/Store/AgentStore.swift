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
            case failed(String)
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
        let id = UUID()
        let server: ServerConfig
        let mode: AgentMode
        let focus: String?
        let context: String
    }

    private(set) var preferences: AgentPreferences
    private(set) var claudeLocation: URL?
    private(set) var runs: [UUID: Run] = [:]
    private(set) var approvals: [OperatorApproval] = []
    var pendingDisclosure: Disclosure?
    var showsAgentSettings = false

    @ObservationIgnored private let runner: AgentRunner?
    @ObservationIgnored private let locator = ClaudeLocator()
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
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
        if !enabled { cancel(serverID) }
    }

    var allowsLogs: Bool {
        preferences.allowsLogs
    }

    func setAllowsLogs(_ allowed: Bool) {
        update { $0.allowsLogs = allowed }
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
                pendingDisclosure = Disclosure(server: server, mode: mode, focus: focus, context: context)
            }
        }
    }

    func acceptDisclosure(_ disclosure: Disclosure, monitor: MonitorStore) {
        update { $0.acceptedDisclosure = true }
        pendingDisclosure = nil
        guard isEnabled(disclosure.server.id) else { return }
        start(disclosure.server, mode: disclosure.mode, focus: disclosure.focus, context: disclosure.context, monitor: monitor)
    }

    func declineDisclosure() {
        pendingDisclosure = nil
    }

    func cancel(_ serverID: UUID) {
        tasks.removeValue(forKey: serverID)?.cancel()
        if runs[serverID]?.isActive == true { runs[serverID] = nil }
    }

    func dismiss(_ serverID: UUID) {
        guard runs[serverID]?.isActive == false else { return }
        runs[serverID] = nil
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
            runs[server.id] = Run(mode: mode, focus: focus, phase: .failed("No pude preparar la carpeta del agente en Application Support."))
            return
        }
        let preferences = preferences
        let toolbox: OperatorToolbox?
        switch mode {
        case .analyst:
            toolbox = nil
        case .operator:
            guard let executor = Self.executor(for: server, monitor: monitor) else {
                runs[server.id] = Run(mode: mode, focus: focus, phase: .failed("No hay conexión SSH con este servidor para investigar."))
                return
            }
            toolbox = OperatorToolbox(
                server: server,
                reader: Self.reader(for: server, monitor: monitor),
                executor: executor,
                allowsLogs: preferences.allowsLogs,
                approver: { [weak self] approval in await self?.ask(approval) ?? false }
            )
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
            } catch is CancellationError {
                return
            } catch {
                phase = .failed(error.localizedDescription)
            }
            guard let self, !Task.isCancelled else { return }
            runs[server.id] = Run(mode: mode, focus: focus, phase: phase)
            tasks[server.id] = nil
            refreshLocation()
        }
    }

    private func update(_ change: (inout AgentPreferences) -> Void) {
        var next = preferences
        change(&next)
        guard next != preferences else { return }
        preferences = next
        if let defaults { next.save(to: defaults) }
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
