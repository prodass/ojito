import AppKit
import Foundation
import Observation
import OjitoCore

@MainActor
@Observable
final class MonitorStore {
    private(set) var monitor: ServerMonitor
    private(set) var actions: any ServerActions
    private(set) var terminalPool: SSHConnectionPool?
    private(set) var logs: any LogStreaming
    private(set) var isDemo: Bool
    private(set) var showsDemo: Bool
    private(set) var persistenceError: String?

    @ObservationIgnored private let repository: ServerRepository?
    @ObservationIgnored private let credentials: any CredentialStore
    @ObservationIgnored let journal: ConnectionJournal?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let forcedDemo: Bool
    @ObservationIgnored private let notifiesInDemo: Bool
    private(set) var configured: [ServerConfig]
    @ObservationIgnored private var powerObservers: [NotificationCenter.ObservationToken] = []
    @ObservationIgnored private var statsSource: SSHMetricsSource?
    @ObservationIgnored private var visibleContainers: [UUID: Set<String>] = [:]
    @ObservationIgnored private var inspectedContainers: [UUID: String] = [:]
    @ObservationIgnored private var statsPush: Task<Void, Never>?
    @ObservationIgnored private var staleStatsTargets: Set<UUID> = []
    @ObservationIgnored private var liveStates: [UUID: ServerLiveState] = [:]
    private(set) var latestUpdate: Date?

    private init(
        repository: ServerRepository?,
        credentials: any CredentialStore,
        defaults: UserDefaults?,
        journal: ConnectionJournal?,
        configured: [ServerConfig],
        forcedDemo: Bool,
        notifiesInDemo: Bool,
        persistenceError: String?
    ) {
        self.repository = repository
        self.credentials = credentials
        self.defaults = defaults
        self.journal = journal
        self.configured = configured
        self.forcedDemo = forcedDemo
        self.notifiesInDemo = notifiesInDemo
        self.persistenceError = persistenceError
        let showsDemo = defaults.map(Self.loadShowsDemo) ?? true
        self.showsDemo = showsDemo
        let wantsDemo = forcedDemo || showsDemo
        let sample = Self.sample(showingDemo: wantsDemo)
        monitor = sample.monitor
        actions = sample.actions
        logs = sample.logs
        isDemo = wantsDemo
        if let defaults { apply(MonitorPreferences.load(from: defaults)) }
        if !forcedDemo, !configured.isEmpty { switchToLive() }
        wireNotifications()
        syncLive(from: monitor)
    }

