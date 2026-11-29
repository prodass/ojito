import Foundation
import Testing
import OjitoCore

@MainActor
@Suite("ServerMonitor: persistencia opcional")
struct StoreServerMonitorPersistenceTests {
    let servidor = ServerConfig(name: "web", host: "203.0.113.42", auth: .privateKeyInKeychain)
    let fecha = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func precargaAntesDelPrimerPollYRegistraFallasYRetiroDelUltimoServidor() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let reloj = TestClock(fecha)
        let anterior = HistoryStore(fileURL: archivo.url, now: { reloj.now })
        let id = servidor.id
        await anterior.record(muestraHistorial(id, fecha - 23 * 3600, cpu: 13), sections: [.core])
        await anterior.record(muestraHistorial(id, fecha - 480, cpu: 31), sections: [.core])
        await anterior.record(muestraHistorial(id, fecha - 360), sections: [])

        let almacen = HistoryStore(fileURL: archivo.url, now: { reloj.now })
        let fuente = ScriptedMetricsSource(clock: reloj)
        let monitor = ServerMonitor(source: fuente, persistence: almacen, cadences: .uniform(.zero),
                                    now: { reloj.now }, scheduleNow: { reloj.now })
        monitor.setServers([servidor])
        monitor.start()
        defer { monitor.stop() }
        try await waitUntil("primer poll pendiente") { await fuente.isParked(id, afterFetches: 1) }
        #expect(await monitor.series(.cpu, server: id, range: .hours24) == [
            HistoryPoint(date: fecha - 23 * 3600, value: 13), HistoryPoint(date: fecha - 480, value: 31),
        ])
        #expect(await monitor.series(.cpu, server: id, range: .hours6) == [HistoryPoint(date: fecha - 480, value: 31)])

        await fuente.enqueue([.ok(cpu: 40)], for: id)
        try await waitUntil("primer poll registrado") { await fuente.isParked(id, afterFetches: 2) }
        reloj.advance(by: 180)
        await fuente.enqueue([.fail], for: id)
        try await waitUntil("falla registrada") { await fuente.isParked(id, afterFetches: 3) }
        reloj.advance(by: 180)
        await fuente.enqueue([.ok(cpu: 60)], for: id)
        try await waitUntil("la conexión vuelve") { await fuente.isParked(id, afterFetches: 4) }
        reloj.advance(by: 120)
        await fuente.enqueue([.ok(cpu: 65)], for: id)
        try await waitUntil("cierra el tramo tras el corte") { await fuente.isParked(id, afterFetches: 5) }
        let huecos = await almacen.gaps(server: id, range: .days7, now: reloj.now)
        #expect(huecos.last == .init(start: fecha + 120, end: fecha + 360, reason: .unreachable))
        let cpu = await almacen.recent(server: id, since: fecha)
        #expect(cpu[.init(kind: .cpu)] == [.init(date: fecha, value: 40), .init(date: fecha + 360, value: 60)])

        monitor.setServers([])
        try await waitUntil("el último servidor se olvida") { await almacen.recent(server: id, since: fecha - 25 * 3600).isEmpty }
        #expect(await almacen.gaps(server: id, range: .days7, now: reloj.now).isEmpty)
        #expect(await fuente.forgotten == [id])
    }

    @Test(arguments: [false, true])
    func laSemillaQuedaEnMemoriaYLosPollsSoloSePersistenConAlmacen(_ persistir: Bool) async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let reloj = TestClock(fecha)
        let almacen = HistoryStore(fileURL: archivo.url, now: { reloj.now })
        let fuente = ScriptedMetricsSource(clock: reloj)
        let fecha = fecha
        let id = servidor.id
        let semilla: ServerMonitor.Seeder = { server, _ in
            MonitorSeed(snapshots: [
                muestraHistorial(server.id, fecha - 480, cpu: 5), muestraHistorial(server.id, fecha - 360, cpu: 10),
            ], events: [])
        }
        let monitor: ServerMonitor
        if persistir {
            monitor = ServerMonitor(source: fuente, persistence: almacen, cadences: .uniform(.zero),
                                    seed: semilla, now: { reloj.now }, scheduleNow: { reloj.now })
        } else {
            monitor = ServerMonitor(source: fuente, cadences: .uniform(.zero),
                                    seed: semilla, now: { reloj.now }, scheduleNow: { reloj.now })
        }
        monitor.setServers([servidor])
        monitor.start()
        defer { monitor.stop() }
        try await waitUntil("la semilla está cargada") { await fuente.isParked(id, afterFetches: 1) }
        #expect(await monitor.series(.cpu, server: id, range: .hours6).map(\.value) == [5, 10])
        await fuente.enqueue([.ok(cpu: 40)], for: id)
        try await waitUntil("primer poll") { await fuente.isParked(id, afterFetches: 2) }
        reloj.advance(by: 120)
        await fuente.enqueue([.ok(cpu: 65)], for: id)
        try await waitUntil("segundo poll") { await fuente.isParked(id, afterFetches: 3) }
        #expect(await monitor.series(.cpu, server: id, range: .hours6).map(\.value) == [5, 10, 40, 65])
        if persistir {
            let muestras = await almacen.recent(server: id, since: fecha - 3600)
            #expect(muestras[.init(kind: .cpu)] == [HistoryPoint(date: fecha, value: 40)])
        } else {
            #expect(!FileManager.default.fileExists(atPath: archivo.directorio.path))
        }
    }
}
