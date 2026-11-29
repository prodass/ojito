import Foundation

/// Datos de los mockups (docs/design/mockups) con variación leve en cada poll.
/// La UI lo usa cuando no hay servidores configurados o con `--mock`.
public struct MockMetricsSource: MetricsSource, ServerActions {
    public struct MockError: Error {}

    public init() {}

    private static let demoAuth = AuthMethod.privateKeyFile(path: "~/.ssh/id_ed25519")

    public static let servers: [ServerConfig] = [
        ServerConfig(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "web-prod-01", host: "203.0.113.14", auth: demoAuth,
                     provider: ProviderRef(kind: .hetzner, machineID: "1", planLabel: "CX32")),
        ServerConfig(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "api-prod-01", host: "203.0.113.27", auth: demoAuth,
                     provider: ProviderRef(kind: .hetzner, machineID: "2", planLabel: "CX22")),
        ServerConfig(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "db-01", host: "198.51.100.8", auth: demoAuth,
                     provider: ProviderRef(kind: .digitalOcean, machineID: "3", planLabel: "4 GB")),
        ServerConfig(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "staging-01", host: "198.51.100.52", auth: demoAuth,
                     provider: ProviderRef(kind: .vultr, machineID: "4", planLabel: "2 GB")),
    ]

    struct Base {
        var cpu: Double, ramPct: Double, ramGB: Double, diskPct: Double, diskGB: Double, rx: Double, tx: Double, uptimeDays: Double
        var cores: Int, diskGrowthPerDay: Double
    }

    static let bases: [String: Base] = [
        "web-prod-01": Base(cpu: 34, ramPct: 61, ramGB: 8, diskPct: 48, diskGB: 80, rx: 2.4, tx: 0.8, uptimeDays: 42, cores: 4, diskGrowthPerDay: 0.6),
        "api-prod-01": Base(cpu: 58, ramPct: 72, ramGB: 4, diskPct: 39, diskGB: 40, rx: 3.1, tx: 1.9, uptimeDays: 42, cores: 2, diskGrowthPerDay: 0),
        "db-01": Base(cpu: 22, ramPct: 81, ramGB: 4, diskPct: 91, diskGB: 80, rx: 0.6, tx: 0.4, uptimeDays: 118, cores: 2, diskGrowthPerDay: 1.4),
    ]

    static let launch = Date.now

    public func fetch(_ server: ServerConfig, sections: Set<MetricSection>, userInitiated: Bool) async throws -> MetricsSnapshot {
        try await Task.sleep(for: .milliseconds(Int.random(in: 40...160)))
        guard let b = Self.bases[server.name] else { throw MockError() } // staging-01: caído
        let gb: Double = 1_073_741_824
        let jitter = { (v: Double, r: Double) in max(0, min(100, v + Double.random(in: -r...r))) }
        let ramTotal = b.ramGB * gb
        let diskTotal = b.diskGB * gb
        return MetricsSnapshot(
            serverID: server.id,
            cpuPercent: jitter(b.cpu, 6),
            load: LoadAverage(one: 1.12, five: 0.98, fifteen: 0.87),
            memory: MemoryUsage(usedBytes: UInt64(ramTotal * jitter(b.ramPct, 1) / 100), totalBytes: UInt64(ramTotal)),
            swap: MemoryUsage(usedBytes: 0, totalBytes: UInt64(2 * gb)),
            disks: [DiskUsage(mountPoint: "/", usedBytes: UInt64(diskTotal * b.diskPct / 100), totalBytes: UInt64(diskTotal))],
            network: NetworkRate(rxBytesPerSecond: b.rx * 1_048_576 * Double.random(in: 0.8...1.2),
                                 txBytesPerSecond: b.tx * 1_048_576 * Double.random(in: 0.8...1.2)),
            uptime: b.uptimeDays * 86_400,
            osName: "Ubuntu 24.04.1 LTS",
            containers: Self.containers(for: server.name, now: .now, wave: { jitter($0, $0 * 0.3) }),
            services: [
                ServiceInfo(name: "docker", state: .active),
                ServiceInfo(name: "ssh", state: .active),
                ServiceInfo(name: "fail2ban", state: .active),
                ServiceInfo(name: "ufw", state: .active),
            ] + (server.name == "web-prod-01" ? [ServiceInfo(name: "backup.timer", state: .failed)] : []),
            processes: sections.contains(.processes) ? Self.processes(jitter: jitter) : nil,
            traffic: sections.contains(.nginx) ? Self.traffic(for: server.name) : nil,
            sections: sections,
            cpuCores: b.cores,
            cpuBreakdown: Self.cpuBreakdown(for: server.name, wave: Double.random(in: -1...1))
        )
    }

