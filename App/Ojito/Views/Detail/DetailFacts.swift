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
    let events: [PrototypeEvent]
    let scenario: PrototypeScenario
    let thresholds: Thresholds
    let cores: Int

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

    @MainActor
    static func make(server: ServerConfig, store: MonitorStore) -> DetailFacts {
        let state = store.live(server.id)
        let scenario = store.isDemo ? PrototypeScenario.demo(for: server) : .troubled
        let isHealthyDemo = store.isDemo && scenario == .healthy
        let snapshot = isHealthyDemo ? state.snapshot.map(PrototypeData.healthy) : state.snapshot
        let status = state.status
        let alerts = store.activeAlerts.filter { $0.server.id == server.id }
        let reasons: [AttentionReason] = if case let .attention(list) = status { list } else { [] }
        let issues = reasons.compactMap { reason in
            issue(for: reason, alerts: alerts, snapshot: snapshot, demo: store.isDemo ? scenario : nil)
        }
        .sorted { ($0.severity == .critical ? 0 : 1, $0.since) < ($1.severity == .critical ? 0 : 1, $1.since) }
        return DetailFacts(
            server: server, status: status, snapshot: snapshot, issues: issues,
            events: store.isDemo ? PrototypeData.events(for: server) : [],
            scenario: scenario, thresholds: store.thresholds, cores: PrototypeData.cores(for: server))
    }

    private static func issue(for reason: AttentionReason, alerts: [ActiveAlert], snapshot: MetricsSnapshot?, demo: PrototypeScenario?) -> DetailIssue? {
        let key = key(for: reason)
        let alertSince = alerts.first { alert in
            if case let .attention(other) = alert.kind { return Self.key(for: other) == key }
            return false
        }?.since
        let since = demo.flatMap { PrototypeData.since(forIssue: key, scenario: $0) } ?? alertSince ?? .now
        switch reason {
        case .connectionRejected:
            return nil
        case .cpuHigh, .memoryHigh:
            return DetailIssue(id: key, severity: .warning, title: reason.summary, detail: "Mirá qué procesos la usan", since: since, tab: .processes, subject: .tab)
        case .diskHigh:
            return DetailIssue(id: key, severity: .warning, title: reason.summary, detail: nil, since: since, tab: .servicesAndDisks, subject: .tab)
        case .serverErrorsHigh:
            return DetailIssue(id: key, severity: .warning, title: reason.summary, detail: nil, since: since, tab: .traffic, subject: .tab)
        case let .serviceFailed(name):
            return DetailIssue(id: key, severity: .critical, title: reason.summary, detail: "systemd lo marcó como failed", since: since, tab: .servicesAndDisks, subject: .service(name))
        case let .containerUnhealthy(name, _), let .containerRestartLoop(name, _), let .containerHealthCheckFailed(name):
            let detail = demo.map { scenario in
                let extras = PrototypeData.containerExtras(name, scenario: scenario)
                return "\(extras.restartsLastHour) reinicios en la última hora · \(extras.totalRestarts) en total"
            }
            let title = demo == nil ? reason.summary : "\(name) está en un bucle de reinicios"
            let severity: IssueSeverity = if case .containerHealthCheckFailed = reason { .warning } else { .critical }
            return DetailIssue(id: key, severity: severity, title: title, detail: detail, since: since, tab: .containers, subject: .container(name))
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
