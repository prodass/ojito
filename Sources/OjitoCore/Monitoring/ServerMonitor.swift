import Foundation
import Observation

@MainActor
@Observable
public final class ServerMonitor {
    public typealias ProviderLookup = @Sendable (ServerConfig) throws -> (any ProviderClient)?
    public typealias Seeder = @Sendable (ServerConfig, Date) -> MonitorSeed?

    private enum Release {
        case nothing, connection, everything
    }

    private struct RecorderPresence {
        let hash: String
        let firstSeen: Date
    }

    public static let wakeGrace: TimeInterval = 10
    public static let launchGrace: TimeInterval = 30

    public private(set) var servers: [ServerConfig] = []
    public private(set) var snapshots: [UUID: MetricsSnapshot] = [:]
    public private(set) var statuses: [UUID: ServerStatus] = [:]
    public private(set) var recorderStatuses: [UUID: RecorderStatus] = [:]
    public private(set) var lastUpdate: [UUID: Date] = [:]
    public private(set) var providerStates: [UUID: ProviderMachineState] = [:]
    public private(set) var activeAlerts: [ActiveAlert] = []
    public private(set) var newAlertCount = 0
    public private(set) var interest = MonitorInterest.default
    public private(set) var refreshing: Set<UUID> = []
    public private(set) var events: [UUID: [ServerEvent]] = [:]

    public var thresholds: Thresholds {
        didSet { servers.forEach(publishStatus) }
    }

    public let cadences: PollCadences

    @ObservationIgnored public private(set) var isRunning = false
    @ObservationIgnored public var onAlertEvents: ([AlertEvent]) -> Void = { _ in }

    @ObservationIgnored private let source: any MetricsSource
    @ObservationIgnored private let recorderSource: SSHMetricsSource?
    @ObservationIgnored private let providers: ProviderLookup
    @ObservationIgnored private let seed: Seeder
    @ObservationIgnored private let history: MetricsHistory
    @ObservationIgnored private let persistence: HistoryStore?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let scheduleNow: () -> Date
    @ObservationIgnored private let launchGrace: TimeInterval
    @ObservationIgnored private var health: [UUID: ServerHealth] = [:]
    @ObservationIgnored private var planners: [UUID: PollPlanner] = [:]
    @ObservationIgnored private var sparklines: [UUID: CPUSparkline] = [:]
    @ObservationIgnored private var alerts = AlertEngine()
    @ObservationIgnored private var eventLogs: [UUID: EventLog] = [:]
    @ObservationIgnored private var preloaded: Set<UUID> = []
    @ObservationIgnored private var seeded: Set<UUID> = []
    @ObservationIgnored private var seedHorizons: [UUID: Date] = [:]
    @ObservationIgnored private var isPaused = false
    @ObservationIgnored private var graceUntil = Date.distantPast
    @ObservationIgnored private var pollers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var retiring: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var recorderCatchUps: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var recorderPresence: [UUID: RecorderPresence] = [:]
    @ObservationIgnored private var recorderSeen: [UUID: Int64] = [:]
    @ObservationIgnored private var recorderCron: [UUID: Int] = [:]
    @ObservationIgnored private var naps: [UUID: Task<Void, any Error>] = [:]
    @ObservationIgnored private var ticking: Set<UUID> = []
    @ObservationIgnored private var providerPollers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var providerNaps: [UUID: Task<Void, any Error>] = [:]

    public init(
        source: any MetricsSource,
        providers: @escaping ProviderLookup = { _ in nil },
        history: MetricsHistory = MetricsHistory(),
        persistence: HistoryStore? = nil,
        recorderSource: SSHMetricsSource? = nil,
        thresholds: Thresholds = .default,
        cadences: PollCadences = .default,
        seed: @escaping Seeder = { _, _ in nil },
        now: @escaping () -> Date = { .now },
        scheduleNow: @escaping () -> Date = ServerMonitor.monotonicNow,
        launchGrace: TimeInterval = ServerMonitor.launchGrace
    ) {
        self.source = source
        self.recorderSource = recorderSource
        self.providers = providers
        self.seed = seed
        self.history = history
        self.persistence = persistence
        self.thresholds = thresholds
        var enabledCadences = cadences
        if recorderSource == nil { enabledCadences.sections[.recorder] = nil }
        self.cadences = enabledCadences
        self.now = now
        self.scheduleNow = scheduleNow
        self.launchGrace = launchGrace
    }