    public func forget(_ serverID: UUID) async {}

    private static func processes(jitter: (Double, Double) -> Double) -> [ProcessUsage] {
        [
            ProcessUsage(pid: 1287, name: "java", cpuPercent: jitter(18, 5), memoryPercent: 22.4),
            ProcessUsage(pid: 942, name: "nginx", cpuPercent: jitter(4, 2), memoryPercent: 1.1),
            ProcessUsage(pid: 1530, name: "redis-server", cpuPercent: jitter(2, 1), memoryPercent: 3.2),
            ProcessUsage(pid: 611, name: "dockerd", cpuPercent: jitter(1.5, 0.5), memoryPercent: 2.6),
            ProcessUsage(pid: 1, name: "systemd", cpuPercent: 0.1, memoryPercent: 0.3),
        ]
    }

    static func containers(for name: String, now: Date, wave: (Double) -> Double) -> [ContainerInfo] {
        let mib: UInt64 = 1 << 20
        let gib: UInt64 = 1 << 30
        switch name {
        case "web-prod-01":
            return [
                ContainerInfo(id: "a1", name: "nginx", image: "nginx:1.27-alpine", state: .running, cpuPercent: wave(2),
                              memoryBytes: 38 * mib, restartCount: 0, ports: ["80→80/tcp", "443→443/tcp"], startedAt: launch - 3 * 86_400,
                              memoryLimitBytes: 256 * mib),
                ContainerInfo(id: "a2", name: "app", image: "ghcr.io/simix/app:2.4.1", state: .running, cpuPercent: wave(24),
                              memoryBytes: 1_288_490_188, restartCount: 1, health: .healthy, ports: ["8080/tcp"], startedAt: launch - 200 * 60,
                              memoryLimitBytes: 2 * gib),
                ContainerInfo(id: "a3", name: "redis", image: "redis:7.4", state: .running, cpuPercent: wave(1),
                              memoryBytes: 96 * mib, restartCount: 0, health: .healthy, ports: ["6379/tcp"], startedAt: launch - 3 * 86_400,
                              memoryLimitBytes: 512 * mib),
                ContainerInfo(id: "a4", name: "worker", image: "ghcr.io/simix/worker:2.4.1", state: .restarting,
                              restartCount: workerRestarts(at: now), startedAt: launch - 4 * 60, memoryLimitBytes: 512 * mib),
            ]
        case "api-prod-01":
            let started = launch - 540 * 60
            return [
                ContainerInfo(id: "b1", name: "api", image: "ghcr.io/simix/api:3.8.0", state: .running, cpuPercent: wave(31),
                              memoryBytes: 1_610_612_736, restartCount: 1, health: .healthy, ports: ["3000/tcp"], startedAt: started,
                              memoryLimitBytes: 3 * gib),
                ContainerInfo(id: "b2", name: "postgres", image: "postgres:17-alpine", state: .running, cpuPercent: wave(8),
                              memoryBytes: 612 * mib, restartCount: 0, health: .healthy, ports: ["5432/tcp"], startedAt: launch - 9 * 86_400,
                              memoryLimitBytes: gib),
                ContainerInfo(id: "b3", name: "redis", image: "redis:7.4", state: .running, cpuPercent: wave(1.1),
                              memoryBytes: 74 * mib, restartCount: 0, health: .healthy, ports: ["6379/tcp"], startedAt: launch - 9 * 86_400,
                              memoryLimitBytes: 512 * mib),
                ContainerInfo(id: "b4", name: "caddy", image: "caddy:2.9-alpine", state: .running, cpuPercent: wave(0.6),
                              memoryBytes: 42 * mib, restartCount: 0, ports: ["80→80/tcp", "443→443/tcp"], startedAt: launch - 9 * 86_400,
                              memoryLimitBytes: 128 * mib),
            ]
        default:
            return []
        }
    }

