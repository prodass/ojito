import Foundation
import OjitoCore

enum PreviewData {
    static let server = MockMetricsSource.servers[0]
    static let downServer = MockMetricsSource.servers[3]

    static let snapshot = MetricsSnapshot(
        serverID: server.id,
        cpuPercent: 34,
        load: LoadAverage(one: 1.12, five: 0.98, fifteen: 0.87),
        memory: MemoryUsage(usedBytes: 5_239_795_712, totalBytes: 8_589_934_592),
        swap: MemoryUsage(usedBytes: 0, totalBytes: 2_147_483_648),
        disks: [DiskUsage(mountPoint: "/", usedBytes: 41_231_686_042, totalBytes: 85_899_345_920)],
        network: NetworkRate(rxBytesPerSecond: 2_516_582, txBytesPerSecond: 838_861),
        uptime: 42 * 86_400,
        osName: "Ubuntu 24.04.1 LTS",
        containers: [
            ContainerInfo(id: "a1", name: "nginx", image: "nginx:1.27-alpine", state: .running, cpuPercent: 2, memoryBytes: 38 << 20),
            ContainerInfo(id: "a2", name: "app", image: "ghcr.io/simix/app:2.4.1", state: .running, cpuPercent: 24, memoryBytes: 1_288_490_188),
            ContainerInfo(id: "a3", name: "redis", image: "redis:7.4", state: .running, cpuPercent: 1, memoryBytes: 96 << 20),
            ContainerInfo(id: "a4", name: "worker", image: "ghcr.io/simix/worker:2.4.1", state: .restarting),
        ],
        services: [
            ServiceInfo(name: "docker", state: .active),
            ServiceInfo(name: "ssh", state: .active),
            ServiceInfo(name: "fail2ban", state: .active),
            ServiceInfo(name: "ufw", state: .active),
            ServiceInfo(name: "backup.timer", state: .failed),
        ])

    static let cpuValues: [Double] = [28, 31, 30, 36, 42, 38, 33, 35, 40, 37, 32, 34, 30, 33, 34]

    static func series(_ values: [Double], step: TimeInterval = 60, end: Date = .now) -> [ChartPoint] {
        values.enumerated().map { index, value in
            ChartPoint(date: end.addingTimeInterval(-Double(values.count - 1 - index) * step), value: value)
        }
    }
}
