import AppKit
import Foundation
import Observation
import OjitoCore

@MainActor
@Observable
final class MonitorStore {
    private(set) var monitor: ServerMonitor
    private(set) var actions: any ServerActions
    private(set) var isDemo: Bool
    private(set) var persistenceError: String?

    @ObservationIgnored private let repository: ServerRepository?
    @ObservationIgnored private let credentials: any CredentialStore
    @ObservationIgnored private let forcedDemo: Bool
    @ObservationIgnored private let notifiesInDemo: Bool
    @ObservationIgnored private var configured: [ServerConfig]
    @ObservationIgnored private var powerObservers: [NotificationCenter.ObservationToken] = []

    private init(
        repository: ServerRepository?,
        credentials: any CredentialStore,
        configured: [ServerConfig],
        forcedDemo: Bool,
        notifiesInDemo: Bool,
        persistenceError: String?
    ) {
        self.repository = repository
        self.credentials = credentials
        self.configured = configured
        self.forcedDemo = forcedDemo
        self.notifiesInDemo = notifiesInDemo
        self.persistenceError = persistenceError
        let demo = Self.demo()
        monitor = demo.monitor
        actions = demo.actions
        isDemo = true
        if !forcedDemo, !configured.isEmpty { switchToLive() }
        wireNotifications()
    }

