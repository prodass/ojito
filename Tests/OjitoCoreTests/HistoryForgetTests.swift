import Foundation
import SQLite3
import Synchronization
import Testing
import OjitoCore

@Suite("HistoryStore: olvidar un servidor")
struct HistoryForgetTests {
    let servidor = UUID()
    let otro = UUID()
    let fecha = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func forgetEsperaElCandadoDeOtraConexionYBorraEnDisco() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = try await almacenConDatos(en: archivo)

        let candado = CandadoDeEscritura(url: archivo.url, durante: 0.3)
        try #require(candado.tomado)
        await almacen.forget(servidor)
        candado.esperar()

        try #expect(filasEnDisco(de: servidor, en: archivo) == 0)
        let reabierto = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha + 360 })
        #expect(await reabierto.recent(server: servidor, since: fecha - 3_600).isEmpty)
        #expect(await reabierto.series(kind: .cpu, server: servidor, range: .year1, now: fecha + 360).isEmpty)
    }

    @Test(arguments: ["record", "recordRecorder"])
    func unBorradoFallidoSeReintentaEnLaSiguienteEscritura(escritura: String) async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let almacen = try await almacenConDatos(en: archivo)
        try archivo.abrir { try $0.ejecutar("CREATE TRIGGER rechaza BEFORE DELETE ON series BEGIN SELECT RAISE(ABORT, 'prueba'); END") }

        await almacen.forget(servidor)
        try #require(try filasEnDisco(de: servidor, en: archivo) > 0)
        try archivo.abrir { try $0.ejecutar("DROP TRIGGER rechaza") }
        if escritura == "record" {
            await almacen.record(muestraHistorial(otro, fecha + 480), sections: [.core])
        } else {
            let linea = try #require(RecorderLine.parse(
                "1 \(1_800_000_480) 42 2 c 100 0 100 700 50 0 20 30 m 2048 1536 0 0 n 100 200 l 1 2 3 p 0 0 0 0 0 0"))
            await almacen.recordRecorder([linea], server: otro)
        }

        try #expect(filasEnDisco(de: servidor, en: archivo) == 0)
        let reabierto = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha + 480 })
        #expect(await reabierto.series(kind: .cpu, server: servidor, range: .year1, now: fecha + 480).isEmpty)
    }

    private func almacenConDatos(en archivo: ArchivoDeHistorial) async throws -> HistoryStore {
        let almacen = HistoryStore(fileURL: archivo.url, now: { [fecha] in fecha + 360 })
        try #require(await almacen.status == .ready)
        for segundos in [0.0, 120, 240, 360] {
            await almacen.record(muestraHistorial(servidor, fecha + segundos), sections: [.core])
        }
        try #require(try filasEnDisco(de: servidor, en: archivo) > 0)
        return almacen
    }

    private func filasEnDisco(de servidor: UUID, en archivo: ArchivoDeHistorial) throws -> Int {
        let filas = try archivo.abrir {
            try $0.filas("""
                SELECT (SELECT count(*) FROM series WHERE server = ?1)
                     + (SELECT count(*) FROM step WHERE series IN (SELECT id FROM series WHERE server = ?1))
                """, textos: [servidor.uuidString])
        }
        return try #require(filas.first?.first.flatMap { Int($0) })
    }
}

private final class CandadoDeEscritura: Sendable {
    private let listo = DispatchSemaphore(value: 0)
    private let terminado = DispatchSemaphore(value: 0)
    private let codigo = Mutex<Int32>(SQLITE_ERROR)

    var tomado: Bool { codigo.withLock { $0 } == SQLITE_OK }

    init(url: URL, durante segundos: TimeInterval) {
        let ruta = url.path
        Thread.detachNewThread { [self] in
            var conexion: OpaquePointer?
            sqlite3_open(ruta, &conexion)
            let resultado = sqlite3_exec(conexion, "BEGIN IMMEDIATE", nil, nil, nil)
            codigo.withLock { $0 = resultado }
            listo.signal()
            Thread.sleep(forTimeInterval: segundos)
            sqlite3_exec(conexion, "ROLLBACK", nil, nil, nil)
            sqlite3_close(conexion)
            terminado.signal()
        }
        listo.wait()
    }

    func esperar() { terminado.wait() }
}
