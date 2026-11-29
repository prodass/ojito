import Foundation
import Observation

@MainActor
@Observable
final class DetailModel {
    private(set) var facts: DetailFacts?

    @ObservationIgnored private let store: MonitorStore
    @ObservationIgnored let serverID: UUID
    @ObservationIgnored private var isActive = false

    init(store: MonitorStore, serverID: UUID) {
        self.store = store
        self.serverID = serverID
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        refresh()
    }

    func stop() {
        isActive = false
    }

    private func refresh() {
        guard isActive else { return }
        let next = withObservationTracking {
            store.server(serverID).map { DetailFacts.make(server: $0, store: store) }
        } onChange: { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        if next != facts { facts = next }
    }
}
