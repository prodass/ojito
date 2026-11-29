import Foundation
import OjitoCore

@MainActor
final class AlertMonitor {
    static let shared = AlertMonitor()

    private weak var store: MonitorStore?

    var activeAlerts: [ActiveAlert] { store?.activeAlerts ?? [] }
    var newAlertCount: Int { store?.newAlertCount ?? 0 }

    func start(store: MonitorStore) {
        self.store = store
    }
}
