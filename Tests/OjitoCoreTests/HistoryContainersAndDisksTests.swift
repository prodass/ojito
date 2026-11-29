import Foundation
import Testing
@testable import OjitoCore

@Suite("MetricsHistory de contenedores, Docker, discos y load")
struct HistoryContainersAndDisksTests {
    let server = UUID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let gib: UInt64 = 1 << 30

    func snapshot(at date: Date, containers: [ContainerInfo]? = nil, disks: [DiskUsage] = [], cores: Int? = 4,
                  load: Double = 0, sections: Set<MetricSection> = Set(MetricSection.allCases)) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: server, timestamp: date, cpuPercent: 10,
            load: LoadAverage(one: load, five: 0, fifteen: 0),
            memory: MemoryUsage(usedBytes: 500, totalBytes: 1000),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 0),
            disks: disks, network: nil, uptime: 0, osName: nil, containers: containers, services: [],
            sections: sections, cpuCores: cores)
    }

    func container(_ id: String, cpu: Double?, memory: UInt64?) -> ContainerInfo {
        ContainerInfo(id: id, name: id, image: "img", state: cpu == nil ? .restarting : .running, cpuPercent: cpu, memoryBytes: memory)
    }

    func disk(_ mount: String, percent: Double) -> DiskUsage {
        DiskUsage(mountPoint: mount, usedBytes: UInt64(percent * 10), totalBytes: 1000)
    }

    @Test func cadaContenedorGuardaSuCPUYRAMDeQuinceMinutos() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("app", cpu: 120, memory: Self.gib), container("db", cpu: 8, memory: 512)]))
        await history.record(snapshot(at: start + 10, containers: [container("app", cpu: 140, memory: 2 * Self.gib), container("db", cpu: 9, memory: 600)]))

        let containers = await history.containerHistory(server: server, now: start + 10)

        #expect(containers["app"]?.cpu == [HistoryPoint(date: start, value: 120), HistoryPoint(date: start + 10, value: 140)])
        #expect(containers["app"]?.memory.map(\.value) == [Double(Self.gib), Double(2 * Self.gib)])
        #expect(containers["db"]?.cpu.map(\.value) == [8, 9])
    }

    @Test func elHistorialDeContenedorRecortaLoMasViejoQueQuinceMinutos() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("app", cpu: 1, memory: 1)]))
        await history.record(snapshot(at: start + 600, containers: [container("app", cpu: 2, memory: 2)]))

        let containers = await history.containerHistory(server: server, now: start + 960)

        #expect(containers["app"]?.cpu.map(\.value) == [2])
    }

    @Test func unContenedorSinStatsConservaSuUltimoValorYElQueDesaparecioSeOlvida() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("worker", cpu: 3, memory: 508), container("viejo", cpu: 1, memory: 1)]))
        await history.record(snapshot(at: start + 10, containers: [container("worker", cpu: nil, memory: nil)]))

        let containers = await history.containerHistory(server: server, now: start + 10)

        #expect(containers["worker"]?.memory.last?.value == 508)
        #expect(containers["viejo"] == nil)
    }

    @Test func sinLaSeccionDeStatsNoSeGuardaNadaDeContenedores() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("app", cpu: 50, memory: 10)], sections: [.core, .docker]))

        #expect(await history.containerHistory(server: server, now: start).isEmpty)
        #expect(await history.series(.dockerCPU, server: server, range: .minutes15, now: start).isEmpty)
    }

    @Test func elTotalDeDockerEsLaSumaYLaCPUSeExpresaComoPorcentajeDelServidor() async {
        let history = MetricsHistory()
        let containers = [container("app", cpu: 150, memory: Self.gib), container("db", cpu: 50, memory: Self.gib), container("worker", cpu: nil, memory: nil)]
        await history.record(snapshot(at: start, containers: containers, cores: 4))

        #expect(await history.series(.dockerCPU, server: server, range: .minutes15, now: start) == [HistoryPoint(date: start, value: 50)])
        #expect(await history.series(.dockerMemory, server: server, range: .minutes15, now: start) == [HistoryPoint(date: start, value: Double(2 * Self.gib))])
    }

    @Test func elTotalDeDockerTieneLosMismosRangosQueElServidor() async {
        let history = MetricsHistory()
        for minute in 0..<120 {
            await history.record(snapshot(at: start + Double(minute * 60), containers: [container("app", cpu: 40, memory: 1)], cores: 2))
        }
        let now = start + 119 * 60

        #expect(await history.series(.dockerCPU, server: server, range: .minutes15, now: now).count == 15)
        #expect(await history.series(.dockerCPU, server: server, range: .hour1, now: now).count == 60)
        #expect(await history.series(.dockerCPU, server: server, range: .hours24, now: now).count == 120)
        #expect(await history.series(.dockerCPU, server: server, range: .hours24, now: now).last?.value == 20)
    }

    @Test func sinNucleosConocidosNoHayCPUDeDockerPeroSiRAM() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("app", cpu: 100, memory: 10)], cores: nil))

        #expect(await history.series(.dockerCPU, server: server, range: .minutes15, now: start).isEmpty)
        #expect(await history.series(.dockerMemory, server: server, range: .minutes15, now: start).map(\.value) == [10])
    }

    @Test func dockerSinContenedoresConStatsNoGuardaTotales() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("worker", cpu: nil, memory: nil)]))
        await history.record(snapshot(at: start + 10, containers: nil))

        #expect(await history.series(.dockerCPU, server: server, range: .minutes15, now: start + 10).isEmpty)
        #expect(await history.series(.dockerMemory, server: server, range: .minutes15, now: start + 10).isEmpty)
    }

    @Test func elLoadSeGuardaConElNucleoDelPoll() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, load: 1.5, sections: [.core]))
        await history.record(snapshot(at: start + 5, load: 9, sections: [.disk]))

        #expect(await history.series(.load, server: server, range: .minutes15, now: start + 5) == [HistoryPoint(date: start, value: 1.5)])
    }

    @Test func cadaPuntoDeMontajeTieneSuHistorialDeHastaVeinticuatroHoras() async {
        let history = MetricsHistory()
        for hour in 0..<30 {
            let date = start + Double(hour * 3_600)
            await history.record(snapshot(at: date, disks: [disk("/", percent: 40 + Double(hour)), disk("/data", percent: 10)], sections: [.disk]))
        }
        let now = start + 29 * 3_600

        let disks = await history.diskHistory(server: server, now: now)

        #expect(disks["/"]?.count == 24)
        #expect(disks["/"]?.first?.value == 46)
        #expect(disks["/"]?.last?.value == 69)
        #expect(disks["/data"]?.count == 24)
    }

    @Test func elDiscoSoloSeGuardaConSuSeccionYUnMontajeQueDesaparecioSeOlvida() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, disks: [disk("/", percent: 40), disk("/mnt/usb", percent: 5)], sections: [.disk]))
        await history.record(snapshot(at: start + 60, disks: [disk("/", percent: 99)], sections: [.core]))
        await history.record(snapshot(at: start + 120, disks: [disk("/", percent: 41)], sections: [.disk]))

        let disks = await history.diskHistory(server: server, now: start + 120)

        #expect(disks["/"]?.map(\.value) == [40, 41])
        #expect(disks["/mnt/usb"] == nil)
    }

    @Test func seccionesExplicitasMandanSobreLasDelSnapshotFusionado() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("app", cpu: 10, memory: 1)], disks: [disk("/", percent: 40)]),
                             sections: [.core])

        #expect(await history.containerHistory(server: server, now: start).isEmpty)
        #expect(await history.diskHistory(server: server, now: start).isEmpty)
        #expect(await history.series(.cpu, server: server, range: .minutes15, now: start).count == 1)
    }

    @Test func olvidarUnServidorBorraContenedoresYDiscos() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, containers: [container("app", cpu: 10, memory: 1)], disks: [disk("/", percent: 40)]))
        await history.forget(server)

        #expect(await history.containerHistory(server: server, now: start).isEmpty)
        #expect(await history.diskHistory(server: server, now: start).isEmpty)
    }
}

