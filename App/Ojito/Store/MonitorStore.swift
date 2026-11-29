import AppKit
import Foundation
import Observation
import OjitoCore
import os

@MainActor
@Observable
final class MonitorStore {
    private(set) var monitor: ServerMonitor
    private(set) var actions: any ServerActions
    private(set) var livePool: SSHConnectionPool?
    let terminals = TerminalSessions()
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
    @ObservationIgnored private lazy var historyStore = HistoryStore.inApplicationSupport()
    private(set) var configured: [ServerConfig]
    @ObservationIgnored private var powerObservers: [NotificationCenter.ObservationToken] = []
    @ObservationIgnored private var liveStates: [UUID: ServerLiveState] = [:]
    @ObservationIgnored private var visibleSurfaces: Set<AppSurface> = []
    @ObservationIgnored private var visibleTerminals: [UUID] = []
    @ObservationIgnored private var declaredInterest = MonitorInterest.default
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "interest")
    private(set) var latestUpdate: Date?
    private(set) var recorderRuns: Set<UUID> = []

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
        store.applyInterest(isAppVisible: false)
        return store
    }

    var isDemoForced: Bool { forcedDemo }
    var servers: [ServerConfig] { monitor.servers }
    var activeAlerts: [ActiveAlert] { monitor.activeAlerts }
    var newAlertCount: Int { monitor.newAlertCount }
    var worstStatus: ServerStatus { monitor.worstStatus }

    var interest: MonitorInterest {
        get { declaredInterest }
        set {
            declaredInterest = newValue
            applyInterest(isAppVisible: monitor.interest.isAppVisible)
        }
    }

    var thresholds: Thresholds {
        get { monitor.thresholds }
        set { update { $0.thresholds = newValue } }
    }

    var fastInterval: Duration {
        monitor.cadences.core(for: monitor.interest.isAppVisible ? .focused : .hidden)
    }

    var slowInterval: Duration {
        monitor.cadences.core(for: monitor.interest.isAppVisible ? .visible : .hidden)
    }

    var preferences: MonitorPreferences {
        MonitorPreferences(thresholds: monitor.thresholds)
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
        guard let livePool else { throw ActionError.unsupported("En modo demo no hay llaves de host que confiar.") }
        terminals.close(server.id)
        try await livePool.trustNewHostKey(of: server)
        monitor.pollNow(server.id)
    }

    func retry(_ id: UUID) {
        refresh(id)
    }

    func refresh(_ id: UUID) {
        monitor.pollNow(id)
    }

    func isRefreshing(_ id: UUID) -> Bool {
        monitor.refreshing.contains(id)
    }

    var isRefreshingAny: Bool {
        !monitor.refreshing.isEmpty
    }

    func refreshAll() {
        guard !isRefreshingAny else {
            Self.logger.debug("Actualizar ahora ignorado: hay un pedido en vuelo")
            return
        }
        monitor.pollNow()
        Self.logger.info("Actualizar ahora: \(self.monitor.refreshing.count, privacy: .public) servidores pedidos")
    }

    func freshness(of section: MetricSection, for id: UUID) -> SectionFreshness? {
        guard let receivedAt = live(id).snapshot?.sectionDates[section] else { return nil }
        let cadence = monitor.cadences.cadence(of: section, for: monitor.interest.server(id))
        return SectionFreshness(receivedAt: receivedAt, cadence: cadence)
    }

    func setSurface(_ surface: AppSurface, isVisible: Bool) {
        let changed = isVisible ? visibleSurfaces.insert(surface).inserted : visibleSurfaces.remove(surface) != nil
        guard changed else { return }
        if case let .terminal(id) = surface {
            visibleTerminals.removeAll { $0 == id }
            if isVisible { visibleTerminals.append(id) }
        }
        let wasVisible = monitor.interest.isAppVisible
        applyInterest(isAppVisible: !visibleSurfaces.isEmpty)
        let isAppVisible = monitor.interest.isAppVisible
        guard wasVisible != isAppVisible else { return }
        let level: InterestLevel = isAppVisible ? .visible : .hidden
        Self.logger.info("App visible: \(isAppVisible, privacy: .public) · core cada \(Int(self.monitor.cadences.core(for: level).timeInterval), privacy: .public) s")
    }

    private func applyInterest(isAppVisible: Bool) {
        var next = declaredInterest
        next.isAppVisible = isAppVisible
        if let id = terminalFocus {
            next = next.focusing(id, visibleSections: next.focusedServerID == id ? next.visibleSections : [], immersive: true)
        }
        guard next != monitor.interest else { return }
        monitor.setInterest(next)
    }

    private var terminalFocus: UUID? {
        guard let latest = visibleTerminals.last else { return nil }
        if let focused = declaredInterest.focusedServerID {
            if visibleTerminals.contains(focused) { return focused }
            if visibleSurfaces.contains(.dashboard) { return nil }
        }
        return latest
    }

    func series(_ metric: HistoryMetric, for id: UUID, range: OjitoCore.HistoryRange) async -> [HistoryPoint] {
        await monitor.series(metric, server: id, range: range)
    }

    func containerHistory(of id: UUID) async -> [String: ContainerHistory] {
        await monitor.containerHistory(of: id)
    }

    func diskHistory(of id: UUID) async -> [String: [HistoryPoint]] {
        await monitor.diskHistory(of: id)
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
        terminals.close(id)
        Task { [historyStore] in await historyStore.forget(id) }
        applyConfigured()
        try credentials.deleteSecrets(of: id)
    }

    var canManageRecorder: Bool { isLive }

    func recorderStatus(of id: UUID) -> RecorderStatus? {
        isLive ? monitor.recorderStatuses[id] : nil
    }

    func recorderPlan(_ action: RecorderInstaller.Action) throws -> RecorderInstaller.Plan {
        guard let livePool else { throw ActionError.unsupported("En modo demo no hay grabador que gestionar.") }
        return try RecorderInstaller(pool: livePool).plan(for: action)
    }

    func runRecorder(_ plan: RecorderInstaller.Plan, on server: ServerConfig) async throws {
        guard let livePool else { throw ActionError.unsupported("En modo demo no hay grabador que gestionar.") }
        guard recorderRuns.insert(server.id).inserted else { throw RecorderRunInProgress() }
        defer {
            recorderRuns.remove(server.id)
            monitor.refreshRecorder(server.id)
        }
        try await RecorderInstaller(pool: livePool).execute(plan, on: server)
    }

    private func writableRepository() throws -> ServerRepository {
        guard let repository, persistenceError == nil else {
            throw ActionError.unsupported(persistenceError ?? "No hay dónde guardar los servidores.")
        }
        return repository
    }

    private var isLive: Bool { livePool != nil }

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
            let knownHosts = try KnownHostsStore.inApplicationSupport()
            let pool = SSHConnectionPool(credentials: credentials, knownHosts: knownHosts, journal: journal)
            let source = SSHMetricsSource(pool: pool, journal: journal)
            replaceMonitor(
                ServerMonitor(source: source, providers: ServerMonitor.credentialProviders(credentials),
                              persistence: historyStore, recorderSource: source),
                actions: SSHActions(pool: pool, credentials: credentials),
                logs: SSHLogStream(pool: pool),
                servers: configured,
                isDemo: false)
            livePool = pool
            terminals.use(TerminalDialer(credentials: credentials, knownHosts: knownHosts))
        } catch {
            persistenceError = "No se pudo preparar la conexión SSH: \(error.localizedDescription)"
        }
    }

    private func switchToSample() {
        let sample = Self.sample(showingDemo: wantsDemo)
        replaceMonitor(sample.monitor, actions: sample.actions, logs: sample.logs,
                       servers: sample.monitor.servers, isDemo: wantsDemo)
        livePool = nil
        terminals.use(nil)
    }

    private static func sample(showingDemo: Bool) -> (monitor: ServerMonitor, actions: any ServerActions, logs: any LogStreaming) {
        let mock = MockMetricsSource()
        let monitor = ServerMonitor(source: mock, seed: MockMetricsSource.seed)
        monitor.setServers(showingDemo ? MockMetricsSource.servers : [])
        return (monitor, mock, MockLogStream())
    }

    private func replaceMonitor(
        _ next: ServerMonitor,
        actions: any ServerActions,
        logs: any LogStreaming,
        servers: [ServerConfig],
        isDemo: Bool
    ) {
        let previous = monitor
        let wasRunning = previous.isRunning
        previous.stop()
        previous.onAlertEvents = { _ in }
        next.thresholds = previous.thresholds
        next.setInterest(previous.interest)
        next.setServers(servers)
        monitor = next
        self.actions = actions
        self.logs = logs
        self.isDemo = isDemo
        wireNotifications()
        syncLive(from: next)
        if wasRunning { next.start() }
    }

    private func syncLive(from source: ServerMonitor) {
        guard source === monitor else { return }
        let ids = Set(source.servers.map(\.id))
        liveStates = liveStates.filter { ids.contains($0.key) }
        for id in ids { live(id).sync(from: source) }
        let latest = source.lastUpdate.values.max()
        if latestUpdate != latest {
            latestUpdate = latest
            Self.logger.debug("Datos nuevos · app visible: \(source.interest.isAppVisible, privacy: .public)")
        }
        withObservationTracking {
            _ = source.servers
            _ = source.statuses
            _ = source.lastUpdate
            _ = source.providerStates
            _ = source.events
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

    func storedGaps(for id: UUID, within window: ClosedRange<Date>) async -> [HistoryStore.Gap] {
        guard isLive else { return [] }
        let store = historyStore
        guard await store.status == .ready else { return [] }
        return await store.gaps(server: id, range: .days7, now: window.upperBound)
            .filter { $0.end > window.lowerBound && $0.start < window.upperBound }
    }

    func storedHistory(_ kinds: [HistoryStore.Kind], subject: String, for id: UUID, range: HistoryStore.Range) async
        -> (series: [HistoryStore.Kind: [HistoryPoint]], gaps: [HistoryStore.Gap], isStoring: Bool) {
        guard isLive else { return ([:], [], true) }
        let store = historyStore
        guard await store.status == .ready else { return ([:], [], false) }
        let now = Date.now
        var series: [HistoryStore.Kind: [HistoryPoint]] = [:]
        for kind in kinds where !Task.isCancelled {
            series[kind] = await store.series(kind: kind, server: id, subject: subject, range: range, now: now)
        }
        return (series, await store.gaps(server: id, range: range, now: now), true)
    }
}

struct RecorderRunInProgress: LocalizedError {
    var errorDescription: String? { "Ya hay una acción del grabador en curso para este servidor." }
}
