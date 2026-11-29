import Foundation
import Testing
@testable import OjitoCore

@Suite("SSHLogStream")
struct LiveLogStreamTests {
    let servidor = ServerConfig.prueba()
    let nombrePeligroso = "web'; rm -rf / #"
    let nombreEscapado = #"'web'\''; rm -rf / #'"#

    func stream(_ sesion: SesionGuionada) -> SSHLogStream {
        SSHLogStream(pool: ConectorGuionado([.sesion(sesion)]).pool(), interval: .milliseconds(1))
    }

    func primeros(_ cantidad: Int, de stream: AsyncThrowingStream<[String], any Error>) async throws -> [[String]] {
        var lotes: [[String]] = []
        for try await lote in stream {
            lotes.append(lote)
            if lotes.count == cantidad { break }
        }
        return lotes
    }

    @Test func dockerPideLasUltimasLineasYDespuesSigueDesdeLaUltimaMarca() async throws {
        let sesion = SesionGuionada([
            resultado("2026-11-29T03:40:00.000000001Z arranca\n2026-11-29T03:40:01.000000000Z listo\n"),
            resultado("2026-11-29T03:40:01.000000000Z listo\n2026-11-29T03:40:02.500000000Z pedido\n"),
        ])

        let lotes = try await primeros(2, de: stream(sesion).follow(.container(nombrePeligroso), on: servidor))

        #expect(lotes == [["arranca", "listo"], ["pedido"]])
        #expect(sesion.comandos.prefix(2) == [
            "docker logs --timestamps --tail 200 -- \(nombreEscapado) 2>&1",
            "docker logs --timestamps --since '2026-11-29T03:40:01.000000000Z' -- \(nombreEscapado) 2>&1",
        ])
    }

    @Test func journalctlSigueConElCursorYLoEscapa() async throws {
        let sesion = SesionGuionada([
            resultado("Started orders.\n-- cursor: s=abc;i=1'x\n"),
            resultado("-- No entries --\n"),
            resultado("Stopping orders.\n-- cursor: s=abc;i=2\n"),
        ])

        let lotes = try await primeros(2, de: stream(sesion).follow(.service(nombrePeligroso), on: servidor))

        #expect(lotes == [["Started orders."], ["Stopping orders."]])
        #expect(sesion.comandos.prefix(3) == [
            "journalctl --unit \(nombreEscapado) --lines 200 --output cat --no-pager --show-cursor 2>&1",
            "journalctl --unit \(nombreEscapado) --after-cursor 's=abc;i=1'\\''x' --output cat --no-pager --show-cursor 2>&1",
            "journalctl --unit \(nombreEscapado) --after-cursor 's=abc;i=1'\\''x' --output cat --no-pager --show-cursor 2>&1",
        ])
    }

    @Test func cortarElStreamDejaDeConsultarAlServidor() async throws {
        let sesion = SesionGuionada([resultado("2026-11-29T03:40:00.000000000Z uno\n")] + Array(repeating: resultado(), count: 500))

        _ = try await primeros(1, de: stream(sesion).follow(.container("api"), on: servidor))
        let alCortar = sesion.comandos.count
        try await Task.sleep(for: .milliseconds(150))

        #expect(sesion.comandos.count <= alCortar + 1)
    }

    @Test func cancelarLaTareaQueConsumeCortaElStream() async throws {
        let sesion = SesionGuionada([resultado("2026-11-29T03:40:00.000000000Z uno\n")] + Array(repeating: resultado(), count: 500))
        let logs = stream(sesion)
        let consumidor = Task {
            for try await _ in logs.follow(.container("api"), on: servidor) {}
        }
        try await Task.sleep(for: .milliseconds(20))
        consumidor.cancel()
        _ = await consumidor.result
        let alCancelar = sesion.comandos.count
        try await Task.sleep(for: .milliseconds(150))

        #expect(sesion.comandos.count <= alCancelar + 1)
        #expect(alCancelar < 500)
    }

    @Test func unErrorDeDockerTerminaElStreamConElMensaje() async throws {
        let sesion = SesionGuionada([resultado("Error response from daemon: No such container: api\n", codigo: 1)])

        await #expect(throws: ActionError.commandFailed(exitCode: 1, stderr: "Error response from daemon: No such container: api")) {
            _ = try await primeros(1, de: stream(sesion).follow(.container("api"), on: servidor))
        }
    }

    @Test func sinPermisoSobreDockerLoExplica() async throws {
        let sesion = SesionGuionada([resultado("permission denied while trying to connect to the Docker daemon socket", codigo: 1)])

        await #expect(throws: ActionError.permissionDenied(SSHActions.dockerDeniedMessage)) {
            _ = try await primeros(1, de: stream(sesion).follow(.container("api"), on: servidor))
        }
    }
}
