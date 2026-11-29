import Foundation

public struct AlertServer: Hashable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

public enum AlertEvent: Hashable, Sendable {
    case raised(AlertServer, AttentionReason)
    case resolved(AlertServer, AttentionReason)
    case serverDown(AlertServer)
    case serverRecovered(AlertServer)

    public var server: AlertServer {
        switch self {
        case .raised(let server, _), .resolved(let server, _), .serverDown(let server), .serverRecovered(let server): server
        }
    }

    public var title: String { server.name }

    public var body: String {
        switch self {
        case .raised(_, let reason): reason.summary
        case .resolved(_, let reason): "Se normalizó: \(reason.summary.lowercasedFirst)"
        case .serverDown: "No responde"
        case .serverRecovered: "Se recuperó"
        }
    }
}

public struct ActiveAlert: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case down
        case attention(AttentionReason)
    }

    public var server: AlertServer
    public var kind: Kind
    public var since: Date

    public var id: String {
        switch kind {
        case .down: "\(server.id)/down"
        case .attention(let reason): "\(server.id)/\(reason.alertKey)"
        }
    }

    public var summary: String {
        switch kind {
        case .down: "No responde"
        case .attention(let reason): reason.summary
        }
    }
}

public struct AlertEngine: Sendable {
    private struct ServerState: Sendable {
        var server: AlertServer
        var down: Date?
        var reasons: [(key: String, reason: AttentionReason, since: Date)] = []
    }

    private var states: [UUID: ServerState] = [:]
    private var order: [UUID] = []

    public init() {}

    public mutating func ingest(serverID: UUID, name: String, status: ServerStatus, at date: Date) -> [AlertEvent] {
        if states[serverID] == nil { order.append(serverID) }
        var state = states[serverID] ?? ServerState(server: AlertServer(id: serverID, name: name))
        state.server.name = name
        defer { states[serverID] = state }

        switch status {
        case .unknown:
            return []
        case .down(let since):
            guard state.down == nil else { return [] }
            state.down = since
            return [.serverDown(state.server)]
        case .online:
            return recover(&state) + diff(&state, with: [], at: date)
        case .attention(let reasons):
            return recover(&state) + diff(&state, with: reasons, at: date)
        }
    }

    public var activeAlerts: [ActiveAlert] {
        let servers = order.compactMap { states[$0] }
        let down = servers.compactMap { state in
            state.down.map { ActiveAlert(server: state.server, kind: .down, since: $0) }
        }
        let attention = servers.filter { $0.down == nil }.flatMap { state in
            state.reasons.map { ActiveAlert(server: state.server, kind: .attention($0.reason), since: $0.since) }
        }
        return down + attention
    }

    private func recover(_ state: inout ServerState) -> [AlertEvent] {
        guard state.down != nil else { return [] }
        state.down = nil
        return [.serverRecovered(state.server)]
    }

    private func diff(_ state: inout ServerState, with reasons: [AttentionReason], at date: Date) -> [AlertEvent] {
        let previous = state.reasons
        let incomingKeys = Set(reasons.map(\.alertKey))
        var raised: [AlertEvent] = []
        var next = previous.filter { incomingKeys.contains($0.key) }

        for reason in reasons {
            let key = reason.alertKey
            if let index = next.firstIndex(where: { $0.key == key }) {
                next[index].reason = reason
            } else {
                next.append((key, reason, date))
                raised.append(.raised(state.server, reason))
            }
        }

        let resolved = previous
            .filter { !incomingKeys.contains($0.key) }
            .map { AlertEvent.resolved(state.server, $0.reason) }
        state.reasons = next
        return raised + resolved
    }
}

extension AttentionReason {
    var alertKey: String {
        switch self {
        case .cpuHigh: "cpu"
        case .memoryHigh: "memory"
        case .diskHigh(let mountPoint, _): "disk:\(mountPoint)"
        case .serviceFailed(let name): "service:\(name)"
        case .containerUnhealthy(let name, _), .containerRestartLoop(let name, _), .containerHealthCheckFailed(let name):
            "container:\(name)"
        case .serverErrorsHigh: "nginx:5xx"
        case .recorderModified: "recorder:integrity"
        case .connectionRejected: "connection"
        }
    }

    public var summary: String {
        switch self {
        case .cpuHigh(let percent): "CPU al \(Int(percent.rounded()))%"
        case .memoryHigh(let percent): "RAM al \(Int(percent.rounded()))%"
        case .diskHigh(let mountPoint, let percent): "Disco al \(Int(percent.rounded()))% en \(mountPoint)"
        case .serviceFailed(let name): "Falló el servicio \(name)"
        case .containerUnhealthy(let name, let state):
            state == .restarting ? "El contenedor \(name) se está reiniciando" : "El contenedor \(name) está caído"
        case .containerRestartLoop(let name, let restarts): "El contenedor \(name) se reinició \(restarts) veces en 5 min"
        case .containerHealthCheckFailed(let name): "El contenedor \(name) no pasa su chequeo de salud"
        case .serverErrorsHigh(let percent): "nginx respondió 5xx en el \(Int(percent.rounded()))% de los pedidos (5 min)"
        case .recorderModified: "El script del grabador cambió por fuera de Ojito"
        case .connectionRejected(let rejection): rejection.message
        }
    }
}

extension String {
    public var lowercasedFirst: String {
        let firstWord = prefix { $0 != " " }
        guard firstWord != firstWord.uppercased() else { return self }
        return prefix(1).lowercased() + dropFirst()
    }
}
