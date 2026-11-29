import Foundation
import Testing
@testable import OjitoCore

@Suite("ServerHealth")
struct ServerHealthTests {
    let id = UUID()
    let t0 = Date(timeIntervalSince1970: 10_000)

    @Test func sinPollsEsDesconocido() {
        #expect(ServerHealth().status(thresholds: .default, now: t0) == .unknown)
    }

    @Test func okFallaTresVecesCaidoYRecupera() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0) == .online)

        health.recordFailure(at: t0 + 10)
        health.recordFailure(at: t0 + 12)
        #expect(health.status(thresholds: .default, now: t0 + 12) == .online)
        #expect(health.consecutiveFailures == 2)

        health.recordFailure(at: t0 + 14)
        #expect(health.status(thresholds: .default, now: t0 + 14) == .down(since: t0 + 10))

        health.recordSuccess(.sample(id, at: t0 + 30), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 30) == .online)
        #expect(health.consecutiveFailures == 0)
        #expect(health.snapshot?.timestamp == t0 + 30)
    }

    @Test func cpuAltaSostenidaPasaAAtencionYSeLimpiaAlBajar() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, cpu: 95), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 60) == .online)

        health.recordSuccess(.sample(id, at: t0 + 130, cpu: 97), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 130) == .attention([.cpuHigh(97)]))

        health.recordSuccess(.sample(id, at: t0 + 140, cpu: 20), thresholds: .default)
        #expect(health.cpuHighSince == nil)
        #expect(health.status(thresholds: .default, now: t0 + 140) == .online)
    }

    @Test func snapshotSinCPUNoReiniciaLaRachaDeCPUAlta() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, cpu: 95), thresholds: .default)
        health.recordSuccess(.sample(id, at: t0 + 10, cpu: nil), thresholds: .default)
        #expect(health.cpuHighSince == t0)
    }
}

extension MetricsSnapshot {
    static func sample(_ id: UUID, at date: Date = .now, cpu: Double? = 10) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: id, timestamp: date, cpuPercent: cpu,
            load: LoadAverage(one: 0.1, five: 0.1, fifteen: 0.1),
            memory: MemoryUsage(usedBytes: 1, totalBytes: 10),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 10),
            disks: [], network: NetworkRate(rxBytesPerSecond: 100, txBytesPerSecond: 50),
            uptime: 100, osName: "Debian GNU/Linux 12", containers: [], services: [])
    }
}