    static func bootstrap(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> MonitorStore {
        let store = environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" ? preview() : launch(forcedDemo: arguments.contains("--mock"))
        store.monitor.start()
        return store
    }

    private static func preview() -> MonitorStore {
        MonitorStore(repository: nil, credentials: InMemoryCredentialStore(), defaults: nil, journal: nil, configured: [],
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
        let store = MonitorStore(repository: repository, credentials: KeychainCredentialStore(), defaults: .standard,
                                 journal: try? ConnectionJournal.inApplicationSupport(), configured: configured,
                                 forcedDemo: forcedDemo, notifiesInDemo: forcedDemo, persistenceError: error)
        store.observePowerChanges()
        return store
    }

    var servers: [ServerConfig] { monitor.servers }
    var activeAlerts: [ActiveAlert] { monitor.activeAlerts }
    var newAlertCount: Int { monitor.newAlertCount }
    var worstStatus: ServerStatus { monitor.worstStatus }

    var focusedServerID: UUID? {
        get { monitor.focusedServerID }
        set { monitor.focusedServerID = newValue }
    }

    var thresholds: Thresholds {
        get { monitor.thresholds }
        set { update { $0.thresholds = newValue } }
    }

    var fastInterval: Duration {
        get { monitor.intervals.fast }
        set { update { $0.fastSeconds = Int(newValue.components.seconds) } }
    }

    var slowInterval: Duration {
        get { monitor.intervals.slow }
        set { update { $0.slowSeconds = Int(newValue.components.seconds) } }
    }

    var preferences: MonitorPreferences {
        MonitorPreferences(
            fastSeconds: Int(monitor.intervals.fast.components.seconds),
            slowSeconds: Int(monitor.intervals.slow.components.seconds),
            thresholds: monitor.thresholds)
    }

    private func update(_ change: (inout MonitorPreferences) -> Void) {
        var next = preferences
        change(&next)
        guard next != preferences else { return }
        apply(next)
        if let defaults { next.save(to: defaults) }
    }

    private static let showsDemoKey = "showsDemo"

    private static func loadShowsDemo(from defaults: UserDefaults) -> Bool {
        defaults.object(forKey: showsDemoKey) as? Bool ?? true
    }

    func setShowsDemo(_ shows: Bool) {
        guard shows != showsDemo else { return }
        showsDemo = shows
        defaults?.set(shows, forKey: Self.showsDemoKey)
        applyConfigured()
    }

    private func apply(_ preferences: MonitorPreferences) {
        monitor.intervals.fast = .seconds(max(preferences.fastSeconds, 1))
        monitor.intervals.slow = .seconds(max(preferences.slowSeconds, 1))
        if monitor.thresholds != preferences.thresholds { monitor.thresholds = preferences.thresholds }
    }

    func live(_ id: UUID) -> ServerLiveState {
        if let state = liveStates[id] { return state }
        let state = ServerLiveState(id: id)
        state.sync(from: monitor)
        liveStates[id] = state
        return state
    }

    func status(of id: UUID) -> ServerStatus {
        live(id).status
    }

    func powerOn(_ id: UUID) async throws {
        try await monitor.powerOn(id)
    }

    func trustNewHostKey(of server: ServerConfig) async throws {
        guard let terminalPool else { throw ActionError.unsupported("En modo demo no hay llaves de host que confiar.") }
        try await terminalPool.trustNewHostKey(of: server)
        monitor.pollNow(server.id)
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
            if updated[index] != server { staleStatsTargets.insert(server.id) }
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
        if !isNew, secrets[.providerToken] != nil { monitor.refreshProvider(server.id) }
    }

    var canSave: Bool {
        repository != nil && persistenceError == nil
    }

    func secretExists(_ kind: CredentialKey.Kind, for id: UUID) -> Bool {
        (try? credentials.get(CredentialKey(serverID: id, kind: kind))) != nil
    }

    func testConnection(_ server: ServerConfig, secrets: [CredentialKey.Kind: String]) async throws -> String {
        let drafts = DraftCredentialStore(base: credentials, serverID: server.id, drafts: secrets)
        let pool = SSHConnectionPool(credentials: drafts, knownHosts: try KnownHostsStore.inApplicationSupport(), journal: journal)
        let probe = SSHActions(pool: pool, credentials: drafts)
        do {
            let osName = try await probe.testConnection(server)
            await pool.disconnect(server.id)
            return osName
        } catch {
            await pool.disconnect(server.id)
            throw error
        }
    }

    func testProvider(_ server: ServerConfig, secrets: [CredentialKey.Kind: String]) async throws -> ProviderMachineState? {
        guard let ref = server.provider else { return nil }
        let drafts = DraftCredentialStore(base: credentials, serverID: server.id, drafts: secrets)
        guard let token = try drafts.get(CredentialKey(serverID: server.id, kind: .providerToken)) else { return nil }
        return try await ProviderClientFactory.make(kind: ref.kind, token: token).machineState(ref)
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

    private var isLive: Bool { terminalPool != nil }

    private var wantsDemo: Bool { forcedDemo || showsDemo }

    private func applyConfigured() {
        if !forcedDemo, !configured.isEmpty {
            if isLive { monitor.setServers(configured) } else { switchToLive() }
        } else if isLive || isDemo != wantsDemo {
            switchToSample()
        }
    }

    private func switchToLive() {
        do {
            let pool = SSHConnectionPool(credentials: credentials, knownHosts: try KnownHostsStore.inApplicationSupport(), journal: journal)
            let source = SSHMetricsSource(pool: pool)
            replaceMonitor(
                ServerMonitor(source: source, providers: ServerMonitor.credentialProviders(credentials)),
                actions: SSHActions(pool: pool, credentials: credentials),
                logs: SSHLogStream(pool: pool),
                statsSource: source,
                servers: configured,
                isDemo: false)
            terminalPool = pool
        } catch {
            persistenceError = "No se pudo preparar la conexión SSH: \(error.localizedDescription)"
        }
    }

    private func switchToSample() {
        let sample = Self.sample(showingDemo: wantsDemo)
        replaceMonitor(sample.monitor, actions: sample.actions, logs: sample.logs, statsSource: nil,
                       servers: sample.monitor.servers, isDemo: wantsDemo)
        terminalPool = nil
    }

    private static func sample(showingDemo: Bool) -> (monitor: ServerMonitor, actions: any ServerActions, logs: any LogStreaming) {
        let mock = MockMetricsSource()
        let monitor = ServerMonitor(source: mock)
        monitor.setServers(showingDemo ? MockMetricsSource.servers : [])
        return (monitor, mock, MockLogStream())
    }

    private func replaceMonitor(
        _ next: ServerMonitor,
        actions: any ServerActions,
        logs: any LogStreaming,
        statsSource: SSHMetricsSource?,
        servers: [ServerConfig],
        isDemo: Bool
    ) {
        let previous = monitor
        let wasRunning = previous.isRunning
        previous.stop()
        previous.onAlertEvents = { _ in }
        next.thresholds = previous.thresholds
        next.intervals = previous.intervals
        next.setServers(servers)
        monitor = next
        self.actions = actions
        self.logs = logs
        self.statsSource = statsSource
        self.isDemo = isDemo
        visibleContainers = [:]
        inspectedContainers = [:]
        wireNotifications()
        syncLive(from: next)
        if wasRunning { next.start() }
    }

    func setVisibleContainers(_ ids: Set<String>, on serverID: UUID) {
        guard visibleContainers[serverID, default: []] != ids else { return }
        visibleContainers[serverID] = ids.isEmpty ? nil : ids
        pushStatsTargets(for: serverID)
    }

    func setInspectedContainer(_ id: String?, on serverID: UUID) {
        guard inspectedContainers[serverID] != id else { return }
        inspectedContainers[serverID] = id
        pushStatsTargets(for: serverID)
    }

    private func pushStatsTargets(for serverID: UUID) {
        guard let statsSource else { return }
        var targets = visibleContainers[serverID] ?? []
        if let inspected = inspectedContainers[serverID] { targets.insert(inspected) }
        let previous = statsPush
        statsPush = Task {
            await previous?.value
            await statsSource.setStatsTargets(targets, for: serverID)
        }
    }

    private func syncLive(from source: ServerMonitor) {
        guard source === monitor else { return }
        let ids = Set(source.servers.map(\.id))
        liveStates = liveStates.filter { ids.contains($0.key) }
        for id in ids where live(id).sync(from: source) && staleStatsTargets.remove(id) != nil {
            pushStatsTargets(for: id)
        }
        staleStatsTargets.formIntersection(ids)
        let latest = source.lastUpdate.values.max()
        if latestUpdate != latest { latestUpdate = latest }
        withObservationTracking {
            _ = source.servers
            _ = source.statuses
            _ = source.lastUpdate
            _ = source.providerStates
        } onChange: { [weak self] in
            Task { @MainActor in self?.syncLive(from: source) }
        }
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
