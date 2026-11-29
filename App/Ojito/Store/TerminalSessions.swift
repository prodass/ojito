import AppKit
import Observation
import OjitoCore

@MainActor
@Observable
final class TerminalSessions {
    private(set) var dialer: TerminalDialer?
    private var connections: [UUID: TerminalConnection] = [:]
    private var windowed: Set<UUID> = []
    @ObservationIgnored private var terminationObserver: NotificationCenter.ObservationToken?

    init() {
        terminationObserver = NotificationCenter.default.addObserver(of: NSApplication.shared, for: .willTerminate) { [weak self] _ in
            self?.closeAll()
        }
    }

    var isAvailable: Bool { dialer != nil }

    func connection(for id: UUID) -> TerminalConnection? {
        connections[id]
    }

    func isWindowed(_ id: UUID) -> Bool {
        windowed.contains(id)
    }

    func setWindowed(_ id: UUID, _ isWindowed: Bool) {
        if isWindowed {
            windowed.insert(id)
        } else {
            windowed.remove(id)
        }
    }

    func open(_ server: ServerConfig) {
        guard let dialer, connections[server.id] == nil else { return }
        let connection = TerminalConnection(dialer: dialer)
        connections[server.id] = connection
        connection.start(server)
    }

    func close(_ id: UUID) {
        connections.removeValue(forKey: id)?.close()
    }

    func use(_ dialer: TerminalDialer?) {
        closeAll()
        self.dialer = dialer
    }

    func closeAll() {
        let open = connections.values
        connections = [:]
        open.forEach { $0.close() }
    }
}
