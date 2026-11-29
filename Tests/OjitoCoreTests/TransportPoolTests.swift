import Foundation
import Testing
@testable import OjitoCore

@Suite("SSHConnectionPool")
struct TransportPoolTests {
    let conector: FakeConnector
    let reloj = FakeClock()
    let servidor = ServerConfig.prueba()

    init() {
        conector = FakeConnector()
    }

    private func pool(_ conector: FakeConnector? = nil) -> SSHConnectionPool {
        let conector = conector ?? self.conector
        let reloj = self.reloj
        return SSHConnectionPool(connect: { try await conector.connect($0) }, now: { reloj.now() }, livenessTimeout: .milliseconds(50))
    }

    @Test func reutilizaLaConexionEntreComandos() async throws {
        let pool = pool()

        let primero = try await pool.run("uptime", stdin: nil, on: servidor)
        let segundo = try await pool.run("df", stdin: "datos", on: servidor)

        #expect(primero == CommandResult(stdout: "ok", stderr: "", exitCode: 0))
        #expect(segundo.exitCode == 0)
        #expect(conector.intentos == 1)
        #expect(conector.sesiones.first?.comandos.map(\.0) == ["uptime", "df"])
        #expect(conector.sesiones.first?.comandos.last?.1 == "datos")
    }

    @Test func comandosConcurrentesCompartenElIntentoDeConexion() async throws {
        let lento = FakeConnector(demora: .milliseconds(50))
        let pool = pool(lento)
        let servidor = self.servidor

        async let a = pool.run("a", stdin: nil, on: servidor)
        async let b = pool.run("b", stdin: nil, on: servidor)
        _ = try await (a, b)

        #expect(lento.intentos == 1)
    }

    @Test func devuelveElCodigoDeSalidaSinFallar() async throws {
        let fallido = CommandResult(stdout: "", stderr: "no such unit", exitCode: 5)
        conector.encolar(.sesion(FakeSession(.responde(fallido))))

        let resultado = try await pool().run("systemctl restart x", stdin: nil, on: servidor)

        #expect(resultado == fallido)
    }

    @Test func reconectaSiLaSesionSeCayo() async throws {
        let pool = pool()
        _ = try await pool.run("uno", stdin: nil, on: servidor)
        conector.sesiones[0].caer()

        _ = try await pool.run("dos", stdin: nil, on: servidor)

        #expect(conector.intentos == 2)
        #expect(conector.sesiones[1].comandos.map(\.0) == ["dos"])
    }

    @Test func reconectaSiCambiaLaConfiguracion() async throws {
        let pool = pool()
        _ = try await pool.run("uno", stdin: nil, on: servidor)
        var editado = servidor
        editado.host = "203.0.113.20"

        _ = try await pool.run("dos", stdin: nil, on: editado)

        #expect(conector.intentos == 2)
        #expect(conector.sesiones[0].cerrada)
    }

    @Test func editarDatosQueNoSonDeConexionMantieneLaSesion() async throws {
        let pool = pool()
        _ = try await pool.run("uno", stdin: nil, on: servidor)
        var editado = servidor
        editado.name = "otro nombre"
        editado.monitoredServices = ["nginx"]
        editado.provider = ProviderRef(kind: .hetzner, machineID: "42")

        _ = try await pool.run("dos", stdin: nil, on: editado)

        #expect(conector.intentos == 1)
        #expect(!conector.sesiones[0].cerrada)
    }

    @Test(arguments: [
        { (s: inout ServerConfig) in s.port = 2222 },
        { (s: inout ServerConfig) in s.username = "deploy" },
        { (s: inout ServerConfig) in s.auth = .privateKeyInKeychain },
    ] as [@Sendable (inout ServerConfig) -> Void])
    func editarDatosDeConexionReconecta(_ editar: @Sendable (inout ServerConfig) -> Void) async throws {
        let pool = pool()
        _ = try await pool.run("uno", stdin: nil, on: servidor)
        var editado = servidor
        editar(&editado)

        _ = try await pool.run("dos", stdin: nil, on: editado)

        #expect(conector.intentos == 2)
        #expect(conector.sesiones[0].cerrada)
    }

    @Test func unCambioDeHostKeySigueVisibleDuranteElBackoff() async throws {
        let cambio = HostKeyMismatchError(host: "203.0.113.10", port: 22, expected: "SHA256:a", actual: "SHA256:b")
        let conector = FakeConnector([.error(cambio), .error(cambio)])
        let pool = pool(conector)

        await #expect(throws: cambio) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: cambio) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(conector.intentos == 1)

        reloj.avanzar(.seconds(1))
        await #expect(throws: cambio) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(conector.intentos == 2)
    }