    static func workerRestarts(at now: Date) -> Int {
        14 + max(0, Int(now.timeIntervalSince(launch) / 480))
    }

    private static func traffic(for name: String) -> TrafficSummary? {
        switch name {
        case "web-prod-01": troubledTraffic()
        case "api-prod-01": healthyTraffic()
        default: nil
        }
    }

    private static func healthyTraffic(now: Date = .now) -> TrafficSummary {
        let currentMinute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        let minutes = (0..<30).map { offset in
            let requests = 920 + Int(140 * sin(Double(offset) / 5)) + Int.random(in: -40...40)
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

    private static func troubledTraffic(now: Date = .now) -> TrafficSummary {
        let currentMinute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        let minutes = (0..<30).map { offset in
            let requests = 380 + Int(120 * sin(Double(offset) / 4)) + Int.random(in: -30...30)
            return TrafficSummary.Minute(date: currentMinute - Double(29 - offset) * 60, requests: requests,
                                         serverErrors: offset > 26 ? Int.random(in: 0...6) : Int.random(in: 0...1))
        }
        let total = minutes.reduce(0) { $0 + $1.requests }
        let errors = minutes.reduce(0) { $0 + $1.serverErrors }
        return TrafficSummary(
            access: .available,
            minutes: minutes,
            statuses: .init(success: total * 86 / 100, redirect: total * 6 / 100, clientError: total * 8 / 100 - errors, serverError: errors),
            topPaths: [.init(value: "/api/orders", count: total * 41 / 100), .init(value: "/api/users", count: total * 18 / 100),
                       .init(value: "/health", count: total * 12 / 100), .init(value: "/static/app.js", count: total * 7 / 100),
                       .init(value: "/login", count: total * 3 / 100)],
            topClients: [.init(value: "203.0.113.10", count: total * 22 / 100), .init(value: "198.51.100.7", count: total * 11 / 100),
                         .init(value: "203.0.113.25", count: total * 6 / 100), .init(value: "203.0.113.40", count: total * 4 / 100),
                         .init(value: "198.51.100.33", count: total * 2 / 100)],
            bytesServed: UInt64(total) * 14_200)
    }

    // MARK: ServerActions (no-op con demora, para probar la UI)
    public func restartContainer(_ name: String, on server: ServerConfig) async throws { try await Task.sleep(for: .seconds(1)) }
    public func stopContainer(_ name: String, on server: ServerConfig) async throws { try await Task.sleep(for: .seconds(1)) }
    public func startContainer(_ name: String, on server: ServerConfig) async throws { try await Task.sleep(for: .seconds(1)) }
    public func containerLogs(_ name: String, lines: Int, on server: ServerConfig) async throws -> String {
        "2026-11-28T22:20:01Z \(name) listo\n2026-11-28T22:20:03Z GET /health 200 3ms"
    }
    public func restartService(_ name: String, on server: ServerConfig) async throws { try await Task.sleep(for: .seconds(1)) }
    public func reboot(_ server: ServerConfig) async throws { try await Task.sleep(for: .seconds(2)) }
    public func testConnection(_ server: ServerConfig) async throws -> String { "Ubuntu 24.04.1 LTS" }
}
