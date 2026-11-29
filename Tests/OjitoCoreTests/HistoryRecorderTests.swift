import Foundation
import OjitoCore
import Testing

@Suite("HistoryStore: grabador")
struct HistoryRecorderTests {
    private let server = UUID()
    private let base: Int64 = 1_800_000_000

    @Test func guardaTodasLasSeriesConLaEscalaExistenteYLosProcesosEnOrden() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let store = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        await store.recordRecorder([try muestra(base), try muestra(base + 120, avanzada: true)], server: server)

        let rows = try archivo.abrir { try $0.filas("""
            SELECT kind, subject, avg, peak, source FROM series JOIN step ON step.series = series.id ORDER BY kind
            """) }
        let expected = [
            ["containerCPU", "web", "5000"], ["containerDiskRead", "web", "1024"], ["containerDiskWrite", "web", "2048"],
            ["containerMemory", "web", "102400"], ["containerNetworkRx", "web", "3072"], ["containerNetworkTx", "web", "4096"],
            ["cpu", "", "5000"], ["disk", "/srv", "3333"], ["dockerCPU", "", "2500"], ["dockerMemory", "", "102400"],
            ["iowait", "", "1000"], ["load", "", "125"], ["memory", "", "2500"], ["networkRx", "", "1024"],
            ["networkTx", "", "2048"], ["psiCPU", "", "1000"], ["psiIO", "", "200"], ["psiMemory", "", "500"],
            ["steal", "", "800"], ["swap", "", "5120"],
        ]
        #expect(rows == expected.map { $0 + [$0[2], "1"] })
        let at = date(base + 120)
        #expect(await store.recent(server: server, since: date(base))[.init(kind: .disk, subject: "/srv")] == [
            HistoryPoint(date: at, value: 33.33),
        ])
        try archivo.abrir { db throws in
            #expect(try db.filas("SELECT bucket, rank, cpu, memory, user, command FROM processSample ORDER BY bucket, rank") == [
                ["15000000", "0", "8", "42", "app", "server"], ["15000000", "1", "2", "3", "1000", "sleep"],
                ["15000001", "0", "8", "42", "app", "server"], ["15000001", "1", "2", "3", "1000", "sleep"],
            ])
        }
    }

    @Test func guardaHuecosYNoCalculaSeriesTrasUnReinicioOUnaPausaLarga() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let store = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        await store.recordRecorder([
            try muestra(base), try muestra(base + 120, boot: 87), try muestra(base + 840, boot: 87, avanzada: true),
            try muestra(base + 1320, boot: 87, avanzada: true),
        ], server: server)
        #expect(await store.gaps(server: server, range: .days7, now: date(base + 1320)) == [
            .init(start: date(base), end: date(base + 120), reason: .recorderStopped),
            .init(start: date(base + 240), end: date(base + 840), reason: .recorderStopped),
            .init(start: date(base + 960), end: date(base + 1320), reason: .recorderStopped),
        ])
        let rows = try archivo.abrir { try $0.filas("SELECT DISTINCT bucket FROM step") }
        #expect(rows == [["15000011"]])
        #expect(await store.recorderCursor(server: server) == base + 1320)
    }

    @Test func daPrioridadAlGrabadorYReanudaLosPollsAlEnvejecerElUltimoDato() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let store = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        for offset in [0, 120, 240, 360] {
            await store.record(muestraHistorial(server, date(base + Int64(offset)), cpu: 9), sections: [.core])
        }
        await store.recordRecorder([try muestra(base), try muestra(base + 120, avanzada: true), try muestra(base + 129, avanzada: true)], server: server)
        for offset in [480, 720, 729, 840, 960, 1080] {
            await store.record(muestraHistorial(server, date(base + Int64(offset)), cpu: 5), sections: [.core])
        }
        let rows = try archivo.abrir { try $0.filas("""
            SELECT bucket, avg, peak, source FROM step JOIN series ON series.id = step.series
            WHERE kind = 'cpu' ORDER BY bucket
            """) }
        #expect(rows == [["15000000", "900", "900", "0"], ["15000001", "5000", "5000", "1"],
                         ["15000002", "900", "900", "0"], ["15000007", "500", "500", "0"],
                         ["15000008", "500", "500", "0"]])
        let cursor = await store.recorderCursor(server: server)
        #expect(cursor == base + 129)
    }

    @Test func restauraElCursorYOlvidaLosProcesosYLotesTardiosDeUnServidor() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let clock: @Sendable () -> Date = { [base] in Date(timeIntervalSince1970: Double(base)) }
        let first = HistoryStore(fileURL: archivo.url, now: clock)
        let a = try muestra(base)
        let b = try muestra(base + 120, avanzada: true)
        await first.recordRecorder([a], server: server)
        let other = UUID()
        await first.recordRecorder([a], server: other)

        let reopen = HistoryStore(fileURL: archivo.url, now: clock)
        #expect(await reopen.recorderCursor(server: server) == base)
        await reopen.recordRecorder([b, a, b], server: server)
        #expect(await reopen.series(kind: .cpu, server: server, range: .days7, now: date(base + 120)) == [
            HistoryPoint(date: date(base + 120), value: 50),
        ])
        try archivo.abrir { db throws in
            #expect(try db.filas("SELECT name, value FROM cursor WHERE server = ?1", textos: [server.uuidString])
                    == [["recorderLast", b.text]])
        }
        await reopen.forget(server)
        await reopen.recordRecorder([try muestra(base + 240)], server: server)
        #expect(await reopen.recorderCursor(server: server) == nil)
        #expect(await reopen.recorderCursor(server: other) == base)
        try archivo.abrir { db throws in
            #expect(try db.filas("SELECT server, count(*) FROM processSample GROUP BY server") == [[other.uuidString, "2"]])
            #expect(try db.filas("SELECT server FROM cursor") == [[other.uuidString]])
        }
    }

    @Test func purgaElCursorYLosProcesosTrasTreintaDiasSinTocarLosRecientes() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let first = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        let stillRecent = UUID()
        let recent = base + 2 * 86_400
        await first.recordRecorder([try muestra(base)], server: server)
        await first.recordRecorder([try muestra(recent)], server: stillRecent)
        let purged = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base + 31 * 86_400)) })
        #expect(await purged.recorderCursor(server: server) == nil)
        #expect(await purged.recorderCursor(server: stillRecent) == recent)
        try archivo.abrir { db throws in
            #expect(try db.filas("SELECT server, count(*) FROM processSample GROUP BY server") == [[stillRecent.uuidString, "2"]])
            #expect(try db.filas("SELECT server FROM cursor") == [[stillRecent.uuidString]])
        }
    }

    @Test func revierteElLoteEnteroSiFallaLaEscrituraDelCursor() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let store = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        try #require(await store.status == .ready)
        try archivo.abrir { try $0.ejecutar("""
            CREATE TRIGGER stop_cursor BEFORE INSERT ON cursor BEGIN SELECT RAISE(ABORT, 'fixture'); END;
            """) }
        let lines = [try muestra(base), try muestra(base + 120, avanzada: true)]
        await store.recordRecorder(lines, server: server)
        let counts = "SELECT (SELECT count(*) FROM step), (SELECT count(*) FROM processSample), (SELECT count(*) FROM cursor)"
        try archivo.abrir { db throws in
            #expect(try db.filas(counts) == [["0", "0", "0"]])
            try db.ejecutar("DROP TRIGGER stop_cursor")
        }
        await store.recordRecorder(lines, server: server)
        try archivo.abrir { db throws in
            #expect(try db.filas(counts) == [["20", "4", "1"]])
        }
    }

    @Test func reemplazaUnTramoAntiguoYaCompactadoSinMezclarFuentes() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let first = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        for offset in stride(from: Int64(0), through: 1_320, by: 120) {
            await first.record(muestraHistorial(server, date(base + offset), cpu: 9), sections: [.core])
        }
        let readback = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base + 1_800)) })
        try #require(await readback.status == .ready)
        let sql = """
            SELECT bucket, avg, peak, source FROM tenMinute JOIN series ON series.id = tenMinute.series
            WHERE kind = 'cpu' ORDER BY bucket
            """
        let before = try archivo.abrir { try $0.filas(sql) }
        #expect(before == [["3000000", "900", "900", "0"], ["3000001", "900", "900", "0"], ["3000002", "900", "900", "0"]])

        await readback.recordRecorder([try muestra(base), try muestra(base + 120, avanzada: true)], server: server)
        let after = try archivo.abrir { try $0.filas(sql) }
        #expect(after == [["3000000", "5000", "5000", "1"], ["3000001", "900", "900", "0"], ["3000002", "900", "900", "0"]])
    }

    @Test func borraLosHuecosDeLaMacQueQuedanCubiertosAlPonerseAlDia() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        let later = base + 86_400
        let store = HistoryStore(fileURL: archivo.url, now: { [later] in Date(timeIntervalSince1970: Double(later)) })
        await store.recordRecorder([try muestra(base), try muestra(base + 120, avanzada: true)], server: server)
        await store.record(muestraHistorial(server, date(later)), sections: [.core])
        await store.record(muestraHistorial(server, date(later + 120)), sections: [.core])
        try #require(await store.gaps(server: server, range: .days7, now: date(later + 240)).map(\.reason) == [.notMonitored])

        let pending = try stride(from: base + 240, through: later + 240, by: 120).map { try muestra($0) }
        await store.recordRecorder(pending, server: server)
        #expect(await store.gaps(server: server, range: .days7, now: date(later + 240)).isEmpty)
    }

    @Test func recortaLosHuecosDeLaMacQueElGrabadorCubreSoloEnParte() async throws {
        let archivo = ArchivoDeHistorial()
        defer { archivo.limpiar() }
        try archivo.prepararDirectorio()
        let store = HistoryStore(fileURL: archivo.url, now: { [base] in Date(timeIntervalSince1970: Double(base)) })
        try #require(await store.status == .ready)
        try archivo.abrir { try $0.ejecutar("""
            INSERT INTO gap (server, start, end, reason) VALUES
                ('\(server.uuidString)', \(base - 600), \(base + 360), 0),
                ('\(server.uuidString)', \(base + 480), \(base + 1200), 1),
                ('\(server.uuidString)', \(base + 1440), \(base + 1680), 2);
            """) }
        await store.recordRecorder([try muestra(base), try muestra(base + 120, avanzada: true),
                                    try muestra(base + 240), try muestra(base + 600, avanzada: true)], server: server)
        #expect(await store.gaps(server: server, range: .days7, now: date(base + 1680)) == [
            .init(start: date(base - 600), end: date(base), reason: .notMonitored),
            .init(start: date(base + 360), end: date(base + 600), reason: .recorderStopped),
            .init(start: date(base + 600), end: date(base + 1200), reason: .unreachable),
            .init(start: date(base + 1440), end: date(base + 1680), reason: .recorderStopped),
        ])
    }

    private func date(_ seconds: Int64) -> Date { Date(timeIntervalSince1970: Double(seconds)) }

    private func muestra(_ timestamp: Int64, boot: Int64 = 42, avanzada: Bool = false) throws -> RecorderLine {
        let cpu = avanzada ? "130 0 110 740 60 0 22 38" : "100 0 100 700 50 0 20 30"
        let net = avanzada ? "220 440" : "100 200"
        let psi = avanzada ? "12010 0 6020 0 2430 0" : "10 0 20 0 30 0"
        let container = avanzada ? "61000 99 100 140 0 130 260 390 520 4" : "1000 98 89 140 0 10 20 30 40 2"
        let line = "1 \(timestamp) \(boot) 2 c \(cpu) m 2048 1536 8 3 n \(net) l 1.25 2.5 3.5 p \(psi)"
            + "\td 1000 250 500 /srv\tk \(container) web\tt 8 42 app server\tt 2 3 1000 sleep"
        return try #require(RecorderLine.parse(line))
    }
}