    @Test func unRechazoDeAutenticacionSigueVisibleDuranteElBackoff() async throws {
        let rechazo = ActionError.permissionDenied("rechazada")
        let conector = FakeConnector([.error(rechazo)])
        let pool = pool(conector)

        await #expect(throws: rechazo) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: rechazo) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(conector.intentos == 1)
    }

    @Test func unaCredencialLocalIlegibleNoSeReintentaDuranteElBackoff() async throws {
        let local = ActionError.localCredentialUnavailable("No se pudo leer el Llavero.")
        let conector = FakeConnector([.error(local), .error(local)])
        let pool = pool(conector)

        await #expect(throws: local) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: local) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(conector.intentos == 1)
    }

    @Test func laCausaDeUnaConexionFallidaSigueVisibleDuranteElBackoff() async throws {
        let inalcanzable = ActionError.unreachable("El servidor rechazó la conexión en el puerto 22.")
        let conector = FakeConnector([.error(inalcanzable)])
        let pool = pool(conector)

        await #expect(throws: inalcanzable) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: inalcanzable) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(conector.intentos == 1)
    }

    @Test func volverAConfiarOlvidaLaLlaveYReintentaSinEsperarElBackoff() async throws {
        let directorio = FileManager.default.temporaryDirectory.appending(path: "ojito-pool-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directorio) }
        let knownHosts = KnownHostsStore(fileURL: directorio.appending(path: "known_hosts.json"))
        let llaveVieja = TransportKnownHostsTests.ed25519
        let llaveNueva = TransportKnownHostsTests.rsa
        _ = try knownHosts.verify(host: servidor.host, port: servidor.port, openSSHKey: llaveVieja)
        let servidor = self.servidor
        let conector = FakeConnector()
        let reloj = self.reloj
        let pool = SSHConnectionPool(
            connect: { config in
                _ = try knownHosts.verify(host: config.host, port: config.port, openSSHKey: llaveNueva)
                return try await conector.connect(config)
            },
            now: { reloj.now() },
            knownHosts: knownHosts)

        await #expect(throws: HostKeyMismatchError.self) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: HostKeyMismatchError.self) { try await pool.run("a", stdin: nil, on: servidor) }

        try await pool.trustNewHostKey(of: servidor)
        _ = try await pool.run("a", stdin: nil, on: servidor)

        #expect(conector.intentos == 1)
        #expect(try knownHosts.verify(host: servidor.host, port: servidor.port, openSSHKey: llaveNueva) == .matches)
    }

    @Test func unFalloDelCanalConLaConexionMuertaDescartaLaSesion() async throws {
        conector.encolar(.sesion(FakeSession(.fallaElCanal)))
        let pool = pool()

        await #expect(throws: ActionError.notConnected) {
            try await pool.run("uno", stdin: nil, on: servidor)
        }
        #expect(await eventualmente { conector.sesiones[0].cerrada })
        _ = try await pool.run("dos", stdin: nil, on: servidor)

        #expect(conector.intentos == 2)
    }

    @Test func unFalloDeUnCanalNoCierraLaConexionCompartida() async throws {
        let sesion = FakeSession(.fallaCon("docker logs"))
        conector.encolar(.sesion(sesion))
        let pool = pool()

        await #expect(throws: ActionError.notConnected) {
            try await pool.run("docker logs", stdin: nil, on: servidor)
        }
        #expect(await eventualmente { sesion.comandos.map(\.0).contains("true") })
        try await Task.sleep(for: .milliseconds(100))
        _ = try await pool.run("uptime", stdin: nil, on: servidor)

