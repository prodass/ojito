import Foundation
import OjitoCore

enum PrototypeScenario {
    case troubled, healthy

    static let healthyServer = "api-prod-01"

    static func demo(for server: ServerConfig) -> PrototypeScenario {
        server.name == healthyServer ? .healthy : .troubled
    }
}

struct PrototypeEvent: Identifiable, Hashable {
    enum Kind: Hashable {
        case alert(IssueSeverity)
        case restart
        case outage
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String
    let start: Date
    let end: Date?

    var isOpen: Bool { end == nil && kind != .restart }
}

struct PrototypeContainerExtras {
    let memoryLimit: UInt64?
    let totalRestarts: Int
    let restartsLastHour: Int
    var lastMemory: UInt64?
}

enum PrototypeData {
    static let reference = Date.now

    static func cores(for server: ServerConfig) -> Int {
        switch server.provider?.planLabel {
        case "CX22", "2 GB": 2
        case "4 GB": 2
        default: 4
        }
    }

    static let troubledServer = "web-prod-01"

    static func events(for server: ServerConfig) -> [PrototypeEvent] {
        switch server.name {
        case troubledServer: events(.troubled)
        case PrototypeScenario.healthyServer: events(.healthy)
        default: []
        }
    }

    static func events(_ scenario: PrototypeScenario) -> [PrototypeEvent] {
        let now = reference
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        switch scenario {
        case .troubled:
            return [
                PrototypeEvent(id: "worker-restart-2", kind: .restart, title: "worker se reinició", detail: "Salió con código 137 (sin memoria)", start: ago(4), end: nil),
                PrototypeEvent(id: "worker-restart-1", kind: .restart, title: "worker se reinició", detail: "Salió con código 137 (sin memoria)", start: ago(12), end: nil),
                PrototypeEvent(id: "worker-loop", kind: .alert(.critical), title: "worker entró en bucle de reinicios", detail: "6 reinicios en la última hora", start: ago(47), end: nil),
                PrototypeEvent(id: "backup-failed", kind: .alert(.critical), title: "Falló el servicio backup.timer", detail: "ExecStart terminó con estado 1", start: ago(130), end: nil),
                PrototypeEvent(id: "app-restart", kind: .restart, title: "app se reinició", detail: "Deploy de ghcr.io/simix/app:2.4.1", start: ago(200), end: nil),
                PrototypeEvent(id: "cpu-high", kind: .alert(.warning), title: "CPU al 93 %", detail: "Sostenida más de 2 min", start: ago(340), end: ago(328)),
                PrototypeEvent(id: "outage", kind: .outage, title: "Sin respuesta", detail: "3 polls fallidos seguidos", start: ago(1_140), end: ago(1_137)),
            ]
        case .healthy:
            return [
                PrototypeEvent(id: "cpu-high", kind: .alert(.warning), title: "CPU al 91 %", detail: "Sostenida más de 2 min", start: ago(185), end: ago(178)),
                PrototypeEvent(id: "app-restart", kind: .restart, title: "app se reinició", detail: "Deploy de ghcr.io/simix/app:2.4.1", start: ago(540), end: nil),
                PrototypeEvent(id: "outage", kind: .outage, title: "Sin respuesta", detail: "3 polls fallidos seguidos", start: ago(1_200), end: ago(1_197)),
            ]
        }
    }

    static func since(forIssue key: String, scenario: PrototypeScenario) -> Date? {
        let id: String? = switch key {
        case "container:worker": "worker-loop"
        case "service:backup.timer": "backup-failed"
        default: nil
        }
        return events(scenario).first { $0.id == id }?.start
    }


    static func healthy(_ snapshot: MetricsSnapshot) -> MetricsSnapshot {
        var copy = snapshot
        if (snapshot.containers ?? []).isEmpty {
            copy.containers = healthyContainers()
        }
        if snapshot.traffic == nil {
            copy.traffic = healthyTraffic(now: snapshot.timestamp)
        }
        copy.services = snapshot.services.map { ServiceInfo(name: $0.name, state: .active) }
        return copy
    }

    private static func healthyContainers() -> [ContainerInfo] {
        let started = reference.addingTimeInterval(-9 * 86_400)
        return [
            ContainerInfo(id: "b1", name: "api", image: "ghcr.io/simix/api:3.8.0", state: .running, cpuPercent: 31.4,
                          memoryBytes: 1_610_612_736, restartCount: 0, health: .healthy, ports: ["3000/tcp"], startedAt: started),
            ContainerInfo(id: "b2", name: "postgres", image: "postgres:17-alpine", state: .running, cpuPercent: 8.2,
                          memoryBytes: 612 << 20, restartCount: 0, health: .healthy, ports: ["5432/tcp"], startedAt: started),
            ContainerInfo(id: "b3", name: "redis", image: "redis:7.4", state: .running, cpuPercent: 1.1,
                          memoryBytes: 74 << 20, restartCount: 0, health: .healthy, ports: ["6379/tcp"], startedAt: started),
            ContainerInfo(id: "b4", name: "caddy", image: "caddy:2.9-alpine", state: .running, cpuPercent: 0.6,
                          memoryBytes: 42 << 20, restartCount: 0, ports: ["80→80/tcp", "443→443/tcp"], startedAt: started),
        ]
    }

