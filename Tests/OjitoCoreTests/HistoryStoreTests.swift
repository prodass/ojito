import Foundation
import Testing
import OjitoCore

@Suite("HistoryStore: escritura")
struct HistoryStoreTests {
    let servidor = UUID()
    let fecha = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func agregaPromediosYPicosYEscribeSoloAlCerrarUnTramoDelServidor() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        try #require(await almacen.status == .ready)
        var a = muestraHistorial(servidor, fecha, cpu: 10.25)
        a.containers = [.init(id: "anterior", name: "cache 'a'; --", image: "", state: .running, cpuPercent: 12, memoryBytes: 300)]
        var b = muestraHistorial(servidor, fecha + 30, cpu: 20.35)
        b.containers = [.init(id: "nuevo", name: "cache 'a'; --", image: "", state: .running, cpuPercent: 8, memoryBytes: 100)]
        await almacen.record(a, sections: [.core, .disk, .stats])
        await almacen.record(b, sections: [.core, .disk, .stats])
        await almacen.record(muestraHistorial(UUID(), fecha + 120), sections: [.core])
        let abiertas = try archivo.abrir { try $0.filas("SELECT count(*) FROM series") }
        #expect(abiertas == [["0"]])

        await almacen.record(muestraHistorial(servidor, fecha + 120), sections: [.os])
        let filas = try archivo.abrir { base in
            try base.filas("""
                SELECT kind, subject, bucket, avg, peak, source FROM series JOIN step ON series.id = step.series
                ORDER BY kind
                """)
        }
        #expect(filas == [
            ["containerCPU", "cache 'a'; --", "15000000", "1000", "1200", "0"],
            ["containerMemory", "cache 'a'; --", "15000000", "200", "300", "0"],
            ["cpu", "", "15000000", "1530", "2035", "0"],
            ["disk", "/srv", "15000000", "2500", "2500", "0"],
            ["dockerCPU", "", "15000000", "500", "600", "0"],
            ["dockerMemory", "", "15000000", "200", "300", "0"],
            ["iowait", "", "15000000", "325", "325", "0"],
            ["load", "", "15000000", "125", "125", "0"],
            ["memory", "", "15000000", "2500", "2500", "0"],
            ["networkRx", "", "15000000", "42", "42", "0"],
            ["networkTx", "", "15000000", "16", "16", "0"],
            ["steal", "", "15000000", "250", "250", "0"],
            ["swap", "", "15000000", "128", "128", "0"],
        ])
        let puntos = await almacen.series(kind: .containerCPU, server: servidor, subject: "cache 'a'; --", range: .days7, now: fecha + 120)
        #expect(puntos == [HistoryPoint(date: fecha, value: 10)])
        let recientes = await almacen.recent(server: servidor, since: fecha)
        #expect(Set(recientes.keys) == [
            .init(kind: .cpu), .init(kind: .memory), .init(kind: .networkRx), .init(kind: .networkTx), .init(kind: .load),
            .init(kind: .dockerCPU), .init(kind: .dockerMemory), .init(kind: .disk, subject: "/srv"),
        ])
        #expect(recientes[.init(kind: .cpu)] == [HistoryPoint(date: fecha, value: 15.3)])
        #expect(recientes[.init(kind: .disk, subject: "/srv")] == [HistoryPoint(date: fecha, value: 25)])
        #expect(await almacen.recent(server: servidor, since: fecha + 1).isEmpty)
    }

    @Test func ignoraValoresDeSeccionesAusentesAunqueElSnapshotLosConserve() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        var muestra = muestraHistorial(servidor, fecha)
        muestra.containers = [.init(id: "a", name: "cache", image: "", state: .running, cpuPercent: 12, memoryBytes: 300)]
        await almacen.record(muestra, sections: [.stats])
        muestra.timestamp = fecha + 120
        await almacen.record(muestra, sections: [.core, .docker])
        muestra.timestamp = fecha + 240
        await almacen.record(muestra, sections: [.disk])
        muestra.timestamp = fecha + 360
        await almacen.record(muestra, sections: [.os])
        let filas = try archivo.abrir { base in
            try base.filas("SELECT kind, bucket FROM series JOIN step ON series.id = step.series ORDER BY bucket, kind")
        }
        #expect(filas == [
            ["containerCPU", "15000000"], ["containerMemory", "15000000"], ["dockerCPU", "15000000"], ["dockerMemory", "15000000"],
            ["cpu", "15000001"], ["iowait", "15000001"], ["load", "15000001"], ["memory", "15000001"],
            ["networkRx", "15000001"], ["networkTx", "15000001"], ["steal", "15000001"], ["swap", "15000001"],
            ["disk", "15000002"],
        ])
    }

    @Test func elCierreDeTodasLasSeriesEsAtomicoYSePuedeReintentar() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        try #require(await almacen.status == .ready)
        try archivo.abrir {
            try $0.ejecutar("""
                CREATE TRIGGER falla_segunda BEFORE INSERT ON step
                WHEN EXISTS (SELECT 1 FROM step) BEGIN SELECT RAISE(ABORT, 'segunda inserción'); END;
                """)
        }
        await almacen.record(muestraHistorial(servidor, fecha), sections: [.core])
        await almacen.record(muestraHistorial(servidor, fecha + 120), sections: [.core])
        let antes = try archivo.abrir { try $0.filas("SELECT (SELECT count(*) FROM series), (SELECT count(*) FROM step)") }
        #expect(antes == [["0", "0"]])
        #expect(await almacen.status == .ready)

        try archivo.abrir { try $0.ejecutar("DROP TRIGGER falla_segunda") }
        await almacen.record(muestraHistorial(servidor, fecha + 120), sections: [.core])
        let despues = try archivo.abrir { try $0.filas("SELECT count(*), min(bucket), max(bucket) FROM step") }
        #expect(despues == [["8", "15000000", "15000000"]])
    }

    @Test func anotaHuecosAlCerrarConYAlReabrirSinFallasObservadas() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        await almacen.record(muestraHistorial(servidor, fecha), sections: [.core])
        await almacen.noteUnreachable(server: servidor, at: fecha + 180)
        await almacen.record(muestraHistorial(servidor, fecha + 360), sections: [.core])
        await almacen.record(muestraHistorial(servidor, fecha + 480), sections: [.os])
        let antes = await almacen.gaps(server: servidor, range: .days7, now: fecha + 480)
        #expect(antes == [.init(start: fecha + 120, end: fecha + 360, reason: .unreachable)])

        let reabierto = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha + 720 })
        await reabierto.record(muestraHistorial(servidor, fecha + 720), sections: [.core])
        await reabierto.record(muestraHistorial(servidor, fecha + 840), sections: [.core])
        await reabierto.record(muestraHistorial(servidor, fecha + 1080), sections: [.core])
        await reabierto.record(muestraHistorial(servidor, fecha + 1200), sections: [.core])
        let despues = await reabierto.gaps(server: servidor, range: .days30, now: fecha + 1200)
        #expect(despues == [
            .init(start: fecha + 120, end: fecha + 360, reason: .unreachable),
            .init(start: fecha + 480, end: fecha + 720, reason: .notMonitored),
        ])
        let filas = try archivo.abrir { try $0.filas("SELECT start, end, reason FROM gap ORDER BY start") }
        #expect(filas == [["1800000120", "1800000360", "1"], ["1800000480", "1800000720", "0"]])
    }

    @Test func lasSeriesQueSePolleanPocoNoAnotanHuecosDelServidor() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        for minuto in 0...25 {
            let secciones: Set<MetricSection> = minuto.isMultiple(of: 10) ? [.core, .disk] : [.core]
            await almacen.record(muestraHistorial(servidor, fecha + Double(minuto * 60)), sections: secciones)
        }

        #expect(await almacen.gaps(server: servidor, range: .days7, now: fecha + 1500).isEmpty)
    }

    @Test func olvidaTodoDeUnServidorEIgnoraLosPollsTardios() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let otro = UUID()
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        for id in [servidor, otro] {
            await almacen.record(muestraHistorial(id, fecha), sections: [.core])
            await almacen.record(muestraHistorial(id, fecha + 360), sections: [.core])
            await almacen.record(muestraHistorial(id, fecha + 480), sections: [.core])
        }
        await almacen.record(muestraHistorial(servidor, fecha + 600), sections: [.core])
        try archivo.abrir {
            try $0.ejecutar("""
                INSERT INTO tenMinute SELECT series, bucket / 5, avg, peak, source
                FROM step WHERE bucket % 5 = 0
                """)
        }
        let antes = try archivo.abrir {
            try $0.filas("SELECT (SELECT count(*) FROM series), (SELECT count(*) FROM step), (SELECT count(*) FROM tenMinute), (SELECT count(*) FROM gap)")
        }
        #expect(antes == [["16", "40", "16", "2"]])

        await almacen.forget(servidor)
        await almacen.noteUnreachable(server: servidor, at: fecha + 700)
        await almacen.record(muestraHistorial(servidor, fecha + 900), sections: [.core])
        await almacen.record(muestraHistorial(servidor, fecha + 1200), sections: [.core])
        #expect(await almacen.recent(server: servidor, since: fecha).isEmpty)
        #expect(await almacen.gaps(server: servidor, range: .year1, now: fecha + 1200).isEmpty)
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .year1, now: fecha + 1200).isEmpty)
        #expect(await almacen.series(kind: .cpu, server: otro, range: .year1, now: fecha + 1200) == [
            HistoryPoint(date: fecha, value: 12.5)
        ])
        let despues = try archivo.abrir {
            try $0.filas("SELECT (SELECT count(*) FROM series), (SELECT count(*) FROM step), (SELECT count(*) FROM tenMinute), (SELECT count(*) FROM gap)")
        }
        #expect(despues == [["8", "16", "8", "1"]])
        let nuevo = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha + 1200 })
        #expect(await nuevo.recent(server: servidor, since: fecha).isEmpty)
    }

    @Test func corrupcionDuranteUnaConsultaDesactivaLasOperacionesSinReescribir() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        try #require(await almacen.status == .ready)
        let desplazamiento = try archivo.abrir { base in
            _ = try base.filas("INSERT INTO series (id, server, kind) VALUES (1, ?1, 'cpu')", textos: [servidor.uuidString])
            try base.ejecutar("INSERT INTO step VALUES (1, 15000000, 1250, 1250, 0)")
            let paginas = try base.filas("SELECT rootpage FROM sqlite_schema WHERE name = 'step'")
            let tamanos = try base.filas("PRAGMA page_size")
            let pagina = try #require(paginas.first?.first.flatMap(UInt64.init))
            let tamano = try #require(tamanos.first?.first.flatMap(UInt64.init))
            return (pagina - 1) * tamano
        }
        let escritura = try FileHandle(forWritingTo: archivo.url)
        try escritura.seek(toOffset: desplazamiento)
        try escritura.write(contentsOf: Data([0]))
        try escritura.close()
        let antes = try Data(contentsOf: archivo.url)
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .days7, now: fecha + 120).isEmpty)
        #expect(await almacen.status == .disabled(.invalidDatabase))
        await almacen.noteUnreachable(server: servidor, at: fecha + 180)
        await almacen.record(muestraHistorial(servidor, fecha + 360), sections: [.core])
        await almacen.forget(servidor)
        #expect(await almacen.recent(server: servidor, since: fecha).isEmpty)
        #expect(await almacen.gaps(server: servidor, range: .year1, now: fecha + 360).isEmpty)
        let despues = try Data(contentsOf: archivo.url)
        #expect(despues == antes)
    }
}

func muestraHistorial(_ servidor: UUID, _ fecha: Date, cpu: Double? = 12.5) -> MetricsSnapshot {
    MetricsSnapshot(
        serverID: servidor, timestamp: fecha, cpuPercent: cpu,
        load: LoadAverage(one: 1.25, five: 0, fifteen: 0),
        memory: MemoryUsage(usedBytes: 256, totalBytes: 1_024),
        swap: MemoryUsage(usedBytes: 128, totalBytes: 512),
        disks: [DiskUsage(mountPoint: "/srv", usedBytes: 64, totalBytes: 256)],
        network: NetworkRate(rxBytesPerSecond: 42.4, txBytesPerSecond: 16),
        uptime: 0, osName: nil, containers: nil, services: [], cpuCores: 2,
        cpuBreakdown: CPUBreakdown(stealPercent: 2.5, iowaitPercent: 3.25))
}