        #expect(!sesion.cerrada)
        #expect(conector.intentos == 1)
    }

    @Test func cadaComandoLlevaUnTopeEnElServidorUnSegundoMenorQueElDelCliente() async throws {
        let pool = pool()

        _ = try await pool.run("uptime", stdin: nil, on: servidor)
        _ = try await pool.run("docker logs web", stdin: nil, on: servidor, timeout: .seconds(10))

        #expect(conector.sesiones.first?.topes == [.seconds(4), .seconds(9)])
    }

    @Test func unTopeVencidoEnElServidorEsTimeoutYConservaLaConexion() async throws {
        let reloj = self.reloj
        let sesion = FakeSession(.responde(CommandResult(stdout: "parcial", stderr: "\nojito:remote-timeout\n", exitCode: 124)),
                                 alCorrer: { reloj.avanzar(.seconds(9)) })
        conector.encolar(.sesion(sesion))
        let pool = pool()

        await #expect(throws: ActionError.timeout) {
            try await pool.run("docker logs web", stdin: nil, on: servidor, timeout: .seconds(10))
        }

        #expect(!sesion.cerrada)
        _ = try? await pool.run("uptime", stdin: nil, on: servidor)
        #expect(conector.intentos == 1)
    }

    @Test func unCodigo124AntesDelTopeEsDelComandoYSeDevuelveTalCual() async throws {
        let propio = CommandResult(stdout: "payload", stderr: "diagnostico", exitCode: 124)
        let reloj = self.reloj
        conector.encolar(.sesion(FakeSession(.responde(propio), alCorrer: { reloj.avanzar(.milliseconds(8_900)) })))

        let resultado = try await pool().run("docker logs web", stdin: nil, on: servidor, timeout: .seconds(10))

        #expect(resultado == propio)
    }

    @Test func elTopeDelServidorEnSegundosEnterosEsElMismoQueUsaParaReconocerElCorte() async throws {
        let reloj = self.reloj
        let sesion = FakeSession(.responde(CommandResult(stdout: "", stderr: "\nojito:remote-timeout\n", exitCode: 124)),
                                 alCorrer: { reloj.avanzar(.milliseconds(1_100)) })
        conector.encolar(.sesion(sesion))

        await #expect(throws: ActionError.timeout) {
            try await pool().run("docker logs web", stdin: nil, on: servidor, timeout: .milliseconds(2_800))
        }
        #expect(sesion.topes == [.seconds(1)])
    }

    @Test func sinTimeoutEnElServidorUnCodigo124DespuesDelTopeEsDelComando() async throws {
        let reloj = self.reloj
        let bin = try DirectorioDeHerramientas(["/bin/cat"])
        defer { bin.limpiar() }
        let sesion = SesionDeShellLocal(path: bin.path, alCorrer: { reloj.avanzar(.milliseconds(2_500)) })

        let resultado = try await pool(conectandoA: sesion).run(
            "printf payload; printf diagnostico >&2; exit 124", stdin: nil, on: servidor, timeout: .seconds(3))

        #expect(resultado == CommandResult(stdout: "payload", stderr: "diagnostico", exitCode: 124))
    }

    @Test func conTimeoutEnElServidorUnCorteRealEsTimeout() async throws {
        let reloj = self.reloj
        let sesion = SesionDeShellLocal(path: "/usr/bin:/bin", alCorrer: { reloj.avanzar(.milliseconds(1_500)) })

        await #expect(throws: ActionError.timeout) {
            try await pool(conectandoA: sesion).run("sleep 30", stdin: nil, on: servidor, timeout: .seconds(2))
        }
    }

    @Test func laMarcaDelTopeNuncaLlegaAlLlamador() async throws {
        let sesion = SesionDeShellLocal(path: "/usr/bin:/bin", alCorrer: {})

        let resultado = try await pool(conectandoA: sesion).run(
            "printf payload; printf diagnostico >&2; exit 124", stdin: nil, on: servidor, timeout: .seconds(3))

        #expect(resultado == CommandResult(stdout: "payload", stderr: "diagnostico", exitCode: 124))
    }

    @Test func unCodigo124ConMarcaAntesDelTopeSeDevuelveSinLaMarca() async throws {
        conector.encolar(.sesion(FakeSession(.responde(CommandResult(stdout: "x", stderr: "diag\nojito:remote-timeout\n", exitCode: 124)))))

        let resultado = try await pool().run("docker logs web", stdin: nil, on: servidor, timeout: .seconds(10))

        #expect(resultado == CommandResult(stdout: "x", stderr: "diag", exitCode: 124))
    }

    private func pool(conectandoA sesion: SesionDeShellLocal) -> SSHConnectionPool {
        let reloj = self.reloj
        return SSHConnectionPool(connect: { _ in sesion }, now: { reloj.now() }, livenessTimeout: .milliseconds(50))
    }

    @Test func timeoutConLaConexionColgadaDescartaLaSesionYReconecta() async throws {
        conector.encolar(.sesion(FakeSession(.seCuelga)))
        let pool = pool()

        await #expect(throws: ActionError.timeout) {
            try await pool.run("docker stats", stdin: nil, on: servidor, timeout: .milliseconds(50))
        }

        #expect(await eventualmente { conector.sesiones[0].cerrada })
        _ = try await pool.run("uptime", stdin: nil, on: servidor)
        #expect(conector.intentos == 2)
    }

    @Test func backoffExponencialFallaRapidoEntreIntentos() async throws {
        let caido = FakeConnector([.error(ActionError.notConnected), .error(ActionError.notConnected)])
        let pool = pool(caido)

        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(caido.intentos == 1)

        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(caido.intentos == 1)

        reloj.avanzar(.seconds(1))
        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(caido.intentos == 2)

        reloj.avanzar(.seconds(1))
        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        #expect(caido.intentos == 2)

        reloj.avanzar(.seconds(1))
        _ = try await pool.run("a", stdin: nil, on: servidor)
        #expect(caido.intentos == 3)
    }

    @Test func elBackoffEsPorServidor() async throws {
        let mixto = FakeConnector([.error(ActionError.notConnected)])
        let pool = pool(mixto)

        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        _ = try await pool.run("a", stdin: nil, on: .prueba(host: "198.51.100.7"))

        #expect(mixto.intentos == 2)
    }

    @Test func unaConexionExitosaReiniciaElBackoff() async throws {
        let inestable = FakeConnector([.error(ActionError.notConnected), .error(ActionError.notConnected)])
        let pool = pool(inestable)

        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        reloj.avanzar(.seconds(1))
        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        reloj.avanzar(.seconds(2))
        _ = try await pool.run("a", stdin: nil, on: servidor)
        inestable.sesiones[0].caer()
        inestable.encolar(.error(ActionError.notConnected))

        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        reloj.avanzar(.seconds(1))
        _ = try await pool.run("a", stdin: nil, on: servidor)

        #expect(inestable.intentos == 5)
    }

    @Test func losErroresDeConfiguracionNoEntranEnBackoff() async throws {
        let agente = ActionError.unsupported("agente")
        let sinSoporte = FakeConnector([.error(agente), .error(agente)])
        let pool = pool(sinSoporte)

        await #expect(throws: agente) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: agente) { try await pool.run("a", stdin: nil, on: servidor) }

        #expect(sinSoporte.intentos == 2)
    }

    @Test func propagaLosErroresTipadosDeLaConexion() async throws {
        let rechazo = ActionError.permissionDenied("rechazada")
        let cambio = HostKeyMismatchError(host: "203.0.113.10", port: 22, expected: "SHA256:a", actual: "SHA256:b")
        let conector = FakeConnector([.error(rechazo), .error(cambio), .error(FallaDeTransporte())])
        let pool = pool(conector)

        await #expect(throws: rechazo) { try await pool.run("a", stdin: nil, on: servidor) }
        reloj.avanzar(.seconds(1))
        await #expect(throws: cambio) { try await pool.run("a", stdin: nil, on: servidor) }
        reloj.avanzar(.seconds(2))
        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
    }

    @Test func registraCadaIntentoDeConexionYSuResultado() async throws {
        let journal = ConnectionJournal(fileURL: nil)
        let inalcanzable = ActionError.unreachable("No se llegó al puerto 22.")
        let conector = FakeConnector([.error(inalcanzable)])
        let reloj = self.reloj
        let pool = SSHConnectionPool(connect: { try await conector.connect($0) }, now: { reloj.now() }, journal: journal)

        await #expect(throws: inalcanzable) { try await pool.run("a", stdin: nil, on: servidor) }
        await #expect(throws: inalcanzable) { try await pool.run("a", stdin: nil, on: servidor) }
        reloj.avanzar(.seconds(1))
        _ = try await pool.run("a", stdin: nil, on: servidor)
        _ = try await pool.run("b", stdin: nil, on: servidor)
        await pool.disconnect(servidor.id)

        #expect(await journal.events(for: servidor.id).map(\.kind) == [
            .connecting, .failed("No se llegó al puerto 22."),
            .connecting, .connected,
            .closed("Desconexión pedida"),
        ])
    }

    @Test func disconnectCierraLaSesionYLimpiaElBackoff() async throws {
        let pool = pool()
        _ = try await pool.run("a", stdin: nil, on: servidor)

        await pool.disconnect(servidor.id)
        #expect(conector.sesiones[0].cerrada)

        conector.encolar(.error(ActionError.notConnected))
        await #expect(throws: ActionError.notConnected) { try await pool.run("a", stdin: nil, on: servidor) }
        await pool.disconnect(servidor.id)
        _ = try await pool.run("a", stdin: nil, on: servidor)

        #expect(conector.intentos == 3)
    }

    @Test func elCollectorViajaPorStdinConLosServiciosDelServidor() async throws {
        var servidor = servidor
        servidor.monitoredServices = ["docker", "nginx"]

        _ = try await pool().runCollector([.core, .processes], on: servidor)

        let comando = try #require(conector.sesiones.first?.comandos.first)
        #expect(comando.0 == "env 'OJITO_SECTIONS=core,processes' sh -s -- 'docker' 'nginx'")
        #expect(comando.1 == (try CollectorInvocation.script()))
    }

    @Test(arguments: [(1, 1), (2, 2), (3, 4), (4, 8), (5, 16), (6, 30), (12, 30), (80, 30)])
    func esperaEntreReintentos(fallos: Int, segundos: Int) {
        #expect(ConnectionBackoff.delay(afterFailures: fallos) == .seconds(segundos))
    }
}