    static func bootstrap(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> MonitorStore {
        let store = environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" ? preview() : launch(forcedDemo: arguments.contains("--mock"))
        store.monitor.start()
        AlertMonitor.shared.start(store: store)
        return store
    }

    private static func preview() -> MonitorStore {
        MonitorStore(repository: nil, credentials: InMemoryCredentialStore(), configured: [],
                     forcedDemo: true, notifiesInDemo: false, persistenceError: nil)
    }

    private static func launch(forcedDemo: Bool) -> MonitorStore {
        var repository: ServerRepository?
        var configured: [ServerConfig] = []
        var error: String?
        do {
            let candidate = try ServerRepository.inApplicationSupport()
            configured = try candidate.load()
            repository = candidate
        } catch let loadError {
            error = "No se pudo leer \(ServerRepository.fileName): \(loadError.localizedDescription). No se va a sobrescribir."
        }
        let store = MonitorStore(repository: repository, credentials: KeychainCredentialStore(), configured: configured,
                                 forcedDemo: forcedDemo, notifiesInDemo: forcedDemo, persistenceError: error)
        store.observePowerChanges()
        return store
    }

    var servers: [ServerConfig] { monitor.servers }
    var snapshots: [UUID: MetricsSnapshot] { monitor.snapshots }
    var lastUpdate: [UUID: Date] { monitor.lastUpdate }
    var cpuHistory: [UUID: [HistoryPoint]] { monitor.cpuHistory }
    var providerStates: [UUID: ProviderMachineState] { monitor.providerStates }
    var activeAlerts: [ActiveAlert] { monitor.activeAlerts }
    var newAlertCount: Int { monitor.newAlertCount }
    var worstStatus: ServerStatus { monitor.worstStatus }

    var focusedServerID: UUID? {
        get { monitor.focusedServerID }
        set { monitor.focusedServerID = newValue }
    }

    var thresholds: Thresholds {
        get { monitor.thresholds }
        set { monitor.thresholds = newValue }
    }

    var fastInterval: Duration {
        get { monitor.intervals.fast }
        set { monitor.intervals.fast = newValue }
    }

    var slowInterval: Duration {
        get { monitor.intervals.slow }
        set { monitor.intervals.slow = newValue }
    }

    func status(of id: UUID) -> ServerStatus {
        monitor.status(of: id)
    }

    func canPowerOn(_ id: UUID) -> Bool {
        monitor.canPowerOn(id)
    }

    func powerOn(_ id: UUID) async throws {
        try await monitor.powerOn(id)
    }

    func retry(_ id: UUID) {
        monitor.pollNow(id)
    }

    func series(_ metric: HistoryMetric, for id: UUID, range: OjitoCore.HistoryRange) async -> [HistoryPoint] {
        await monitor.series(metric, server: id, range: range)
    }

    func start() {
        monitor.start()
    }

    func stop() {
        monitor.stop()
    }

    func save(_ server: ServerConfig, secrets: [CredentialKey.Kind: String] = [:]) throws {
        let repository = try writableRepository()
        let isNew = !configured.contains { $0.id == server.id }
        for (kind, secret) in secrets {
            let key = CredentialKey(serverID: server.id, kind: kind)
            if secret.isEmpty { try credentials.delete(key) } else { try credentials.set(secret, for: key) }
        }
        var updated = configured
        if let index = updated.firstIndex(where: { $0.id == server.id }) {
            updated[index] = server
        } else {
            updated.append(server)
        }
        do {
            try repository.save(updated)
        } catch {
            if isNew { try? credentials.deleteSecrets(of: server.id) }
            throw error
        }
        configured = updated
        applyConfigured()
    }

    func remove(_ id: UUID) throws {
        let repository = try writableRepository()
        let updated = configured.filter { $0.id != id }
        try repository.save(updated)
        configured = updated
        applyConfigured()
        try credentials.deleteSecrets(of: id)
    }

    private func writableRepository() throws -> ServerRepository {
        guard let repository, persistenceError == nil else {
            throw ActionError.unsupported(persistenceError ?? "No hay dónde guardar los servidores.")
        }
        return repository
    }

    private func applyConfigured() {
        if isDemo {
            if !forcedDemo, !configured.isEmpty { switchToLive() }
        } else {
            monitor.setServers(configured)
            if configured.isEmpty { switchToDemo() }
        }
    }

    private func switchToLive() {
        do {
            let pool = SSHConnectionPool(credentials: credentials, knownHosts: try KnownHostsStore.inApplicationSupport())
            replaceMonitor(
                ServerMonitor(source: SSHMetricsSource(pool: pool), providers: ServerMonitor.credentialProviders(credentials)),
                actions: SSHActions(pool: pool, credentials: credentials),
                servers: configured,
                isDemo: false)
        } catch {
            persistenceError = "No se pudo preparar la conexión SSH: \(error.localizedDescription)"
        }
    }

    private func switchToDemo() {
        let demo = Self.demo()
        replaceMonitor(demo.monitor, actions: demo.actions, servers: MockMetricsSource.servers, isDemo: true)
    }

    private static func demo() -> (monitor: ServerMonitor, actions: any ServerActions) {
        let mock = MockMetricsSource()
        let monitor = ServerMonitor(source: mock)
        monitor.setServers(MockMetricsSource.servers)
        return (monitor, mock)
    }

    private func replaceMonitor(_ next: ServerMonitor, actions: any ServerActions, servers: [ServerConfig], isDemo: Bool) {
        let previous = monitor
        let wasRunning = previous.isRunning
        previous.stop()
        previous.onAlertEvents = { _ in }
        next.thresholds = previous.thresholds
        next.intervals = previous.intervals
        next.setServers(servers)
        monitor = next
        self.actions = actions
        self.isDemo = isDemo
        wireNotifications()
        if wasRunning { next.start() }
    }

    private func wireNotifications() {
        let notifies = !isDemo || notifiesInDemo
        monitor.onAlertEvents = notifies ? { NotificationService.shared.post($0) } : { _ in }
    }

    private func observePowerChanges() {
        let center = NSWorkspace.shared.notificationCenter
        powerObservers = [
            center.addObserver(of: NSWorkspace.shared, for: .willSleep) { [weak self] _ in self?.monitor.pause() },
            center.addObserver(of: NSWorkspace.shared, for: .didWake) { [weak self] _ in self?.monitor.resume() },
        ]
    }
}
