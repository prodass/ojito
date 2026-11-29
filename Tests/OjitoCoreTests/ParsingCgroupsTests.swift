import Foundation
import Testing
@testable import OjitoCore

@Suite("Stats de contenedores por cgroup")
struct ParsingCgroupsTests {
    let server = UUID()
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func fixture(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func salida(_ cgroups: [String], stats: [String] = []) -> String {
        var lineas = ["===DOCKER===", "available",
                      #"{"ID":"aaaaaaaaaaaa","Names":"web","Image":"nginx","State":"running","Status":"Up 1 hour"}"#,
                      #"{"ID":"bbbbbbbbbbbb","Names":"db","Image":"postgres","State":"running","Status":"Up 1 hour"}"#]
        if !cgroups.isEmpty { lineas += ["===CGROUPS==="] + cgroups }
        if !stats.isEmpty { lineas += ["===DOCKERSTATS==="] + stats }
        return (lineas + ["===END==="]).joined(separator: "\n")
    }

    func muestra(_ contadores: [String: UInt64], uptime: TimeInterval? = 100) throws -> RawSample {
        var lineas = contadores.sorted { $0.key < $1.key }.map { "C \($0.key) \($0.value) 1000 0 max" }
        if let uptime { lineas.append("U \(uptime)") }
        return try CollectorParser.parse(salida(lineas))
    }

    func cpu(_ snapshot: MetricsSnapshot, _ id: String) -> Double? {
        snapshot.containers?.first { $0.id == id }?.cpuPercent
    }

    @Test func fixtureDeCgroupsDaRAMComoDockerYLimite() throws {
        let raw = try CollectorParser.parse(fixture("ubuntu-cgroups-docker"))

        #expect(raw.sections == [.docker, .stats])
        let porNombre = Dictionary(uniqueKeysWithValues: (raw.containers ?? []).map { ($0.name, $0) })
        #expect(porNombre["web"]?.memoryBytes == 9_437_184 - 1_048_576)
        #expect(porNombre["web"]?.memoryLimitBytes == nil)
        #expect(porNombre["cache"]?.memoryBytes == 20_971_520 - 4_194_304)
        #expect(porNombre["cache"]?.memoryLimitBytes == 536_870_912)
        #expect(porNombre["backup"]?.memoryBytes == nil)
        #expect(raw.containerCPUMicroseconds == ["c4e921837173": 8_123_456, "d833c5579643": 41_234_567])
        #expect(raw.containerSampleUptime == 4321.5)
    }

    @Test func losCgroupsGananSobreDockerStats() throws {
        let raw = try CollectorParser.parse(salida(
            ["C aaaaaaaaaaaa 500 2048 1024 4096"],
            stats: [#"{"ID":"aaaaaaaaaaaa","Name":"web","CPUPerc":"9.00%","MemUsage":"1GiB / 2GiB"}"#]))

        let web = try #require(raw.containers?.first { $0.id == "aaaaaaaaaaaa" })
        #expect(web.memoryBytes == 1024)
        #expect(web.memoryLimitBytes == 4096)
        #expect(web.cpuPercent == nil)
    }

    @Test func sinCgroupsLasStatsSalenDeDockerStats() throws {
        let raw = try CollectorParser.parse(salida(
            [], stats: [#"{"ID":"aaaaaaaaaaaa","Name":"web","CPUPerc":"9.00%","MemUsage":"1KiB / 2GiB"}"#]))

        #expect(raw.sections == [.docker, .stats])
        #expect(raw.containerCPUMicroseconds.isEmpty)
        let web = try #require(raw.containers?.first { $0.id == "aaaaaaaaaaaa" })
        #expect(web.cpuPercent == 9)
        #expect(web.memoryBytes == 1024)
    }

    @Test func archivoInactiveMayorQueElActualNoDesborda() throws {
        let raw = try CollectorParser.parse(salida(["C aaaaaaaaaaaa 1 100 500 max"]))

        #expect(raw.containers?.first?.memoryBytes == 0)
    }

    @Test func lineasMalformadasSeIgnoran() throws {
        let raw = try CollectorParser.parse(salida(["C aaaaaaaaaaaa x 100 0 max", "C bbbbbbbbbbbb 5", "basura"]))

        #expect(raw.containerCPUMicroseconds.isEmpty)
        #expect(raw.containers?.allSatisfy { $0.memoryBytes == nil } == true)
    }

    @Test func losNucleosSalenDeLaSeccionOS() throws {
        let raw = try CollectorParser.parse("===OS===\nPRETTY_NAME=\"Debian\"\n===CPUS===\n4\n===END===\n")

        #expect(raw.sections == [.os])
        #expect(raw.osName == "Debian")
        #expect(raw.cpuCores == 4)
    }

    @Test func losNucleosLleganAlSnapshotYSobrevivenAlMerge() async throws {
        let calc = DeltaCalculator()
        let os = await calc.snapshot(from: try CollectorParser.parse("===OS===\n===CPUS===\n8\n===END===\n"), serverID: server, at: t0)
        let docker = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1]), serverID: server, at: t0)

        #expect(os.cpuCores == 8)
        #expect(os.merging(docker).cpuCores == 8)
    }

    @Test func primeraMuestraNoDaCPU() async throws {
        let calc = DeltaCalculator()
        let snap = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_000_000]), serverID: server, at: t0)

        #expect(cpu(snap, "aaaaaaaaaaaa") == nil)
        #expect(snap.containers?.first { $0.id == "aaaaaaaaaaaa" }?.memoryBytes == 1000)
    }

    @Test func deltaNormalEsUsoSobreTiempoDelServidor() async throws {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_000_000, "bbbbbbbbbbbb": 0], uptime: 100), serverID: server, at: t0)
        let snap = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 3_000_000, "bbbbbbbbbbbb": 15_000_000], uptime: 110),
                                       serverID: server, at: t0 + 30)

        #expect(cpu(snap, "aaaaaaaaaaaa") == 20)
        #expect(cpu(snap, "bbbbbbbbbbbb") == 150)
    }

    @Test func sinUptimeUsaElRelojLocal() async throws {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 0], uptime: nil), serverID: server, at: t0)
        let snap = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 5_000_000], uptime: nil), serverID: server, at: t0 + 10)

        #expect(cpu(snap, "aaaaaaaaaaaa") == 50)
    }

    @Test func contadorQueBajaDescartaElDelta() async throws {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 9_000_000], uptime: 100), serverID: server, at: t0)
        let reiniciado = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_000], uptime: 110), serverID: server, at: t0 + 10)
        let siguiente = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_001_000], uptime: 120), serverID: server, at: t0 + 20)

        #expect(cpu(reiniciado, "aaaaaaaaaaaa") == nil)
        #expect(cpu(siguiente, "aaaaaaaaaaaa") == 10)
    }

    @Test func contenedorQueDesapareceNoDejaUnaMuestraVieja() async throws {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 0, "bbbbbbbbbbbb": 0], uptime: 100), serverID: server, at: t0)
        let sinB = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_000_000], uptime: 110), serverID: server, at: t0 + 10)
        let vuelveB = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 2_000_000, "bbbbbbbbbbbb": 9_000_000], uptime: 120),
                                          serverID: server, at: t0 + 20)

        #expect(cpu(sinB, "aaaaaaaaaaaa") == 10)
        #expect(cpu(sinB, "bbbbbbbbbbbb") == nil)
        #expect(cpu(vuelveB, "aaaaaaaaaaaa") == 10)
        #expect(cpu(vuelveB, "bbbbbbbbbbbb") == nil)
    }

    @Test func olvidarElServidorBorraLasMuestrasDeContenedores() async throws {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 0], uptime: 100), serverID: server, at: t0)
        await calc.forget(server)
        let snap = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_000_000], uptime: 110), serverID: server, at: t0 + 10)

        #expect(cpu(snap, "aaaaaaaaaaaa") == nil)
    }

    @Test func conDockerStatsLaCPUQuedaComoLaReportaDocker() async throws {
        let calc = DeltaCalculator()
        let raw = try CollectorParser.parse(salida(
            [], stats: [#"{"ID":"aaaaaaaaaaaa","Name":"web","CPUPerc":"7.50%","MemUsage":"1KiB / 2GiB"}"#]))
        let snap = await calc.snapshot(from: raw, serverID: server, at: t0)

        #expect(cpu(snap, "aaaaaaaaaaaa") == 7.5)
    }

    @Test func unPollDeDockerConCgroupsRefrescaLasStatsAlMergear() async throws {
        let calc = DeltaCalculator()
        let primero = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 0], uptime: 100), serverID: server, at: t0)
        let segundo = await calc.snapshot(from: try muestra(["aaaaaaaaaaaa": 1_000_000], uptime: 110), serverID: server, at: t0 + 10)

        #expect(cpu(primero.merging(segundo), "aaaaaaaaaaaa") == 10)
    }
}
