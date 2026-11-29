import Foundation
import Observation
import OjitoCore

@MainActor
@Observable
final class AlertMonitor {
    static let shared = AlertMonitor()

    private(set) var activeAlerts: [ActiveAlert] = []
    private(set) var newAlertCount = 0

    @ObservationIgnored private var engine = AlertEngine()
    @ObservationIgnored private var loop: Task<Void, Never>?

    private static let interval: Duration = .seconds(2)

    func start(store: MonitorStore) {
        guard loop == nil else { return }
        loop = Task { [weak self, weak store] in
            while !Task.isCancelled {
                guard let self, let store else { return }
                self.check(store)
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    private func check(_ store: MonitorStore) {
        let now = Date.now
        let events = store.servers.flatMap { server in
            engine.ingest(serverID: server.id, name: server.name, status: store.status(of: server.id), at: now)
        }
        guard !events.isEmpty else { return }
        let alerts = engine.activeAlerts
        if alerts != activeAlerts { activeAlerts = alerts }
        if events.contains(where: \.isNewAlert) { newAlertCount += 1 }
        NotificationService.shared.post(events)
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
