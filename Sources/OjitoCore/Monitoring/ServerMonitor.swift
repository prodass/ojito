import Foundation
import Observation

@MainActor
@Observable
public final class ServerMonitor {
    public typealias ProviderLookup = @Sendable (ServerConfig) throws -> (any ProviderClient)?

    public struct Intervals: Hashable, Sendable {
        public var fast: Duration
        public var slow: Duration
        public var provider: Duration

        public init(fast: Duration = .seconds(2), slow: Duration = .seconds(10), provider: Duration = .seconds(60)) {
            self.fast = fast
            self.slow = slow
            self.provider = provider
        }

        public static let `default` = Intervals()
    }

    private enum Release {
        case nothing, connection, everything
    }

    public static let wakeGrace: TimeInterval = 10

    public private(set) var servers: [ServerConfig] = []
    public private(set) var snapshots: [UUID: MetricsSnapshot] = [:]
    public private(set) var statuses: [UUID: ServerStatus] = [:]
    public private(set) var lastUpdate: [UUID: Date] = [:]
    public private(set) var cpuHistory: [UUID: [HistoryPoint]] = [:]
    public private(set) var providerStates: [UUID: ProviderMachineState] = [:]
    public private(set) var activeAlerts: [ActiveAlert] = []
    public private(set) var newAlertCount = 0

    public var focusedServerID: UUID? {
        didSet {
            guard let focusedServerID, focusedServerID != oldValue else { return }
            fullRequests.insert(focusedServerID)
            pollNow(focusedServerID)
        }
    }

    public var thresholds: Thresholds {
        didSet { servers.forEach(publishStatus) }
    }

    public var intervals: Intervals

    @ObservationIgnored public private(set) var isRunning = false
    @ObservationIgnored public var onAlertEvents: ([AlertEvent]) -> Void = { _ in }

    @ObservationIgnored private let source: any MetricsSource
    @ObservationIgnored private let providers: ProviderLookup
    @ObservationIgnored private let history: MetricsHistory
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var health: [UUID: ServerHealth] = [:]
    @ObservationIgnored private var alerts = AlertEngine()
    @ObservationIgnored private var isPaused = false
    @ObservationIgnored private var graceUntil = Date.distantPast
    @ObservationIgnored private var pollers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var retiring: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var naps: [UUID: Task<Void, any Error>] = [:]
    @ObservationIgnored private var wakeRequests: Set<UUID> = []
    @ObservationIgnored private var fullRequests: Set<UUID> = []
    @ObservationIgnored private var lastFull: [UUID: Date] = [:]
    @ObservationIgnored private var providerPollers: [UUID: Task<Void, Never>] = [:]

    public init(
        source: any MetricsSource,
        providers: @escaping ProviderLookup = { _ in nil },
        history: MetricsHistory = MetricsHistory(),
        thresholds: Thresholds = .default,
        intervals: Intervals = .default,
        now: @escaping () -> Date = { .now }
    ) {
        self.source = source
        self.providers = providers
        self.history = history
        self.thresholds = thresholds
        self.intervals = intervals
        self.now = now
    }

    public func status(of id: UUID) -> ServerStatus {
        statuses[id] ?? .unknown
    }

    public var worstStatus: ServerStatus {
        servers.map { status(of: $0.id) }.max { $0.severity < $1.severity } ?? .unknown
    }

    public func canPowerOn(_ id: UUID) -> Bool {
        guard case .down = status(of: id) else { return false }
        return providerStates[id]?.power == .off
    }

    public func series(_ metric: HistoryMetric, server id: UUID, range: HistoryRange) async -> [HistoryPoint] {
        await history.series(metric, server: id, range: range, now: now())
    }

