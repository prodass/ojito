import Foundation
import Synchronization
import Testing
import OjitoCore

@Suite("HistoryStore: mantenimiento y consulta")
struct HistoryStoreMaintenanceTests {
    let servidor = UUID()
    let fecha = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func compactaSoloVentanasCerradasAlAbrirYRecortaCadaRetencionSinPerderPromedios() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let segundo: Int64 = 1_800_000_000
        let paso = segundo / 120
        let diez = segundo / 600
        let cortePasos = paso - 30 * 24 * 30
        let corteDiez = diez - 365 * 24 * 6
        let corteHuecos = segundo - 365 * 86_400
        try await preparar(archivo)
        try archivo.abrir { base in
            _ = try base.filas("""
                INSERT INTO step VALUES
                (1, ?1, 4000, 9000, 0), (1, ?2, 2500, 4500, 0),
                (1, ?3, 1000, 7000, 0), (1, ?4, 2600, 3100, 0),
                (1, ?5, 4000, 5000, 0)
                """, enteros: [cortePasos - 1, cortePasos, paso - 100, paso - 98, paso])
            _ = try base.filas("""
                INSERT INTO tenMinute VALUES (1, ?1, 100, 200, 0), (1, ?2, 200, 300, 0)
                """, enteros: [corteDiez - 1, corteDiez])
            _ = try base.filas("""
                INSERT INTO gap VALUES (?5, ?1, ?2, 0), (?5, ?3, ?4, 1)
                """, enteros: [corteHuecos - 601, corteHuecos - 1, corteHuecos - 600, corteHuecos],
                textos: [servidor.uuidString])
        }
        let reloj = Mutex(fecha)
        let almacen = HistoryStore(fileURL: archivo.url, now: { reloj.withLock { $0 } })
        try #require(await almacen.status == .ready)
        let primera = try revisarRetencion(en: archivo)
        #expect(primera.pasos == [cortePasos, paso - 100, paso - 98, paso].map { [String($0)] })
        #expect(primera.rollups == [
            [String(corteDiez), "200", "300", "0"],
            [String(diez - 4321), "4000", "9000", "0"],
            [String(diez - 4320), "2500", "4500", "0"],
            [String(diez - 20), "1800", "7000", "0"],
        ])
        #expect(primera.huecos == [[String(corteHuecos), "1"]])
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .days7, now: fecha).map(\.value) == [18, 40])
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .days30, now: fecha).map(\.value) == [25, 18, 40])

        reloj.withLock { $0 += 3599 }
        await almacen.record(muestraHistorial(servidor, fecha + 3599), sections: [])
        let antesDeLaHora = try revisarRetencion(en: archivo)
        #expect(antesDeLaHora.rollups == primera.rollups)
        reloj.withLock { $0 += 1 }
        await almacen.record(muestraHistorial(servidor, fecha + 3600), sections: [])
        let despuesDeLaHora = try revisarRetencion(en: archivo)
        #expect(despuesDeLaHora.pasos == [paso - 100, paso - 98, paso].map { [String($0)] })
        #expect(despuesDeLaHora.rollups == Array(primera.rollups.dropFirst()) + [[String(diez), "4000", "5000", "0"]])
        #expect(despuesDeLaHora.huecos.isEmpty)
        let reabierto = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha + 3600 })
        #expect(await reabierto.status == .ready)
        let repetida = try revisarRetencion(en: archivo)
        #expect(repetida.rollups == despuesDeLaHora.rollups)
    }

    @Test func mideElArchivoCon21600TramosDeUnaSerie() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        try await preparar(archivo)
        let primerTramo: Int64 = 15_000_000 - 21_600
        try archivo.abrir { base in
            _ = try base.filas("""
                WITH RECURSIVE datos(n) AS (VALUES(0) UNION ALL SELECT n + 1 FROM datos WHERE n + 1 < ?2)
                INSERT INTO step SELECT 1, ?1 + n, 1250 + n % 7500, 1550 + n % 8000, 0 FROM datos
                """, enteros: [primerTramo, 21_600])
            let filas = try base.filas("SELECT count(*), count(DISTINCT series) FROM step")
            #expect(filas == [["21600", "1"]])
        }
        let tamano = try #require(archivo.url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        print("H1 21 600 tramos: \(tamano) bytes")
    }

    @Test func recomponeLaUltimaVentanaPorSerieSiOtroServidorCerroSuTramoMasTarde() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let otro = UUID()
        let reloj = Mutex(fecha)
        let almacen = HistoryStore(fileURL: archivo.url, now: { reloj.withLock { $0 } })
        await almacen.record(muestraHistorial(servidor, fecha, cpu: 10), sections: [.core])
        await almacen.record(muestraHistorial(servidor, fecha + 120, cpu: 30), sections: [.core])
        await almacen.record(muestraHistorial(otro, fecha + 1800, cpu: 80), sections: [.core])
        await almacen.record(muestraHistorial(otro, fecha + 1920), sections: [])

        reloj.withLock { $0 += 3600 }
        await almacen.record(muestraHistorial(otro, fecha + 3600), sections: [])
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .year1, now: fecha + 3600).map(\.value) == [10])
        #expect(await almacen.series(kind: .cpu, server: otro, range: .year1, now: fecha + 3600).map(\.value) == [80])

        await almacen.record(muestraHistorial(servidor, fecha + 240), sections: [])
        reloj.withLock { $0 += 3600 }
        await almacen.record(muestraHistorial(otro, fecha + 7200), sections: [])
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .year1, now: fecha + 7200).map(\.value) == [20])
        let agregados = try archivo.abrir { base in
            try base.filas("""
                SELECT avg, peak FROM tenMinute JOIN series ON series.id = tenMinute.series
                WHERE kind = ?1 ORDER BY bucket
                """, textos: ["cpu"])
        }
        #expect(agregados == [["2000", "3000"], ["8000", "8000"]])
    }

    @Test func mideLaConsultaAnualSobre52560FilasYDevuelveComoMaximo300Puntos() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = try await preparar(archivo)
        let primerTramo: Int64 = 3_000_000 - 52_560
        try archivo.abrir { base in
            _ = try base.filas("""
                WITH RECURSIVE datos(n) AS (VALUES(0) UNION ALL SELECT n + 1 FROM datos WHERE n + 1 < ?2)
                INSERT INTO tenMinute SELECT 1, ?1 + n, 1250, 9000, 0 FROM datos
                """, enteros: [primerTramo, 52_560])
            let filas = try base.filas("SELECT count(*) FROM tenMinute")
            #expect(filas == [["52560"]])
        }
        let reloj = ContinuousClock()
        let comienzo = reloj.now
        let puntos = await almacen.series(kind: .cpu, server: servidor, range: .year1, now: fecha)
        let duracion = comienzo.duration(to: reloj.now).components
        let milisegundos = Double(duracion.seconds) * 1000 + Double(duracion.attoseconds) / 1e15
        print("H1 consulta anual: \(milisegundos) ms, \(puntos.count) puntos")
        #expect(puntos.count > 0 && puntos.count <= 300)
        #expect(puntos.allSatisfy { $0.value == 12.5 })
        #expect(puntos.first?.date == fecha - 365 * 86_400)
        #expect(puntos.last.map { $0.date < fecha } == true)
        #expect(puntos.map(\.date) == puntos.map(\.date).sorted())
    }

    @Test func borraDelCatalogoSoloLasSeriesQueYaNoTienenDatos() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let segundo: Int64 = 1_800_000_000
        try await preparar(archivo)
        try archivo.abrir { base in
            _ = try base.filas("""
                INSERT INTO series (id, server, kind, subject) VALUES
                (2, ?1, 'containerCPU', 'reciente'), (3, ?1, 'containerCPU', 'anual'),
                (4, ?1, 'containerCPU', 'vencida'), (5, ?1, 'containerCPU', 'vacia')
                """, textos: [servidor.uuidString])
            _ = try base.filas("""
                INSERT INTO step VALUES (2, ?1, 100, 100, 0), (4, ?2, 100, 100, 0)
                """, enteros: [segundo / 120 - 10, segundo / 120 - 400 * 720])
            _ = try base.filas("INSERT INTO tenMinute VALUES (3, ?1, 100, 100, 0)", enteros: [segundo / 600 - 200 * 144])
        }
        let reabierto = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        try #require(await reabierto.status == .ready)
        let series = try archivo.abrir { try $0.filas("SELECT id FROM series ORDER BY id") }
        #expect(series == [["2"], ["3"]])
    }

    @Test func vuelveACrearLaSerieSiElMantenimientoLaBorroConLaAppAbierta() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let reloj = Mutex(fecha)
        let almacen = HistoryStore(fileURL: archivo.url, now: { reloj.withLock { $0 } })
        await almacen.record(muestraHistorial(servidor, fecha, cpu: 10), sections: [.core])
        await almacen.record(muestraHistorial(servidor, fecha + 120, cpu: 10), sections: [.core])
        let despues = fecha + 400 * 86_400
        reloj.withLock { $0 = despues }
        await almacen.record(muestraHistorial(servidor, despues, cpu: 30), sections: [.core])
        await almacen.record(muestraHistorial(servidor, despues + 120, cpu: 30), sections: [.core])
        #expect(await almacen.series(kind: .cpu, server: servidor, range: .days7, now: despues + 120)
                == [HistoryPoint(date: despues, value: 30)])
        let huerfanas = try archivo.abrir { try $0.filas("SELECT count(*) FROM step WHERE series NOT IN (SELECT id FROM series)") }
        #expect(huerfanas == [["0"]])
    }

    @discardableResult
    private func preparar(_ archivo: ArchivoDeHistorial) async throws -> HistoryStore {
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha })
        try #require(await almacen.status == .ready)
        try archivo.abrir { base in
            _ = try base.filas("INSERT INTO series (id, server, kind) VALUES (1, ?1, 'cpu')",
                               textos: [servidor.uuidString])
        }
        return almacen
    }

    private func revisarRetencion(en archivo: ArchivoDeHistorial) throws -> (pasos: [[String]], rollups: [[String]], huecos: [[String]]) {
        try archivo.abrir { base in
            (try base.filas("SELECT bucket FROM step ORDER BY bucket"),
             try base.filas("SELECT bucket, avg, peak, source FROM tenMinute ORDER BY bucket"),
             try base.filas("SELECT end, reason FROM gap ORDER BY end"))
        }
    }
}
