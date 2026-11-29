import Foundation
import Testing
@testable import OjitoCore

@Suite("Snapshot por secciones")
struct MonitoringSnapshotMergeTests {
    let id = UUID()
    let start = Date(timeIntervalSince1970: 100_000)

    private func container(_ id: String, state: ContainerInfo.State = .running, cpu: Double? = nil, restarts: Int? = nil) -> ContainerInfo {
        ContainerInfo(id: id, name: "c-\(id)", image: "nginx", state: state, cpuPercent: cpu, memoryBytes: cpu.map { UInt64($0 * 1000) },
                      restartCount: restarts)
    }

    private func full() -> MetricsSnapshot {
        var snapshot = MetricsSnapshot.sample(id, at: start, cpu: 20, memory: 40, disks: ["/": 50],
                                              containers: [container("aaa111222333", cpu: 3, restarts: 1)])
        snapshot.processes = [ProcessUsage(pid: 1, name: "init", cpuPercent: 1, memoryPercent: 1)]
        snapshot.traffic = TrafficSummary(access: .available)
        snapshot.services = [ServiceInfo(name: "ssh", state: .active)]
        return snapshot
    }

    private func partial(_ sections: Set<MetricSection>, at seconds: TimeInterval, cpu: Double? = 90,
                         containers: [ContainerInfo]? = nil) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: id, timestamp: start + seconds, cpuPercent: cpu,
            load: LoadAverage(one: 2, five: 2, fifteen: 2),
            memory: MemoryUsage(usedBytes: 900, totalBytes: 1000), swap: MemoryUsage(usedBytes: 0, totalBytes: 0),
            disks: [], network: nil, uptime: 200, osName: nil, containers: containers, services: [],
            sections: sections)
    }

    @Test func elSnapshotNuevoMarcaCadaSeccionConSuHora() {
        let snapshot = partial([.core, .docker], at: 5)

        #expect(snapshot.sectionDates == [.core: start + 5, .docker: start + 5])
    }

    @Test func unPollParcialConservaLasSeccionesNoPedidasConSuMarca() {
        let merged = full().merging(partial([.core], at: 5))

        #expect(merged.cpuPercent == 90)
        #expect(merged.memory.percent == 90)
        #expect(merged.uptime == 200)
        #expect(merged.timestamp == start + 5)
        #expect(merged.disks.map(\.mountPoint) == ["/"])
        #expect(merged.osName == "Debian GNU/Linux 12")
        #expect(merged.containers?.map(\.id) == ["aaa111222333"])
        #expect(merged.processes?.map(\.pid) == [1])
        #expect(merged.traffic != nil)
        #expect(merged.services.map(\.name) == ["ssh"])
        #expect(merged.sectionDates[.core] == start + 5)
        #expect(merged.sectionDates[.disk] == start)
        #expect(merged.sectionDates[.processes] == start)
    }

    @Test func cadaSeccionReemplazaSoloSusCampos() {
        var update = partial([.disk, .os, .services, .processes, .nginx], at: 7, cpu: 1)
        update.disks = [DiskUsage(mountPoint: "/data", usedBytes: 1, totalBytes: 2)]
        update.osName = "Alpine"
        update.services = [ServiceInfo(name: "nginx", state: .failed)]
        update.processes = nil
        update.traffic = nil

        let merged = full().merging(update)

        #expect(merged.cpuPercent == 20)
        #expect(merged.disks.map(\.mountPoint) == ["/data"])
        #expect(merged.osName == "Alpine")
        #expect(merged.services == [ServiceInfo(name: "nginx", state: .failed)])
        #expect(merged.processes == nil)
        #expect(merged.traffic == nil)
        #expect(merged.containers?.first?.cpuPercent == 3)
    }

    @Test func dockerSinStatsNiReiniciosConservaLosDelUltimoPollQueLosTrajo() {
        let update = partial([.docker], at: 10, containers: [container("aaa111222333", state: .exited), container("bbb111222333")])

        let merged = full().merging(update)

        #expect(merged.containers?.map(\.state) == [.exited, .running])
        #expect(merged.containers?.map(\.cpuPercent) == [3, nil])
        #expect(merged.containers?.map(\.restartCount) == [1, nil])
        #expect(merged.sectionDates[.stats] == start)
        #expect(merged.sectionDates[.restarts] == start)
    }

    @Test func dockerConStatsYReiniciosReemplazaTodo() {
        let update = partial([.docker, .stats, .restarts], at: 10, containers: [container("aaa111222333", cpu: nil, restarts: 4)])

        let merged = full().merging(update)

        #expect(merged.containers?.map(\.cpuPercent) == [nil])
        #expect(merged.containers?.map(\.restartCount) == [4])
    }

    @Test func dockerColgadoQuedaMarcadoYSinLista() {
        var update = partial([.docker], at: 10)
        update.dockerTimedOut = true

        let merged = full().merging(update)

        #expect(merged.containers == nil)
        #expect(merged.dockerTimedOut)
    }
}
