import Foundation
import Testing
@testable import OjitoCore

@Suite("SSHActions")
struct LiveSSHActionsTests {
    let servidor = ServerConfig.prueba()
    let nombrePeligroso = "web'; rm -rf / #"
    let nombreEscapado = #"'web'\''; rm -rf / #'"#

    func acciones(_ sesion: SesionGuionada, proveedor: ProveedorFalso? = nil) -> SSHActions {
        acciones(ConectorGuionado([.sesion(sesion)]), proveedor: proveedor)
    }

    func acciones(_ conector: ConectorGuionado, proveedor: ProveedorFalso? = nil) -> SSHActions {
        SSHActions(pool: conector.pool(), providers: { _ in proveedor })
    }

    func privilegiado(_ comando: String) -> String {
        #"if [ "$(id -u)" -eq 0 ]; then \#(comando); else sudo -n \#(comando); fi"#
    }

    @Test func reiniciarUnContenedorEscapaElNombre() async throws {
        let sesion = SesionGuionada([resultado()])

        try await acciones(sesion).restartContainer(nombrePeligroso, on: servidor)

        #expect(sesion.comandos == ["docker restart -- \(nombreEscapado)"])
    }

    @Test func detenerUnContenedorEscapaElNombre() async throws {
        let sesion = SesionGuionada([resultado()])

        try await acciones(sesion).stopContainer(nombrePeligroso, on: servidor)

        #expect(sesion.comandos == ["docker stop -- \(nombreEscapado)"])
    }

    @Test func iniciarUnContenedorEscapaElNombre() async throws {
        let sesion = SesionGuionada([resultado()])

        try await acciones(sesion).startContainer(nombrePeligroso, on: servidor)

        #expect(sesion.comandos == ["docker start -- \(nombreEscapado)"])
    }

