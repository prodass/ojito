import Foundation
import Testing
@testable import OjitoCore

@Suite("Operador: logs acotados en el servidor")
struct AgentsOperatorLogsTests {
    private let servidor = ServerConfig.prueba()
    private let nombrePeligroso = "web'; rm -rf / #"
    private let nombreEscapado = #"'web'\''; rm -rf / #'"#

    private func executor(_ sesion: SesionGuionada) -> SSHOperatorExecutor {
        SSHOperatorExecutor(pool: ConectorGuionado([.sesion(sesion)]).pool(), server: servidor)
    }

    private func envuelto(_ salida: String, codigo: Int = 0) -> String {
        "\(salida)\n\(OperatorShell.marker)\(codigo)\n"
    }

    @Test func losLogsDeContenedorSeAcotanEnElServidorYEscapanElNombre() async throws {
        let sesion = SesionGuionada([resultado(envuelto("línea 1\nlínea 2\n"))])

        let logs = try await executor(sesion).logs(.container(nombrePeligroso), lines: 50)

        let esperado = OperatorShell.wrapped("docker logs --tail 50 -- \(nombreEscapado)", limit: OperatorToolbox.outputLimit)
        #expect(logs == "línea 1\nlínea 2\n")
        #expect(sesion.comandos == [esperado])
        #expect(esperado.hasSuffix("| head -c \(OperatorToolbox.outputLimit + OperatorShell.markerReserve)"))
    }

    @Test func losLogsDeServicioSeAcotanEnElServidorYQuitanElRuido() async throws {
        let sesion = SesionGuionada([resultado(envuelto("uno\ndos\n-- No entries --\n"))])

        let logs = try await executor(sesion).logs(.service("ngi nx"), lines: 7)

        let esperado = OperatorShell.wrapped("journalctl --unit 'ngi nx' --lines 7 --output cat --no-pager", limit: OperatorToolbox.outputLimit)
        #expect(logs == "uno\ndos")
        #expect(sesion.comandos == [esperado])
    }

    @Test func dockerSinPermisoSigueSiendoPermissionDenied() async throws {
        let salida = "permission denied while trying to connect to the Docker daemon socket"
        let sesion = SesionGuionada([resultado(envuelto(salida, codigo: 1))])

        await #expect(throws: ActionError.permissionDenied(SSHActions.dockerDeniedMessage)) {
            try await executor(sesion).logs(.container("web"), lines: 10)
        }
    }

    @Test func unComandoQueFallaDevuelveSuSalidaComoError() async throws {
        let sesion = SesionGuionada([resultado(envuelto("Failed to find unit", codigo: 1))])

        await #expect(throws: ActionError.commandFailed(exitCode: 1, stderr: "Failed to find unit")) {
            try await executor(sesion).logs(.service("nope"), lines: 10)
        }
    }

    @Test func conSalidaCortadaPorElTopeDevuelveLoQueLlego() async throws {
        let sesion = SesionGuionada([resultado("línea parcial sin marca")])

        let logs = try await executor(sesion).logs(.container("web"), lines: 10)

        #expect(logs == "línea parcial sin marca")
    }

    @Test func elVisorDeLogsDeLaUIConservaSusComandos() {
        #expect(LogSource.container("web").command(after: nil) == "docker logs --timestamps --tail 200 -- 'web' 2>&1")
        #expect(LogSource.service("nginx").command(after: nil)
            == "journalctl --unit 'nginx' --lines 200 --output cat --no-pager --show-cursor 2>&1")
    }
}
