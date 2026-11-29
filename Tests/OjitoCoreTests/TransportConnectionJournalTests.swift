import Foundation
import Testing
@testable import OjitoCore

@Suite("ConnectionJournal")
struct ConnectionJournalTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ojito-journal-\(UUID().uuidString)", directoryHint: .isDirectory)
    var fileURL: URL { directory.appending(path: "Ojito/connections.log") }
    let servidor = ServerConfig(name: "smx", host: "203.0.113.20", port: 22432, username: "deploy", auth: .password)
    let fecha = Date(timeIntervalSince1970: 1_800_000_000)

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func journal(capacity: Int = 200, maxFileBytes: Int = 1_000_000) -> ConnectionJournal {
        let fecha = self.fecha
        return ConnectionJournal(fileURL: fileURL, capacity: capacity, maxFileBytes: maxFileBytes, now: { fecha })
    }

    private func lines() throws -> [String] {
        try String(contentsOf: fileURL, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    @Test func guardaLosEventosDeCadaServidorEnOrden() async {
        defer { cleanUp() }
        let journal = journal()
        let otro = ServerConfig(name: "db", host: "198.51.100.8", auth: .password)
        await journal.record(.connecting, for: servidor)
        await journal.record(.failed("El servidor rechazó la conexión en el puerto 22432."), for: servidor)
        await journal.record(.connected, for: otro)

        #expect(await journal.events(for: servidor.id).map(\.kind) == [.connecting, .failed("El servidor rechazó la conexión en el puerto 22432.")])
        #expect(await journal.events(for: otro.id).map(\.kind) == [.connected])
        #expect(await journal.events(for: servidor.id).allSatisfy { $0.date == fecha })
    }

    @Test func soloRecuerdaLosUltimosEventosPorServidor() async {
        defer { cleanUp() }
        let journal = journal(capacity: 2)
        await journal.record(.connecting, for: servidor)
        await journal.record(.connected, for: servidor)
        await journal.record(.closed("Desconexión pedida"), for: servidor)

        #expect(await journal.events(for: servidor.id).map(\.kind) == [.connected, .closed("Desconexión pedida")])
    }

    @Test func escribeUnaLineaPorEventoEnElArchivo() async throws {
        defer { cleanUp() }
        let journal = journal()
        await journal.record(.connecting, for: servidor)
        await journal.record(.connected, for: servidor)

        #expect(try lines() == [
            "2027-01-15T08:00:00Z smx deploy@203.0.113.20:22432 Conectando…",
            "2027-01-15T08:00:00Z smx deploy@203.0.113.20:22432 Conectado",
        ])
    }

    @Test func noPermiteInyectarLineasFalsas() async throws {
        defer { cleanUp() }
        let journal = journal()
        var raro = servidor
        raro.name = "smx\n2027-01-15T08:00:00Z falso"
        await journal.record(.failed("uno\ndos"), for: raro)

        #expect(try lines() == ["2027-01-15T08:00:00Z smx 2027-01-15T08:00:00Z falso deploy@203.0.113.20:22432 Falló: uno dos"])
    }

    @Test func rotaElArchivoCuandoSuperaElLimite() async throws {
        defer { cleanUp() }
        let journal = journal(maxFileBytes: 100)
        await journal.record(.connecting, for: servidor)
        await journal.record(.connected, for: servidor)
        await journal.record(.closed("Desconexión pedida"), for: servidor)

        let rotated = fileURL.deletingLastPathComponent().appending(path: "connections.log.1")
        #expect(try lines() == ["2027-01-15T08:00:00Z smx deploy@203.0.113.20:22432 Desconectado: Desconexión pedida"])
        #expect(try String(contentsOf: rotated, encoding: .utf8).split(separator: "\n").count == 2)
    }

    @Test func sinArchivoSoloGuardaEnMemoria() async {
        let journal = ConnectionJournal(fileURL: nil)
        await journal.record(.connected, for: servidor)
        #expect(await journal.events(for: servidor.id).map(\.kind) == [.connected])
    }

    @Test func describeLosErroresDeConexion() {
        #expect(ConnectionEvent.failureDescription(for: ActionError.unreachable("No se llegó.")) == "No se llegó.")
        #expect(ConnectionEvent.failureDescription(for: ActionError.permissionDenied("Rechazada.")) == "Rechazada.")
        #expect(ConnectionEvent.failureDescription(for: ActionError.timeout) == "No respondió a tiempo.")
        #expect(ConnectionEvent.failureDescription(for: CancellationError()) == "Sin conexión.")
    }

    @Test func describeLaCredencialLocalIlegible() {
        #expect(ConnectionEvent.failureDescription(for: ActionError.localCredentialUnavailable("No se pudo leer el Llavero."))
                == "No se pudo leer el Llavero.")
    }

    @Test func registraLaDuracionDeLosPollsLentosConSusSeccionesSoloEnElArchivo() async throws {
        defer { cleanUp() }
        let journal = journal()

        await journal.recordPoll([.docker, .core, .stats], duration: .milliseconds(1_312.4), for: servidor)

        #expect(try lines() == ["2027-01-15T08:00:00Z smx deploy@203.0.113.20:22432 Poll core,docker,stats: 1312 ms"])
        #expect(await journal.events(for: servidor.id).isEmpty)
    }

    @Test func losPollsRapidosNoSeEscriben() async throws {
        defer { cleanUp() }
        let journal = journal()

        await journal.recordPoll([.core], duration: .milliseconds(999), for: servidor)

        #expect(!FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))
    }

    @Test func losPollsQueFallanSeEscribenConSuDuracionYLaCausa() async throws {
        defer { cleanUp() }
        let journal = journal()

        await journal.recordPoll([.core, .docker], duration: .milliseconds(240), failure: ActionError.timeout, for: servidor)

        #expect(try lines() == ["2027-01-15T08:00:00Z smx deploy@203.0.113.20:22432 Poll core,docker falló en 240 ms: No respondió a tiempo."])
        #expect(await journal.events(for: servidor.id).isEmpty)
    }
}
