import Foundation
import Testing
@testable import OjitoCore

@Suite("MockMetricsSource: datos del modo demo")
struct MonitoringMockSeedTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var web: ServerConfig { MockMetricsSource.servers[0] }
    var api: ServerConfig { MockMetricsSource.servers[1] }
    var staging: ServerConfig { MockMetricsSource.servers[3] }

    @Test func webTieneAlertasAbiertasYApiSoloEventosCerrados() throws {
        let troubled = try #require(MockMetricsSource.seed(for: web, now: now))
        let healthy = try #require(MockMetricsSource.seed(for: api, now: now))

        #expect(troubled.events.contains { $0.isOpen })
        #expect(troubled.events.restarts(of: "worker", since: now - 3_600) == 6)
        #expect(!healthy.events.isEmpty)
        #expect(!healthy.events.contains { $0.isOpen })
        #expect((troubled.events + healthy.events).allSatisfy { $0.start < now })
    }

    @Test func laSemillaCubreVeinticuatroHorasConStatsYDiscoQueCrece() throws {
        let seed = try #require(MockMetricsSource.seed(for: web, now: now))
        let first = try #require(seed.snapshots.first)
        let last = try #require(seed.snapshots.last)

        #expect(now.timeIntervalSince(first.timestamp) >= 24 * 3_600 - 60)
        #expect(last.timestamp < now)
        #expect(first.rootDisk!.percent < last.rootDisk!.percent)
        #expect(seed.snapshots.allSatisfy { $0.cpuCores != nil && $0.sectionDates[.stats] != nil })
        #expect(DiskForecast.daysUntilFull(seed.snapshots.map { HistoryPoint(date: $0.timestamp, value: $0.rootDisk!.percent) }) != nil)
    }

    @Test func unServidorCaidoNoTieneSemilla() {
        #expect(MockMetricsSource.seed(for: staging, now: now) == nil)
    }

    @Test func losContenedoresDelDemoTraenLimiteYNucleos() async throws {
        let snapshot = try await MockMetricsSource().fetch(api, sections: Set(MetricSection.allCases), userInitiated: false)

        #expect(snapshot.cpuCores == 2)
        #expect(snapshot.containers?.isEmpty == false)
        #expect(snapshot.containers?.allSatisfy { $0.memoryLimitBytes != nil && $0.restartCount != nil } == true)
        #expect(snapshot.traffic?.access == .available)
    }
}
