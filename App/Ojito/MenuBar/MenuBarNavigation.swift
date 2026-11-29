import Foundation
import Observation

@MainActor
@Observable
final class MenuBarNavigation {
    static let shared = MenuBarNavigation()

    private(set) var pendingServerID: UUID?

    func showDetail(of serverID: UUID) {
        pendingServerID = serverID
    }

    func consume() -> UUID? {
        defer { pendingServerID = nil }
        return pendingServerID
    }
}