    public func setServers(_ newServers: [ServerConfig]) {
        let previous = Dictionary(servers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let incoming = Dictionary(newServers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        servers = newServers
        for (id, config) in previous {
            if incoming[id] == nil {
                retire(id, release: .everything)
                clearState(of: id)
            } else if incoming[id] != config {
                retire(id, release: .connection)
            }
        }
        refreshActiveAlerts()
        newServers.forEach { spawn($0.id) }
    }

    public func start() {
        isRunning = true
        isPaused = false
        servers.forEach { spawn($0.id) }
    }

    public func stop() {
        isRunning = false
        servers.forEach { retire($0.id, release: .nothing) }
    }

    public func pause() {
        guard isRunning else { return }
        stop()
        isPaused = true
    }

    public func resume() {
        guard isPaused else { return }
        graceUntil = now() + Self.wakeGrace
        start()
    }

    public func pollNow(_ id: UUID) {
        if let nap = naps[id] {
            nap.cancel()
        } else if pollers[id] != nil {
            wakeRequests.insert(id)
        }
    }

    public func powerOn(_ id: UUID) async throws {
        guard let server = server(id), let ref = server.provider, let client = try providers(server) else {
            throw ActionError.unsupported("Este servidor no tiene un proveedor con token configurado.")
        }
        try await client.powerOn(ref)
        providerPollers.removeValue(forKey: id)?.cancel()
        spawnProviderPoller(id)
        pollNow(id)
    }

    public func refreshProvider(_ id: UUID) {
        providerPollers.removeValue(forKey: id)?.cancel()
        spawnProviderPoller(id)
    }

    private func server(_ id: UUID) -> ServerConfig? {
        servers.first { $0.id == id }
    }

    private func spawn(_ id: UUID) {
        guard isRunning, pollers[id] == nil else { return }
        let previous = retiring[id]
        pollers[id] = Task { [weak self] in
            await previous?.value
            while !Task.isCancelled {
                let started = ContinuousClock.now
                guard let self, let interval = await self.poll(id) else { return }
                await self.nap(id, for: interval - (ContinuousClock.now - started))
            }
        }
        spawnProviderPoller(id)
    }

    private func retire(_ id: UUID, release: Release) {
        providerPollers.removeValue(forKey: id)?.cancel()
        wakeRequests.remove(id)
        let poller = pollers.removeValue(forKey: id)
        poller?.cancel()
        guard poller != nil || release != .nothing else { return }
        let previous = retiring[id]
        retiring[id] = Task { [source, history] in
            await previous?.value
            await poller?.value
            if release != .nothing { await source.forget(id) }
            if release == .everything { await history.forget(id) }
        }
    }

    private func clearState(of id: UUID) {
        health[id] = nil
        snapshots[id] = nil
        statuses[id] = nil
        lastUpdate[id] = nil
        cpuHistory[id] = nil
        providerStates[id] = nil
        lastFull[id] = nil
        fullRequests.remove(id)
        if focusedServerID == id { focusedServerID = nil }
    }

    private func poll(_ id: UUID) async -> Duration? {
        guard let server = server(id) else { return nil }
        let mode = pollMode(for: id)
        wakeRequests.remove(id)
        let snapshot: MetricsSnapshot?
        var rejection: ConnectionRejection?
        do {
            snapshot = try await source.fetch(server, mode: mode)
        } catch {
            snapshot = nil
            rejection = ConnectionRejection(error)
        }
        guard !Task.isCancelled else { return nil }

        guard let snapshot else {
            let date = now()
            if let rejection {
                health[id, default: ServerHealth()].recordRejection(rejection)
                publishStatus(of: server)
                return interval(for: id)
            }
            if date >= graceUntil { health[id, default: ServerHealth()].recordFailure(at: date) }
            publishStatus(of: server)
            let failures = health[id]?.consecutiveFailures ?? 0
            return failures >= thresholds.failuresUntilDown ? interval(for: id) : intervals.fast
        }

        await history.record(snapshot)
        let cpu = await history.cpuSparkline(server: id, now: snapshot.timestamp)
        guard !Task.isCancelled else { return nil }
        health[id, default: ServerHealth()].recordSuccess(snapshot, thresholds: thresholds)
        snapshots[id] = mode == .full ? snapshot : snapshot.keepingFullDetail(of: snapshots[id])
        lastUpdate[id] = snapshot.timestamp
        cpuHistory[id] = cpu
        publishStatus(of: server)
        return interval(for: id)
    }

    private func pollMode(for id: UUID) -> PollMode {
        guard focusedServerID == id else { return .light }
        let date = now()
        let due = lastFull[id].map { date.timeIntervalSince($0) >= intervals.slow / .seconds(1) } ?? true
        guard fullRequests.remove(id) != nil || due else { return .light }
        lastFull[id] = date
        return .full
    }

    private func interval(for id: UUID) -> Duration {
        focusedServerID == id ? intervals.fast : intervals.slow
    }

    private func nap(_ id: UUID, for interval: Duration) async {
        guard !Task.isCancelled, wakeRequests.remove(id) == nil, interval > .zero else { return }
        let nap = Task { try await Task.sleep(for: interval) }
        naps[id] = nap
        await withTaskCancellationHandler {
            _ = try? await nap.value
        } onCancel: {
            nap.cancel()
        }
        if naps[id] == nap { naps[id] = nil }
    }

    private func publishStatus(of server: ServerConfig) {
        let date = now()
        let status = health[server.id]?.status(thresholds: thresholds, now: date) ?? .unknown
        if statuses[server.id] != status { statuses[server.id] = status }
        let events = alerts.ingest(serverID: server.id, name: server.name, status: status, at: date)
        guard !events.isEmpty else { return }
        refreshActiveAlerts()
        if events.contains(where: \.isNewAlert) { newAlertCount += 1 }
        onAlertEvents(events)
    }

    private func refreshActiveAlerts() {
        let ids = Set(servers.map(\.id))
        let current = alerts.activeAlerts.filter { ids.contains($0.server.id) }
        if current != activeAlerts { activeAlerts = current }
    }

    private func spawnProviderPoller(_ id: UUID) {
        guard isRunning, providerPollers[id] == nil, server(id)?.provider != nil else { return }
        providerPollers[id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let target = self?.providerTarget(id) else { return }
                let state = try? await target.client?.machineState(target.ref)
                guard !Task.isCancelled, let self else { return }
                if self.providerStates[id] != state { self.providerStates[id] = state }
                try? await Task.sleep(for: self.intervals.provider)
            }
        }
    }

    private func providerTarget(_ id: UUID) -> (client: (any ProviderClient)?, ref: ProviderRef)? {
        guard let server = server(id), let ref = server.provider else { return nil }
        return (try? providers(server), ref)
    }
}

private extension AlertEvent {
    var isNewAlert: Bool {
        switch self {
        case .raised, .serverDown: true
        case .resolved, .serverRecovered: false
        }
    }
}

private extension MetricsSnapshot {
    func keepingFullDetail(of previous: MetricsSnapshot?) -> MetricsSnapshot {
        guard let previous else { return self }
        var merged = self
        merged.processes = processes ?? previous.processes
        merged.traffic = traffic ?? previous.traffic
        let previousStats = Dictionary((previous.containers ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        merged.containers = containers?.map { container in
            guard let before = previousStats[container.id] else { return container }
            var kept = container
            kept.cpuPercent = container.cpuPercent ?? before.cpuPercent
            kept.memoryBytes = container.memoryBytes ?? before.memoryBytes
            return kept
        }
        return merged
    }
}