    private nonisolated static let monotonicOrigin = ContinuousClock.now

    public nonisolated static func monotonicNow() -> Date {
        Date(timeIntervalSinceReferenceDate: (ContinuousClock.now - monotonicOrigin) / .seconds(1))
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

    public func containerHistory(of id: UUID) async -> [String: ContainerHistory] {
        await history.containerHistory(server: id, now: now())
    }

    public func diskHistory(of id: UUID) async -> [String: [HistoryPoint]] {
        await history.diskHistory(server: id, now: now())
    }

    public func cpuHistory(of id: UUID) -> [HistoryPoint] {
        sparklines[id]?.points() ?? []
    }

    public func coreCadence(of id: UUID) -> Duration {
        cadences.core(for: interest.server(id).level)
    }

    public func setInterest(_ next: MonitorInterest) {
        guard next != interest else { return }
        let previous = interest
        interest = next
        for server in servers where previous.server(server.id) != next.server(server.id) {
            naps[server.id]?.cancel()
            providerNaps[server.id]?.cancel()
        }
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
                planners[id] = nil
            }
        }
        refreshActiveAlerts()
        newServers.forEach { spawn($0.id) }
    }

    public func start() {
        if graceUntil == .distantPast { graceUntil = now() + launchGrace }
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
        for id in planners.keys { planners[id]?.resetConnection(refreshRecorder: recorderSource != nil) }
        recorderCron.removeAll()
        start()
    }

    public func refreshRecorder(_ id: UUID) {
        recorderCron[id] = nil
        pollNow(id)
    }

    public func pollNow(_ id: UUID) {
        guard isRunning, server(id) != nil, !ticking.contains(id), refreshing.insert(id).inserted else { return }
        naps[id]?.cancel()
    }

    public func pollNow() {
        servers.forEach { pollNow($0.id) }
    }

    public func powerOn(_ id: UUID) async throws {
        guard let server = server(id), let ref = server.provider, let client = try providers(server) else {
            throw ActionError.unsupported("Este servidor no tiene un proveedor con token configurado.")
        }
        try await client.powerOn(ref)
        refreshProvider(id)
        pollNow(id)
    }

    public func refreshProvider(_ id: UUID) {
        planners[id]?.invalidateProvider()
        providerNaps[id]?.cancel()
    }

    private func server(_ id: UUID) -> ServerConfig? {
        servers.first { $0.id == id }
    }

    private func spawn(_ id: UUID) {
        guard isRunning, pollers[id] == nil else { return }
        let previous = retiring[id]
        pollers[id] = Task { [weak self] in
            await previous?.value
            await self?.seedIfNeeded(id)
            await self?.preloadIfNeeded(id)
            while !Task.isCancelled {
                guard let self, let delay = await self.tick(id) else { return }
                await self.nap(id, for: delay, in: \.naps)
            }
        }
        spawnProviderPoller(id)
    }

    private func spawnProviderPoller(_ id: UUID) {
        guard isRunning, providerPollers[id] == nil, server(id)?.provider != nil else { return }
        providerPollers[id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let delay = await self.pollProvider(id) else { return }
                await self.nap(id, for: delay, in: \.providerNaps)
            }
        }
    }

    private func retire(_ id: UUID, release: Release) {
        providerPollers.removeValue(forKey: id)?.cancel()
        refreshing.remove(id)
        ticking.remove(id)
        let poller = pollers.removeValue(forKey: id)
        poller?.cancel()
        let catchUp = recorderCatchUps.removeValue(forKey: id)
        catchUp?.cancel()
        guard poller != nil || catchUp != nil || release != .nothing else { return }
        let previous = retiring[id]
        retiring[id] = Task { [source, history, persistence] in
            await previous?.value
            await poller?.value
            await catchUp?.value
            if release != .nothing { await source.forget(id) }
            if release == .everything {
                await history.forget(id)
                await persistence?.forget(id)
            }
        }
    }

    private func clearState(of id: UUID) {
        health[id] = nil
        planners[id] = nil
        sparklines[id] = nil
        snapshots[id] = nil
        statuses[id] = nil
        recorderStatuses[id] = nil
        recorderPresence[id] = nil
        recorderSeen[id] = nil
        recorderCron[id] = nil
        lastUpdate[id] = nil
        providerStates[id] = nil
        eventLogs[id] = nil
        events[id] = nil
        preloaded.remove(id)
        seeded.remove(id)
        seedHorizons[id] = nil
        if interest.focusedServerID == id { interest.focusedServerID = nil }
    }

    private func tick(_ id: UUID) async -> Duration? {
        guard let server = server(id) else { return nil }
        ticking.insert(id)
        defer { ticking.remove(id) }
        let date = scheduleNow()
        let interest = interest.server(id)
        let planner = planners[id] ?? PollPlanner(cadences: cadences)
        planners[id] = planner
        let manual = refreshing.contains(id)
        var sections = manual ? planner.everything(for: interest) : planner.due(at: date, for: interest)
        if recorderCatchUps[id] != nil, sections.remove(.recorder) != nil {
            planners[id]?.markPolled([.recorder], at: date, for: interest)
        }
        var retry: Duration?
        if !sections.isEmpty {
            retry = await poll(server, sections: sections, at: date, for: interest, userInitiated: manual)
            guard !Task.isCancelled else { return nil }
        }
        if manual { refreshing.remove(id) }
        return retry ?? delayUntilNextDue(id)
    }

    private func seedIfNeeded(_ id: UUID) async {
        guard let server = server(id), !seeded.contains(id), let seed = seed(server, now()) else { return }
        let horizon = seedHorizons[id] ?? .distantPast
        for snapshot in seed.snapshots.sorted(by: { $0.timestamp < $1.timestamp }) where snapshot.timestamp > horizon {
            guard !Task.isCancelled, self.server(id) != nil else { return }
            await history.record(snapshot)
            guard !Task.isCancelled, self.server(id) != nil else { return }
            seedHorizons[id] = snapshot.timestamp
            if snapshot.sectionDates[.core] != nil, let cpu = snapshot.cpuPercent {
                sparklines[id, default: CPUSparkline()].append(HistoryPoint(date: snapshot.timestamp, value: cpu))
            }
        }
        guard !Task.isCancelled, self.server(id) != nil else { return }
        seeded.insert(id)
        for event in seed.events.sorted(by: { $0.start < $1.start }) {
            eventLogs[id, default: EventLog()].append(event)
        }
        publishEvents(of: id)
    }

    private func preloadIfNeeded(_ id: UUID) async {
        guard !Task.isCancelled, !preloaded.contains(id), server(id) != nil, let persistence else { return }
        let recent = await persistence.recent(server: id, since: now() - HistoryRange.hours24.duration)
        guard !Task.isCancelled, server(id) != nil else { return }
        await history.preload(recent, server: id)
        guard !Task.isCancelled, server(id) != nil else { return }
        preloaded.insert(id)
    }

    private func poll(_ server: ServerConfig, sections: Set<MetricSection>, at date: Date, for interest: ServerInterest,
                      userInitiated: Bool) async -> Duration? {
        let id = server.id
        let update: MetricsSnapshot
        var recorder: (RecorderBatch, RecorderQuery)?
        do {
            if sections.contains(.recorder), let recorderSource {
                let query = await recorderQuery(for: id)
                try Task.checkCancellation()
                let result = try await recorderSource.fetchWithRecorder(server, sections: sections, query: query, userInitiated: userInitiated)
                update = result.snapshot
                if let batch = result.batch { recorder = (batch, query) }
            } else {
                update = try await source.fetch(server, sections: sections, userInitiated: userInitiated)
            }
        } catch {
            guard !Task.isCancelled else { return nil }
            let failureDate = now()
            await persistence?.noteUnreachable(server: id, at: failureDate)
            guard !Task.isCancelled else { return nil }
            return recordFailure(error, of: server, sections: sections, at: failureDate, scheduledAt: scheduleNow(), for: interest)
        }
        guard !Task.isCancelled else { return nil }
        let previous = snapshots[id]
        let merged = previous?.merging(update) ?? update
        let updatedSections = Set(update.sectionDates.keys)
        var catchUpFrom: Int64?
        if let (batch, query) = recorder {
            let cursor = await acceptRecorderBatch(batch, query: query, for: id, at: update.timestamp)
            if query.limit > 0, batch.matchedCount > batch.receivedCount { catchUpFrom = cursor }
        }
        guard !Task.isCancelled else { return nil }
        await history.record(merged, sections: updatedSections)
        guard !Task.isCancelled else { return nil }
        await persistence?.record(merged, sections: updatedSections)
        guard !Task.isCancelled else { return nil }
        if updatedSections.contains(.core), let cpu = update.cpuPercent {
            sparklines[id, default: CPUSparkline()].append(HistoryPoint(date: update.timestamp, value: cpu))
        }
        if updatedSections.contains(.restarts), let containers = merged.containers {
            eventLogs[id, default: EventLog()].recordRestarts(containers, at: update.timestamp)
            publishEvents(of: id)
        }
        let scheduled = sections.contains(.recorder) ? updatedSections.union([.recorder]) : updatedSections
        planners[id, default: PollPlanner(cadences: cadences)].markPolled(scheduled, at: date, for: interest)
        if !updatedSections.contains(.restarts), Self.containerStatesChanged(from: previous, to: update) {
            planners[id]?.pullRestartsForward(for: interest)
        }
        health[id, default: ServerHealth()].recordSuccess(merged, thresholds: thresholds)
        snapshots[id] = merged
        lastUpdate[id] = merged.timestamp
        publishStatus(of: server)
        if let catchUpFrom { startRecorderCatchUp(server, since: catchUpFrom) }
        return nil
    }

    private func recorderQuery(for id: UUID) async -> RecorderQuery {
        let checksCron = recorderCron[id] == nil
        guard let persistence, await persistence.status == .ready else { return RecorderQuery(limit: 0, checksCron: checksCron) }
        let cursor = await persistence.recorderCursor(server: id) ?? 0
        return RecorderQuery(since: max(cursor, recorderSeen[id] ?? 0), limit: RecorderQuery.pollLimit, checksCron: checksCron)
    }

    private func acceptRecorderBatch(_ batch: RecorderBatch, query: RecorderQuery, for id: UUID, at date: Date) async -> Int64 {
        var cursor = query.since
        if query.limit > 0, let persistence {
            await persistence.recordRecorder(batch.lines, server: id)
            let stored = await persistence.recorderCursor(server: id)
            cursor = stored ?? cursor
            let tookValidLines = batch.lines.map(\.timestamp).max().map { (stored ?? 0) >= $0 } ?? true
            if tookValidLines, let latest = batch.latestTimestamp, latest > recorderSeen[id] ?? 0 {
                recorderSeen[id] = latest
            }
        }
        let next = max(cursor, recorderSeen[id] ?? 0)
        guard !Task.isCancelled else { return next }

        var header = batch.header
        if case let .installed(hash, cron, full, usedKiB) = batch.header {
            if recorderPresence[id]?.hash != hash { recorderPresence[id] = RecorderPresence(hash: hash, firstSeen: date) }
            if let cron { recorderCron[id] = cron }
            header = .installed(hash: hash, cronEntries: recorderCron[id], full: full, usedKiB: usedKiB)
        } else {
            recorderPresence[id] = nil
            recorderCron[id] = nil
        }
        let timestamp = max(cursor, batch.lines.map(\.timestamp).max() ?? 0)
        let status = RecorderStatus.evaluate(
            header, currentHash: try? RecorderScript.load().hash, knownHashes: RecorderScript.knownHashes,
            lastSample: timestamp > 0 ? Date(timeIntervalSince1970: Double(timestamp)) : nil,
            observedSince: query.limit > 0 ? recorderPresence[id]?.firstSeen : nil, at: date)
        if recorderStatuses[id] != status { recorderStatuses[id] = status }
        if status == .stale { recorderCron[id] = nil }
        return next
    }

    private func startRecorderCatchUp(_ server: ServerConfig, since: Int64) {
        let id = server.id
        guard !Task.isCancelled, recorderCatchUps[id] == nil, let recorderSource else { return }
        recorderCatchUps[id] = Task { [weak self] in
            await self?.catchUpRecorder(server, source: recorderSource, since: since)
        }
    }

    private func catchUpRecorder(_ server: ServerConfig, source: SSHMetricsSource, since: Int64) async {
        let id = server.id
        defer { recorderCatchUps[id] = nil }
        var cursor = since
        while !Task.isCancelled, await persistence?.status == .ready {
            let query = RecorderQuery(since: cursor, limit: RecorderQuery.catchUpLimit)
            let poll = try? await source.fetchWithRecorder(server, sections: [.recorder], query: query,
                                                          userInitiated: false, timeout: RecorderQuery.catchUpTimeout)
            guard !Task.isCancelled, let poll, let batch = poll.batch else { return }
            let next = await acceptRecorderBatch(batch, query: query, for: id, at: poll.snapshot.timestamp)
            guard !Task.isCancelled else { return }
            publishStatus(of: server)
            guard next > cursor, batch.matchedCount > batch.receivedCount else { return }
            cursor = next
        }
    }

    private func recordFailure(_ error: any Error, of server: ServerConfig, sections: Set<MetricSection>, at date: Date,
                               scheduledAt scheduleDate: Date, for interest: ServerInterest) -> Duration {
        planners[server.id, default: PollPlanner(cadences: cadences)].markFailed(sections, at: scheduleDate, for: interest)
        recorderCron[server.id] = nil
        let core = cadences.core(for: interest.level)
        if let rejection = ConnectionRejection(error) {
            health[server.id, default: ServerHealth()].recordRejection(rejection)
            publishStatus(of: server)
            return core
        }
        if date >= graceUntil { health[server.id, default: ServerHealth()].recordFailure(at: date) }
        publishStatus(of: server)
        let failures = health[server.id]?.consecutiveFailures ?? 0
        return failures >= thresholds.failuresUntilDown ? core : cadences.retry
    }

    private func delayUntilNextDue(_ id: UUID) -> Duration {
        let interest = interest.server(id)
        guard let next = planners[id]?.nextDue(for: interest, includingProvider: false) else {
            return cadences.core(for: interest.level)
        }
        return .seconds(max(0, next.timeIntervalSince(scheduleNow())))
    }

    private static func containerStatesChanged(from previous: MetricsSnapshot?, to update: MetricsSnapshot) -> Bool {
        guard update.sectionDates[.docker] != nil, let before = previous?.containers, let after = update.containers else { return false }
        let states = Dictionary(before.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
        return after.contains { container in states[container.id].map { $0 != container.state } ?? false }
    }

    private func nap(_ id: UUID, for interval: Duration, in slot: ReferenceWritableKeyPath<ServerMonitor, [UUID: Task<Void, any Error>]>) async {
        guard !Task.isCancelled, slot != \.naps || !refreshing.contains(id), interval > .zero else { return }
        let nap = Task { try await Task.sleep(for: interval) }
        self[keyPath: slot][id] = nap
        await withTaskCancellationHandler {
            _ = try? await nap.value
        } onCancel: {
            nap.cancel()
        }
        if self[keyPath: slot][id] == nap { self[keyPath: slot][id] = nil }
    }

    private func pollProvider(_ id: UUID) async -> Duration? {
        guard let server = server(id), let ref = server.provider else { return nil }
        let level = interest.server(id).level
        let date = scheduleNow()
        if planners[id, default: PollPlanner(cadences: cadences)].isProviderDue(at: date, for: level) {
            planners[id]?.markProviderPolled(at: date)
            let state = try? await (try? providers(server))?.machineState(ref)
            guard !Task.isCancelled else { return nil }
            if providerStates[id] != state { providerStates[id] = state }
        }
        guard let next = planners[id]?.nextProviderDue(for: interest.server(id).level) else { return nil }
        return .seconds(max(0, next.timeIntervalSince(scheduleNow())))
    }

    private func publishStatus(of server: ServerConfig) {
        let date = now()
        var status = health[server.id]?.status(thresholds: thresholds, now: date) ?? .unknown
        if recorderStatuses[server.id] == .modified {
            switch status {
            case .online: status = .attention([.recorderModified])
            case .attention(let reasons) where status.connectionRejection == nil:
                status = .attention(reasons + [.recorderModified])
            default: break
            }
        }
        if statuses[server.id] != status { statuses[server.id] = status }
        let events = alerts.ingest(serverID: server.id, name: server.name, status: status, at: date)
        guard !events.isEmpty else { return }
        let start: Date = if case .down(let since) = status { since } else { date }
        for event in events {
            eventLogs[server.id, default: EventLog()].record(event, at: event.isNewAlert ? start : date)
        }
        publishEvents(of: server.id)
        refreshActiveAlerts()
        if events.contains(where: \.isNewAlert) { newAlertCount += 1 }
        onAlertEvents(events)
    }

    private func publishEvents(of id: UUID) {
        let next = eventLogs[id]?.events ?? []
        if events[id] != next { events[id] = next }
    }

    private func refreshActiveAlerts() {
        let ids = Set(servers.map(\.id))
        let current = alerts.activeAlerts.filter { ids.contains($0.server.id) }
        if current != activeAlerts { activeAlerts = current }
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
