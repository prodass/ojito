import Foundation

extension MockMetricsSource {
    private static let fineSpan: TimeInterval = 15 * 60
    private static let fineStep: TimeInterval = 5
    private static let coarseStep: TimeInterval = 60
    private static let day: TimeInterval = 24 * 60 * 60

    private struct Window {
        var from: Double
        var to: Double

        func contains(_ minutesAgo: Double) -> Bool { minutesAgo <= from && minutesAgo >= to }
    }

    public static func seed(for server: ServerConfig, now: Date) -> MonitorSeed? {
        guard let base = bases[server.name] else { return nil }
        let healthy = server.name == "api-prod-01"
        let spike = healthy ? Window(from: 185, to: 178) : Window(from: 340, to: 328)
        let outage = healthy ? Window(from: 1_200, to: 1_197) : Window(from: 1_140, to: 1_137)
        let seedValue = Double(server.name.unicodeScalars.reduce(0) { $0 + Int($1.value) })
        let coarse = stride(from: now.timeIntervalSince1970 - day + coarseStep, to: now.timeIntervalSince1970 - fineSpan, by: coarseStep)
        let fine = stride(from: now.timeIntervalSince1970 - fineSpan, to: now.timeIntervalSince1970, by: fineStep)
        let snapshots = (Array(coarse) + Array(fine)).compactMap { seconds -> MetricsSnapshot? in
            let date = Date(timeIntervalSince1970: seconds)
            let minutesAgo = now.timeIntervalSince(date) / 60
            guard !outage.contains(minutesAgo) else { return nil }
            let wave = wave(at: seconds, seed: seedValue)
            let cpu = spike.contains(minutesAgo) ? (healthy ? 91 : 93) + wave : base.cpu + 9 * wave
            return snapshot(server: server, base: base, at: date, now: now, cpu: cpu, wave: wave)
        }
        return MonitorSeed(snapshots: snapshots, events: events(for: server.name, now: now))
    }

    private static func snapshot(server: ServerConfig, base: Base, at date: Date, now: Date, cpu: Double, wave: Double) -> MetricsSnapshot {
        let gb: Double = 1_073_741_824
        let mb: Double = 1_048_576
        let ramTotal = base.ramGB * gb
        let diskTotal = base.diskGB * gb
        let diskPercent = base.diskPct - base.diskGrowthPerDay * now.timeIntervalSince(date) / day
        let containers = Self.containers(for: server.name, now: date, wave: { max(0, $0 * (1 + 0.3 * wave)) })
            .map { seeded($0, at: date, now: now, wave: wave) }
        return MetricsSnapshot(
            serverID: server.id,
            timestamp: date,
            cpuPercent: min(100, max(0, cpu)),
            load: LoadAverage(one: Double(base.cores) * cpu / 100 * 1.1, five: Double(base.cores) * base.cpu / 100, fifteen: Double(base.cores) * base.cpu / 110),
            memory: MemoryUsage(usedBytes: UInt64(ramTotal * (base.ramPct + 2.5 * wave) / 100), totalBytes: UInt64(ramTotal)),
            swap: MemoryUsage(usedBytes: 0, totalBytes: UInt64(2 * gb)),
            disks: [DiskUsage(mountPoint: "/", usedBytes: UInt64(diskTotal * diskPercent / 100), totalBytes: UInt64(diskTotal))],
            network: NetworkRate(rxBytesPerSecond: base.rx * mb * (1 + 0.25 * wave), txBytesPerSecond: base.tx * mb * (1 - 0.25 * wave)),
            uptime: base.uptimeDays * day - now.timeIntervalSince(date),
            osName: "Ubuntu 24.04.1 LTS",
            containers: containers,
            services: [],
            sections: [.core, .disk, .docker, .stats],
            cpuCores: base.cores,
            cpuBreakdown: cpuBreakdown(for: server.name, wave: wave))
    }

    static func cpuBreakdown(for name: String, wave: Double = 0) -> CPUBreakdown {
        switch name {
        case "api-prod-01": CPUBreakdown(stealPercent: 7.5 + 1.5 * wave, iowaitPercent: 1.2 + 0.4 * wave)
        case "db-01": CPUBreakdown(stealPercent: 0.9 + 0.3 * wave, iowaitPercent: 6.5 + wave)
        default: CPUBreakdown(stealPercent: 0.4 + 0.2 * wave, iowaitPercent: 0.7 + 0.3 * wave)
        }
    }

    private static func seeded(_ container: ContainerInfo, at date: Date, now: Date, wave: Double) -> ContainerInfo {
        let lastRestart = now - 4 * 60
        guard container.name == "worker", date < lastRestart else { return container }
        var running = container
        let leak = min(1, lastRestart.timeIntervalSince(date) / fineSpan)
        running.state = .running
        running.cpuPercent = max(0, 3 * (1 + 0.3 * wave))
        running.memoryBytes = UInt64(Double(508 << 20) * (1 - 0.35 * leak))
        return running
    }

    private static func wave(at seconds: Double, seed: Double) -> Double {
        0.5 * sin(seconds / 5_400 + seed) + 0.3 * sin(seconds / 600 + seed * 2) + 0.2 * sin(seconds / 97 + seed * 3)
    }

    private static func events(for name: String, now: Date) -> [ServerEvent] {
        func ago(_ minutes: Double) -> Date { now - minutes * 60 }
        switch name {
        case "web-prod-01":
            return [
                ServerEvent(kind: .outage, start: ago(1_140), end: ago(1_137)),
                ServerEvent(kind: .alert(.cpuHigh(93)), start: ago(340), end: ago(328)),
                ServerEvent(kind: .restart(container: "app", count: 1), start: ago(200)),
                ServerEvent(kind: .alert(.serviceFailed("backup.timer")), start: ago(130)),
                ServerEvent(kind: .alert(.containerUnhealthy(name: "worker", state: .restarting)), start: ago(47)),
                ServerEvent(kind: .restart(container: "worker", count: 4), start: ago(47)),
                ServerEvent(kind: .restart(container: "worker", count: 1), start: ago(12)),
                ServerEvent(kind: .restart(container: "worker", count: 1), start: ago(4)),
            ]
        case "api-prod-01":
            return [
                ServerEvent(kind: .outage, start: ago(1_200), end: ago(1_197)),
                ServerEvent(kind: .restart(container: "api", count: 1), start: ago(540)),
                ServerEvent(kind: .alert(.cpuHigh(91)), start: ago(185), end: ago(178)),
            ]
        default:
            return []
        }
    }
}