    private static func healthyTraffic(now: Date) -> TrafficSummary {
        let currentMinute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        let minutes = (0..<30).map { offset in
            let requests = 920 + Int(140 * sin(Double(offset) / 5)) + Int(40 * sin(Double(offset) * 1.7))
            return TrafficSummary.Minute(date: currentMinute - Double(29 - offset) * 60, requests: requests, serverErrors: offset % 9 == 0 ? 1 : 0)
        }
        let total = minutes.reduce(0) { $0 + $1.requests }
        let errors = minutes.reduce(0) { $0 + $1.serverErrors }
        return TrafficSummary(
            access: .available,
            minutes: minutes,
            statuses: .init(success: total * 91 / 100, redirect: total * 4 / 100, clientError: total * 5 / 100 - errors, serverError: errors),
            topPaths: [.init(value: "/v1/orders", count: total * 38 / 100), .init(value: "/v1/catalog", count: total * 21 / 100),
                       .init(value: "/v1/auth/refresh", count: total * 9 / 100), .init(value: "/healthz", count: total * 6 / 100)],
            topClients: [.init(value: "198.51.100.20", count: total * 17 / 100), .init(value: "203.0.113.61", count: total * 9 / 100),
                         .init(value: "198.51.100.45", count: total * 5 / 100)],
            bytesServed: UInt64(total) * 9_800)
    }

    static func containerExtras(_ name: String, scenario: PrototypeScenario) -> PrototypeContainerExtras {
        switch name {
        case "nginx": PrototypeContainerExtras(memoryLimit: 256 << 20, totalRestarts: 0, restartsLastHour: 0)
        case "app": PrototypeContainerExtras(memoryLimit: 2 << 30, totalRestarts: 1, restartsLastHour: 0)
        case "redis": PrototypeContainerExtras(memoryLimit: 512 << 20, totalRestarts: 0, restartsLastHour: 0)
        case "worker" where scenario == .troubled: PrototypeContainerExtras(memoryLimit: 512 << 20, totalRestarts: 14, restartsLastHour: 6, lastMemory: 508 << 20)
        case "worker": PrototypeContainerExtras(memoryLimit: 512 << 20, totalRestarts: 2, restartsLastHour: 0)
        case "api": PrototypeContainerExtras(memoryLimit: 3 << 30, totalRestarts: 0, restartsLastHour: 0)
        case "postgres": PrototypeContainerExtras(memoryLimit: 1 << 30, totalRestarts: 0, restartsLastHour: 0)
        case "caddy": PrototypeContainerExtras(memoryLimit: 128 << 20, totalRestarts: 0, restartsLastHour: 0)
        default: PrototypeContainerExtras(memoryLimit: nil, totalRestarts: 0, restartsLastHour: 0)
        }
    }

    static func containerTrend(_ name: String, current: Double, count: Int = 30) -> [Double] {
        let seed = Double(name.unicodeScalars.reduce(0) { $0 + Int($1.value) })
        return wave(seed: seed, count: count, center: current, amplitude: max(current * 0.35, 0.6))
    }

    static func diskTrend(percent: Double, count: Int = 30) -> [Double] {
        (0..<count).map { index in
            percent - Double(count - 1 - index) * diskGrowthPerDay / 2 + sin(Double(index) * 0.9) * 0.15
        }
    }

    static let diskGrowthPerDay = 0.6

    static func daysUntilFull(percent: Double) -> Int? {
        guard percent < 100 else { return 0 }
        return Int(((100 - percent) / diskGrowthPerDay).rounded())
    }

    static func backfill(_ points: [ChartPoint], window: ClosedRange<Date>, seed: Double, amplitude: Double) -> [ChartPoint] {
        guard let first = points.first, first.date > window.lowerBound.addingTimeInterval(30) else { return points }
        let span = first.date.timeIntervalSince(window.lowerBound)
        let count = 120
        let step = span / Double(count)
        let anchor = first.value
        let filler = (0..<count).map { index -> ChartPoint in
            let date = window.lowerBound.addingTimeInterval(Double(index) * step)
            let t = date.timeIntervalSinceReferenceDate
            let value = anchor + amplitude * (sin(t / 97 + seed) * 0.6 + sin(t / 23 + seed * 2) * 0.3 + sin(t / 7 + seed * 3) * 0.1)
            return ChartPoint(date: date, value: max(0, value))
        }
        return filler + points
    }

    private static func wave(seed: Double, count: Int, center: Double, amplitude: Double) -> [Double] {
        (0..<count).map { index in
            let x = Double(index)
            return max(0, center + amplitude * (sin(x / 3 + seed) * 0.6 + sin(x / 1.3 + seed * 2) * 0.4))
        }
    }
}