    @Test func detenerSinPermisoDeDockerEsPermissionDenied() async throws {
        let stderr = "permission denied while trying to connect to the Docker daemon socket at unix:///var/run/docker.sock"
        let sesion = SesionGuionada([resultado(stderr: stderr, codigo: 1)])

        await #expect(throws: ActionError.permissionDenied(SSHActions.dockerDeniedMessage)) {
            try await acciones(sesion).stopContainer("web", on: servidor)
        }
    }

    @Test func losLogsPidenLasUltimasLineasConElNombreEscapado() async throws {
        let sesion = SesionGuionada([resultado("línea 1\nlínea 2\n")])

        let logs = try await acciones(sesion).containerLogs(nombrePeligroso, lines: 200, on: servidor)

        #expect(logs == "línea 1\nlínea 2\n")
        #expect(sesion.comandos == ["docker logs --tail 200 -- \(nombreEscapado) 2>&1"])
    }

    @Test func losLogsNoPidenUnaCantidadNegativa() async throws {
        let sesion = SesionGuionada([resultado()])

        _ = try await acciones(sesion).containerLogs("web", lines: -3, on: servidor)

        #expect(sesion.comandos == ["docker logs --tail 0 -- 'web' 2>&1"])
    }

    @Test func dockerSinPermisoEsPermissionDenied() async throws {
        let stderr = "permission denied while trying to connect to the Docker daemon socket at unix:///var/run/docker.sock"
        let sesion = SesionGuionada([resultado(stderr: stderr, codigo: 1)])

        await #expect(throws: ActionError.permissionDenied(SSHActions.dockerDeniedMessage)) {
            try await acciones(sesion).restartContainer("web", on: servidor)
        }
    }

    @Test func otroFalloDeDockerEsComandoFallido() async throws {
        let sesion = SesionGuionada([resultado(stderr: "Error: No such container: web", codigo: 1)])

        await #expect(throws: ActionError.commandFailed(exitCode: 1, stderr: "Error: No such container: web")) {
            try await acciones(sesion).restartContainer("web", on: servidor)
        }
    }

    @Test func reiniciarUnServicioUsaSudoSinContrasenaYEscapaElNombre() async throws {
        let sesion = SesionGuionada([resultado()])

        try await acciones(sesion).restartService(nombrePeligroso, on: servidor)

        #expect(sesion.comandos == [privilegiado("systemctl restart -- \(nombreEscapado)")])
    }

    @Test(arguments: ["sudo: a password is required\n", "sudo: a terminal is required to read the password; either use the -S option to read from standard input or configure an askpass helper\n"])
    func sudoQuePideContrasenaEsPermissionDenied(_ stderr: String) async throws {
        let sesion = SesionGuionada([resultado(stderr: stderr, codigo: 1)])

        await #expect(throws: ActionError.permissionDenied(SSHActions.sudoRequiredMessage)) {
            try await acciones(sesion).restartService("nginx", on: servidor)
        }
    }

    @Test func unServicioQueFallaEsComandoFallido() async throws {
        let stderr = "Failed to restart nginx.service: Unit nginx.service not found.\n"
        let sesion = SesionGuionada([resultado(stderr: stderr, codigo: 5)])

        await #expect(throws: ActionError.commandFailed(exitCode: 5, stderr: stderr)) {
            try await acciones(sesion).restartService("nginx", on: servidor)
        }
    }

    @Test func rebootPorSSHVerificaSudoYNoUsaLaAPI() async throws {
        let proveedor = ProveedorFalso()
        let sesion = SesionGuionada([resultado(), resultado()])
        var conProveedor = servidor
        conProveedor.provider = ProviderRef(kind: .hetzner, machineID: "42")

        try await acciones(sesion, proveedor: proveedor).reboot(conProveedor)

        #expect(sesion.comandos == [privilegiado("true"), privilegiado("reboot")])
        #expect(proveedor.reiniciados.isEmpty)
    }

    @Test func rebootQueCortaElCanalCuentaComoHecho() async throws {
        let proveedor = ProveedorFalso()
        let sesion = SesionGuionada([resultado(), .fallaElCanal])
        var conProveedor = servidor
        conProveedor.provider = ProviderRef(kind: .hetzner, machineID: "42")

        try await acciones(sesion, proveedor: proveedor).reboot(conProveedor)

        #expect(proveedor.reiniciados.isEmpty)
    }

    @Test func rebootSinSudoEsPermissionDeniedYNoUsaLaAPI() async throws {
        let proveedor = ProveedorFalso()
        let sesion = SesionGuionada([resultado(stderr: "sudo: a password is required\n", codigo: 1)])
        var conProveedor = servidor
        conProveedor.provider = ProviderRef(kind: .hetzner, machineID: "42")

        await #expect(throws: ActionError.permissionDenied(SSHActions.sudoRequiredMessage)) {
            try await acciones(sesion, proveedor: proveedor).reboot(conProveedor)
        }
        #expect(sesion.comandos == [privilegiado("true")])
        #expect(proveedor.reiniciados.isEmpty)
    }

    @Test func rebootSinSSHUsaLaAPIDelProveedor() async throws {
        let proveedor = ProveedorFalso()
        let ref = ProviderRef(kind: .hetzner, machineID: "42")
        var conProveedor = servidor
        conProveedor.provider = ref

        try await acciones(ConectorGuionado([.error(FallaDeTransporte())]), proveedor: proveedor).reboot(conProveedor)

        #expect(proveedor.reiniciados == [ref])
    }

    @Test func rebootSinSSHNiProveedorPropagaElError() async throws {
        await #expect(throws: ActionError.notConnected) {
            try await acciones(ConectorGuionado([.error(FallaDeTransporte())])).reboot(servidor)
        }
    }

    @Test func rebootConHostKeyCambiadaNoUsaLaAPI() async throws {
        let proveedor = ProveedorFalso()
        let cambio = HostKeyMismatchError(host: servidor.host, port: 22, expected: "SHA256:viejo", actual: "SHA256:nuevo")
        var conProveedor = servidor
        conProveedor.provider = ProviderRef(kind: .hetzner, machineID: "42")

        await #expect(throws: ActionError.hostKeyChanged(host: servidor.host, expected: "SHA256:viejo", actual: "SHA256:nuevo")) {
            try await acciones(ConectorGuionado([.error(cambio)]), proveedor: proveedor).reboot(conProveedor)
        }
        #expect(proveedor.reiniciados.isEmpty)
    }

    @Test func rebootSinSSHUsaElTokenDelLlaveroYElClienteDelProveedor() async throws {
        var conProveedor = servidor
        conProveedor.provider = ProviderRef(kind: .hetzner, machineID: "42")
        let credenciales = InMemoryCredentialStore([CredentialKey(serverID: servidor.id, kind: .providerToken): testToken])
        let transporte = RecordingTransport(try .fixture("hetzner-action", status: 201))
        let acciones = SSHActions(
            pool: ConectorGuionado([.error(FallaDeTransporte())]).pool(),
            credentials: credenciales,
            transport: transporte)

        try await acciones.reboot(conProveedor)

        let enviado = SentRequest(try #require(await transporte.lastRequest))
        #expect(enviado.method == "POST")
        #expect(enviado.url == "https://api.hetzner.cloud/v1/servers/42/actions/reboot")
        #expect(enviado.authorization == "Bearer \(testToken)")
    }

    @Test func rebootSinSSHYSinTokenPropagaElError() async throws {
        var conProveedor = servidor
        conProveedor.provider = ProviderRef(kind: .hetzner, machineID: "42")
        let transporte = RecordingTransport(StubResponse())
        let acciones = SSHActions(
            pool: ConectorGuionado([.error(FallaDeTransporte())]).pool(),
            credentials: InMemoryCredentialStore(),
            transport: transporte)

        await #expect(throws: ActionError.notConnected) { try await acciones.reboot(conProveedor) }
        #expect(await transporte.requests.isEmpty)
    }

    @Test func testConnectionDevuelveElNombreDelSistema() async throws {
        let sesion = SesionGuionada([resultado("PRETTY_NAME=\"Debian GNU/Linux 12 (bookworm)\"\n")])

        let nombre = try await acciones(sesion).testConnection(servidor)

        #expect(nombre == "Debian GNU/Linux 12 (bookworm)")
        #expect(sesion.comandos == ["grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null || uname -sr"])
    }

    @Test func testConnectionSinOSReleaseDevuelveElKernel() async throws {
        let sesion = SesionGuionada([resultado("Linux 6.1.0-18-amd64\n")])

        let nombre = try await acciones(sesion).testConnection(servidor)

        #expect(nombre == "Linux 6.1.0-18-amd64")
    }

    @Test func testConnectionInformaUnCambioDeHostKey() async throws {
        let cambio = HostKeyMismatchError(host: servidor.host, port: 22, expected: "SHA256:viejo", actual: "SHA256:nuevo")

        await #expect(throws: ActionError.hostKeyChanged(host: servidor.host, expected: "SHA256:viejo", actual: "SHA256:nuevo")) {
            try await acciones(ConectorGuionado([.error(cambio)])).testConnection(servidor)
        }
    }

    @Test func testConnectionConCredencialesRechazadasPropagaPermissionDenied() async throws {
        let rechazo = ActionError.permissionDenied("El servidor rechazó la contraseña.")

        await #expect(throws: rechazo) {
            try await acciones(ConectorGuionado([.error(rechazo)])).testConnection(servidor)
        }
    }
}
