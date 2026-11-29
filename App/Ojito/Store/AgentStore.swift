import Foundation
import Observation
import OjitoCore

@MainActor
@Observable
final class AgentStore {
    enum Run: Equatable {
        case preparing(focus: String?)
        case running(focus: String?)
        case finished(AgentAnswer, focus: String?)
        case failed(String, focus: String?)

        var focus: String? {
            switch self {
            case .preparing(let focus), .running(let focus), .finished(_, let focus), .failed(_, let focus): focus
            }
        }

        var isActive: Bool {
            switch self {
            case .preparing, .running: true
            case .finished, .failed: false
            }
        }
    }

    struct Disclosure: Identifiable {
        let id = UUID()
        let server: ServerConfig
        let focus: String?
        let context: String
    }

    private(set) var preferences: AgentPreferences
    private(set) var claudeLocation: URL?
    private(set) var runs: [UUID: Run] = [:]
    var pendingDisclosure: Disclosure?
    var showsAgentSettings = false

    @ObservationIgnored private let runner: AgentRunner?
    @ObservationIgnored private let locator = ClaudeLocator()
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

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

    func request(_ server: ServerConfig, focus: String?, monitor: MonitorStore, openSettings: () -> Void) {
        guard isEnabled(server.id) else {
            showsAgentSettings = true
            openSettings()
            return
        }
        guard runs[server.id]?.isActive != true else { return }
        runs[server.id] = .preparing(focus: focus)
        tasks[server.id] = Task { [weak self] in
            let context = await Self.context(for: server, focus: focus, monitor: monitor)
            guard let self, !Task.isCancelled else { return }
            if preferences.acceptedDisclosure {
                start(server, focus: focus, context: context)
            } else {
                runs[server.id] = nil
                tasks[server.id] = nil
                pendingDisclosure = Disclosure(server: server, focus: focus, context: context)
            }
        }
    }

    func acceptDisclosure(_ disclosure: Disclosure) {
        update { $0.acceptedDisclosure = true }
        pendingDisclosure = nil
        guard isEnabled(disclosure.server.id) else { return }
        start(disclosure.server, focus: disclosure.focus, context: disclosure.context)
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

    private func start(_ server: ServerConfig, focus: String?, context: String) {
        guard let runner else {
            runs[server.id] = .failed("No pude preparar la carpeta del agente en Application Support.", focus: focus)
            return
        }
        let preferences = preferences
        runs[server.id] = .running(focus: focus)
        tasks[server.id] = Task { [weak self] in
            let outcome: Run
            do {
                let answer = try await runner.analyze(context, for: server.id, preferences: preferences)
                outcome = .finished(answer, focus: focus)
            } catch is CancellationError {
                return
            } catch {
                outcome = .failed(error.localizedDescription, focus: focus)
            }
            guard let self, !Task.isCancelled else { return }
            runs[server.id] = outcome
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
}
