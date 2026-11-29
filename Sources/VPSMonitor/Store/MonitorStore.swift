import Foundation
import Observation
import VPSMonitorCore

/// Estado de la app. Versión mínima de la fundación: polling simple sobre cualquier
/// `MetricsSource`. I1 la extiende (MetricsHistory, AlertEngine, persistencia, acciones).
@MainActor
@Observable
final class MonitorStore {
    struct CPUPoint: Hashable { let date: Date; let value: Double }

    private(set) var servers: [ServerConfig]
    private(set) var snapshots: [UUID: MetricsSnapshot] = [:]
    private(set) var cpuHistory: [UUID: [CPUPoint]] = [:]
    private(set) var lastUpdate: [UUID: Date] = [:]
    private var failures: [UUID: (count: Int, first: Date)] = [:]
    private var cpuHighSince: [UUID: Date] = [:]

    /// Servidor abierto en Detalle: se pollea más seguido y en modo `.full`.
    var focusedServerID: UUID?
    var thresholds: Thresholds = .default
    var fastInterval: Duration = .seconds(2)
    var slowInterval: Duration = .seconds(10)

    let source: any MetricsSource
    let actions: any ServerActions
    private var pollers: [UUID: Task<Void, Never>] = [:]

    init(servers: [ServerConfig], source: any MetricsSource, actions: any ServerActions) {
        self.servers = servers
        self.source = source
        self.actions = actions
    }

    /// Fundación: siempre mock. I1 carga servers.json y usa SSH si hay servidores
    /// configurados, salvo que se pase `--mock`.
    static func bootstrap() -> MonitorStore {
        let mock = MockMetricsSource()
        let store = MonitorStore(servers: MockMetricsSource.servers, source: mock, actions: mock)
        store.start()
        return store
    }

    func status(of id: UUID) -> ServerStatus {
        let f = failures[id]
        return StatusEvaluator.evaluate(
            snapshot: snapshots[id],
            consecutiveFailures: f?.count ?? 0,
            firstFailureAt: f?.first,
            cpuHighSince: cpuHighSince[id],
            thresholds: thresholds)
    }

    var worstStatus: ServerStatus {
        servers.map { status(of: $0.id) }.max { $0.severity < $1.severity } ?? .unknown
    }

    func start() {
        for server in servers where pollers[server.id] == nil {
            let id = server.id
            pollers[id] = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    await self.poll(id)
                    let interval = self.focusedServerID == id ? self.fastInterval : self.slowInterval
                    try? await Task.sleep(for: interval)
                }
            }
        }
    }

    func stop() {
        pollers.values.forEach { $0.cancel() }
        pollers.removeAll()
    }

    private func poll(_ id: UUID) async {
        guard let server = servers.first(where: { $0.id == id }) else { return }
        let mode: PollMode = focusedServerID == id ? .full : .light
        do {
            let snap = try await source.fetch(server, mode: mode)
            snapshots[id] = snap
            lastUpdate[id] = snap.timestamp
            failures[id] = nil
            if let cpu = snap.cpuPercent {
                var h = cpuHistory[id, default: []]
                h.append(CPUPoint(date: snap.timestamp, value: cpu))
                if h.count > 450 { h.removeFirst(h.count - 450) } // 15 min a 2 s
                cpuHistory[id] = h
                if cpu >= thresholds.cpuPercent { cpuHighSince[id] = cpuHighSince[id] ?? snap.timestamp }
                else { cpuHighSince[id] = nil }
            }
        } catch {
            let prev = failures[id]
            failures[id] = (count: (prev?.count ?? 0) + 1, first: prev?.first ?? .now)
        }
    }
}