@Suite("DiskForecast")
struct HistoryDiskForecastTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func linear(from value: Double, perHour: Double, hours: Double, every step: Double = 0.5) -> [HistoryPoint] {
        stride(from: 0, through: hours, by: step).map { hour in
            HistoryPoint(date: start + hour * 3_600, value: value + perHour * hour)
        }
    }

    @Test func sinDatosNoHayProyeccion() {
        #expect(DiskForecast.daysUntilFull([]) == nil)
    }

    @Test func conMenosDeSeisHorasNoHayProyeccion() {
        #expect(DiskForecast.daysUntilFull(linear(from: 50, perHour: 1, hours: 5.9, every: 0.1)) == nil)
    }

    @Test func conPendienteNulaNoHayProyeccion() {
        #expect(DiskForecast.daysUntilFull(linear(from: 50, perHour: 0, hours: 12)) == nil)
    }

    @Test func conPendienteNegativaNoHayProyeccion() {
        #expect(DiskForecast.daysUntilFull(linear(from: 50, perHour: -0.5, hours: 12)) == nil)
    }

    @Test func conSeisHorasYPendientePositivaProyectaLosDiasQueFaltan() throws {
        let days = try #require(DiskForecast.daysUntilFull(linear(from: 50, perHour: 1, hours: 6)))

        #expect(abs(days - 44.0 / 24) < 0.0001)
    }

    @Test func laPendienteSeAjustaAlRuidoConMinimosCuadrados() throws {
        let noisy = linear(from: 60, perHour: 0.25, hours: 24).enumerated().map { index, point in
            HistoryPoint(date: point.date, value: point.value + (index.isMultiple(of: 2) ? 0.2 : -0.2))
        }
        let days = try #require(DiskForecast.daysUntilFull(noisy))

        #expect(abs(days - (100 - 66.0) / 6) < 0.1)
    }

    @Test func unDiscoLlenoSeLlenaEnCeroDias() {
        #expect(DiskForecast.daysUntilFull(linear(from: 97, perHour: 0.5, hours: 8)) == 0)
    }
}
