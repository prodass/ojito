import Foundation
import Testing
@testable import OjitoCore

@Suite("StatusEvaluator")
struct StatusEvaluatorTests {
    let id = UUID()
    let gb: UInt64 = 1 << 30

    func snapshot(cpu: Double? = 30, memPct: Double = 50, diskPct: Double = 40,
                  services: [ServiceInfo] = [], containers: [ContainerInfo]? = []) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: id, cpuPercent: cpu,
            load: LoadAverage(one: 0, five: 0, fifteen: 0),
            memory: MemoryUsage(usedBytes: UInt64(Double(8 * gb) * memPct / 100), totalBytes: 8 * gb),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 0),
            disks: [DiskUsage(mountPoint: "/", usedBytes: UInt64(Double(100 * gb) * diskPct / 100), totalBytes: 100 * gb)],
            network: nil, uptime: 100, osName: nil, containers: containers, services: services)
    }

    @Test func sinSnapshotEsDesconocido() {
        #expect(StatusEvaluator.evaluate(snapshot: nil, consecutiveFailures: 0, firstFailureAt: nil, cpuHighSince: nil) == .unknown)
    }

    @Test func todoNormalEsOnline() {
        #expect(StatusEvaluator.evaluate(snapshot: snapshot(), consecutiveFailures: 0, firstFailureAt: nil, cpuHighSince: nil) == .online)
    }

    @Test func tresFallosEsCaido() {
        let t = Date(timeIntervalSince1970: 1000)
        let s = StatusEvaluator.evaluate(snapshot: snapshot(), consecutiveFailures: 3, firstFailureAt: t, cpuHighSince: nil)
        #expect(s == .down(since: t))
    }

    @Test func dosFallosTodaviaNoEsCaido() {
        let s = StatusEvaluator.evaluate(snapshot: snapshot(), consecutiveFailures: 2, firstFailureAt: .now, cpuHighSince: nil)
        #expect(s == .online)
    }

    @Test func discoAlto() {
        let s = StatusEvaluator.evaluate(snapshot: snapshot(diskPct: 91), consecutiveFailures: 0, firstFailureAt: nil, cpuHighSince: nil)
        guard case .attention(let r) = s else { Issue.record("esperaba attention"); return }
        #expect(r.count == 1)
    }

    @Test func cpuAltaSoloSiEsSostenida() {
        let now = Date(timeIntervalSince1970: 10_000)
        let breve = StatusEvaluator.evaluate(snapshot: snapshot(cpu: 95), consecutiveFailures: 0, firstFailureAt: nil,
                                             cpuHighSince: now.addingTimeInterval(-30), now: now)
        #expect(breve == .online)
        let sostenida = StatusEvaluator.evaluate(snapshot: snapshot(cpu: 95), consecutiveFailures: 0, firstFailureAt: nil,
                                                 cpuHighSince: now.addingTimeInterval(-121), now: now)
        #expect(sostenida == .attention([.cpuHigh(95)]))
    }

    @Test func servicioFallidoYContenedorReiniciando() {
        let s = StatusEvaluator.evaluate(
            snapshot: snapshot(services: [ServiceInfo(name: "backup.timer", state: .failed)],
                               containers: [ContainerInfo(id: "1", name: "worker", image: "x", state: .restarting)]),
            consecutiveFailures: 0, firstFailureAt: nil, cpuHighSince: nil)
        #expect(s == .attention([.serviceFailed("backup.timer"), .containerUnhealthy(name: "worker", state: .restarting)]))
    }

    @Test func mockDevuelveDatosYStagingFalla() async throws {
        let mock = MockMetricsSource()
        let web = MockMetricsSource.servers[0]
        let snap = try await mock.fetch(web, sections: Set(MetricSection.allCases), userInitiated: false)
        #expect(snap.serverID == web.id)
        await #expect(throws: MockMetricsSource.MockError.self) {
            _ = try await mock.fetch(MockMetricsSource.servers[3], sections: CollectorInvocation.defaultSections, userInitiated: false)
        }
    }
}
