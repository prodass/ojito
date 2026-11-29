import SwiftUI
import OjitoCore

enum IssueSeverity: Hashable {
    case critical, warning

    var color: Color { self == .critical ? Theme.Colors.danger : Theme.Colors.warn }
    var textColor: Color { self == .critical ? Theme.Colors.dangerText : Theme.Colors.warnText }
    var symbol: String { self == .critical ? "xmark.octagon.fill" : "exclamationmark.triangle.fill" }
    var label: String { self == .critical ? "Crítico" : "Atención" }
}

struct DetailIssue: Identifiable, Hashable {
    enum Subject: Hashable {
        case container(String)
        case service(String)
        case tab
    }

    let id: String
    let severity: IssueSeverity
    let title: String
    let detail: String?
    let since: Date
    let tab: DetailTab
    let subject: Subject
}

struct DetailFacts: Equatable {
    let server: ServerConfig
    let status: ServerStatus
    let snapshot: MetricsSnapshot?
    let issues: [DetailIssue]
    let events: [ServerEvent]
    let thresholds: Thresholds

    static let recentRestartWindow: TimeInterval = 60 * 60

    var cores: Int? { snapshot?.cpuCores }

    var problemTabs: [DetailTab: IssueSeverity] {
        issues.reduce(into: [:]) { result, issue in
            if result[issue.tab] != .critical { result[issue.tab] = issue.severity }
        }
    }

    var problemCount: Int {
        issues.count + (status.connectionRejection == nil ? 0 : 1) + (isDown ? 1 : 0)
    }

    var isDown: Bool {
        if case .down = status { return true }
        return false
    }

    var lastNews: Date? {
        events.map { $0.end ?? $0.start }.max()
    }

    func recentRestarts(of container: String) -> Int {
        events.restarts(of: container, since: (snapshot?.timestamp ?? .now) - Self.recentRestartWindow)
    }

    @MainActor
    static func make(server: ServerConfig, store: MonitorStore) -> DetailFacts {
        let state = store.live(server.id)
        let snapshot = state.snapshot
        let status = state.status
        let events = state.events
        let alerts = store.activeAlerts.filter { $0.server.id == server.id }
        let reasons: [AttentionReason] = if case let .attention(list) = status { list } else { [] }
        let partial = DetailFacts(server: server, status: status, snapshot: snapshot, issues: [], events: events, thresholds: store.thresholds)
        let issues = reasons.compactMap { partial.issue(for: $0, alerts: alerts) }
            .sorted { ($0.severity == .critical ? 0 : 1, $0.since) < ($1.severity == .critical ? 0 : 1, $1.since) }
        return DetailFacts(server: server, status: status, snapshot: snapshot, issues: issues, events: events, thresholds: store.thresholds)
    }

    private func issue(for reason: AttentionReason, alerts: [ActiveAlert]) -> DetailIssue? {
        let key = Self.key(for: reason)
        let alertSince = alerts.first { alert in
            if case let .attention(other) = alert.kind { return Self.key(for: other) == key }
            return false
        }?.since
        let openSince = events.last { $0.isOpen && Self.key(for: $0) == key }?.start
        let since = openSince ?? alertSince ?? snapshot?.timestamp ?? .now
        switch reason {
        case .connectionRejected:
            return nil
        case .recorderModified:
            return DetailIssue(id: key, severity: .critical, title: reason.summary, detail: nil, since: since, tab: .summary, subject: .tab)
        case .cpuHigh, .memoryHigh:
            return DetailIssue(id: key, severity: .warning, title: reason.summary, detail: "Mirá qué procesos la usan", since: since, tab: .processes, subject: .tab)
        case .diskHigh:
            return DetailIssue(id: key, severity: .warning, title: reason.summary, detail: nil, since: since, tab: .servicesAndDisks, subject: .tab)
        case .serverErrorsHigh:
            return DetailIssue(id: key, severity: .warning, title: reason.summary, detail: nil, since: since, tab: .traffic, subject: .tab)
        case let .serviceFailed(name):
            return DetailIssue(id: key, severity: .critical, title: reason.summary, detail: "systemd lo marcó como failed", since: since, tab: .servicesAndDisks, subject: .service(name))
        case let .containerUnhealthy(name, _), let .containerRestartLoop(name, _), let .containerHealthCheckFailed(name):
            let severity: IssueSeverity = if case .containerHealthCheckFailed = reason { .warning } else { .critical }
            return DetailIssue(id: key, severity: severity, title: reason.summary, detail: restartDetail(of: name), since: since,
                               tab: .containers, subject: .container(name))
        }
    }

    private func restartDetail(of name: String) -> String? {
        guard let total = snapshot?.containers?.first(where: { $0.name == name })?.restartCount else { return nil }
        let recent = recentRestarts(of: name)
        let recentText = recent == 1 ? "1 reinicio en la última hora" : "\(recent) reinicios en la última hora"
        return "\(recentText) · \(total) en total"
    }

    static func key(for event: ServerEvent) -> String? {
        switch event.kind {
        case .alert(let reason): key(for: reason)
        case .outage: "down"
        case .restart: nil
        }
    }

    static func key(for reason: AttentionReason) -> String {
        switch reason {
        case .cpuHigh: "cpu"
        case .memoryHigh: "memory"
        case let .diskHigh(mountPoint, _): "disk:\(mountPoint)"
        case let .serviceFailed(name): "service:\(name)"
        case let .containerUnhealthy(name, _), let .containerRestartLoop(name, _), let .containerHealthCheckFailed(name): "container:\(name)"
        case .serverErrorsHigh: "nginx:5xx"
        case .recorderModified: "recorder:integrity"
        case .connectionRejected: "connection"
        }
    }

    static let warningMargin: Double = 10

    static func needsAttention(_ container: ContainerInfo) -> Bool {
        container.state != .running || container.health == .unhealthy
    }
}

enum Trend {
    case up, down, flat

    init(_ values: [Double]) {
        guard values.count >= 4, let last = values.last else { self = .flat; return }
        let head = values.prefix(values.count / 2)
        let average = head.reduce(0, +) / Double(head.count)
        let delta = last - average
        let tolerance = max(abs(average) * 0.08, 0.5)
        self = delta > tolerance ? .up : delta < -tolerance ? .down : .flat
    }

    var symbol: String {
        switch self {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .flat: "arrow.right"
        }
    }

    var label: String {
        switch self {
        case .up: "subiendo"
        case .down: "bajando"
        case .flat: "estable"
        }
    }
}
