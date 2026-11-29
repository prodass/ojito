import Foundation
import Testing
@testable import OjitoCore

@Suite("CollectorParser por secciones")
struct ParsingSectionsTests {
    func fixture(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func only(_ markers: Set<String>, from text: String) -> String {
        var kept: [Substring] = []
        var keeping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("==="), line.hasSuffix("==="), line.count > 6 {
                let name = String(line.dropFirst(3).dropLast(3))
                keeping = markers.contains(name) || name == "END"
            }
            if keeping { kept.append(line) }
        }
        return kept.joined(separator: "\n")
    }

    static let coreMarkers: Set<String> = ["STAT", "LOADAVG", "MEMINFO", "NETDEV", "UPTIME"]

    @Test func soloCore() throws {
        let raw = try CollectorParser.parse(only(Self.coreMarkers, from: fixture("ubuntu2404-full")))

        #expect(raw.sections == [.core])
        #expect(raw.cpu.total > 0)
        #expect(raw.memory.totalBytes > 0)
        #expect(raw.uptime > 0)
        #expect(raw.disks.isEmpty)
        #expect(raw.osName == nil)
        #expect(raw.containers == nil)
        #expect(raw.services.isEmpty)
    }

    @Test(arguments: [
        ("DF", MetricSection.disk), ("OS", .os), ("SYSTEMD", .services), ("DOCKER", .docker),
    ])
    func seccionSolaSinCore(_ marker: String, _ section: MetricSection) throws {
        let full = try CollectorParser.parse(fixture("ubuntu2404-full"))
        let raw = try CollectorParser.parse(only([marker], from: fixture("ubuntu2404-full")))

        #expect(raw.sections == [section])
        #expect(raw.cpu.total == 0)
        #expect(raw.memory.totalBytes == 0)
        switch section {
        case .disk: #expect(raw.disks == full.disks && !raw.disks.isEmpty)
        case .os: #expect(raw.osName == full.osName && raw.osName != nil)
        case .services: #expect(raw.services == full.services && !raw.services.isEmpty)
        case .docker: #expect(raw.containers?.map(\.id) == full.containers?.map(\.id))
        default: Issue.record("sin caso para \(section)")
        }
    }

    @Test func soloProcesos() throws {
        let raw = try CollectorParser.parse(only(["PROCESSES"], from: fixture("debian12-procesos-full")))

        #expect(raw.sections == [.processes])
        #expect(raw.processes?.first == ProcessUsage(pid: 190, name: "yes", cpuPercent: 100, memoryPercent: 0))
    }

    @Test func soloNginx() throws {
        let raw = try CollectorParser.parse(only(["NGINX"], from: fixture("ubuntu-nginx-full")))

        #expect(raw.sections == [.nginx])
        #expect(raw.traffic?.access == .available)
        #expect(raw.traffic?.minutes.isEmpty == false)
    }

    @Test func dockerSinStatsNoTraeCPUPorContenedor() throws {
        let raw = try CollectorParser.parse(only(["DOCKER"], from: fixture("ubuntu-secciones-core-docker")))

        #expect(raw.sections == [.docker])
        #expect(raw.containers?.allSatisfy { $0.cpuPercent == nil && $0.restartCount == nil } == true)
    }

    @Test func coreYDockerConStatsYReiniciosCombinados() throws {
        let raw = try CollectorParser.parse(fixture("ubuntu-secciones-core-docker"))

        #expect(raw.sections == [.core, .docker, .stats, .restarts])
        #expect(raw.cpu.total > 0)
        #expect(raw.containers?.map(\.name) == ["backup", "cache", "web"])
        #expect(raw.containers?.map(\.state) == [.exited, .running, .running])
        #expect(raw.containers?.map(\.cpuPercent) == [nil, 0.97, 0])
        #expect(raw.containers?.map(\.restartCount) == [2, 0, 0])
        #expect(raw.containers?.last?.health == .healthy)
        #expect(raw.containers?.last?.ports == ["8080→80/tcp"])
    }

    @Test func salidaSinSeccionesNoFalla() throws {
        let raw = try CollectorParser.parse("===END===\n")

        #expect(raw.sections.isEmpty)
    }

    @Test func coreIncompletoSigueSiendoError() {
        #expect(throws: ParseError.missing("MEMINFO")) {
            try CollectorParser.parse(only(["STAT"], from: fixture("ubuntu2404-full")))
        }
    }

    @Test func unPollSinCoreNoPisaLaBaseDeLosDeltas() async throws {
        let deltas = DeltaCalculator()
        let id = UUID()
        let start = Date(timeIntervalSince1970: 100_000)
        let core = try CollectorParser.parse(only(Self.coreMarkers, from: fixture("ubuntu2404-full")))
        var later = core
        later.cpu.user += 100
        later.cpu.idle += 100
        later.uptime += 5
        let disk = try CollectorParser.parse(only(["DF"], from: fixture("ubuntu2404-full")))

        _ = await deltas.snapshot(from: core, serverID: id, at: start)
        let partial = await deltas.snapshot(from: disk, serverID: id, at: start + 2)
        let next = await deltas.snapshot(from: later, serverID: id, at: start + 5)

        #expect(partial.cpuPercent == nil)
        #expect(partial.sectionDates == [.disk: start + 2])
        #expect(next.cpuPercent == 50)
        #expect(next.sectionDates == [.core: start + 5])
    }

    @Test func losFixturesCompletosTraenTodasSusSecciones() throws {
        #expect(try CollectorParser.parse(fixture("ubuntu-nginx-full")).sections == [.core, .disk, .os, .docker, .stats, .services, .nginx])
        #expect(try CollectorParser.parse(fixture("debian12-light")).sections == [.core, .disk, .os, .docker, .stats, .services])
    }
}
