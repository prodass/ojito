import Testing
@testable import OjitoCore

@Suite("Terminal interactiva")
struct TransportTerminalTests {
    private func marcador(_ conector: FakeConnector, timeout: Duration = .seconds(10)) -> TerminalDialer {
        TerminalDialer(connect: { try await conector.connect($0) }, timeout: timeout)
    }

    private func leer(_ salida: AsyncStream<[UInt8]>) async -> String {
        var texto = ""
        for await bloque in salida { texto += String(decoding: bloque, as: UTF8.self) }
        return texto
    }

    @Test func abreUnaConexionPropiaDistintaDeLaDelPool() async throws {
        let delPool = FakeSession()
        let pty = FakePTY()
        let propia = FakeSession(pty: pty)
        let conector = FakeConnector([.sesion(delPool), .sesion(propia)])
        let pool = SSHConnectionPool(connect: { try await conector.connect($0) }, now: { .now })
        let servidor = ServerConfig.prueba()
        _ = try await pool.run("uptime", on: servidor)

        let terminal = try await marcador(conector).open(on: servidor, size: TerminalSize(cols: 120, rows: 40))

        #expect(conector.intentos == 2)
        #expect(delPool.pedidosDePTY == 0)
        #expect(propia.pedidosDePTY == 1)
        #expect(pty.tamanoInicial == TerminalSize(cols: 120, rows: 40))
        terminal.close()
    }

    @Test func reenviaLaEntradaYElRedimensionadoEnOrden() async throws {
        let pty = FakePTY()
        let terminal = try await marcador(FakeConnector([.sesion(FakeSession(pty: pty))])).open(on: .prueba(), size: .standard)

        terminal.send(Array("ls\r".utf8))
        terminal.resize(TerminalSize(cols: 132, rows: 50))
        terminal.send(Array("exit\r".utf8))

        #expect(await eventualmente { pty.eventos.count == 3 })
        #expect(pty.eventos == [.escribe("ls\r"), .redimensiona(TerminalSize(cols: 132, rows: 50)), .escribe("exit\r")])
        terminal.close()
    }

    @Test func entregaLaSalidaHastaQueElRemotoTermina() async throws {
        let pty = FakePTY()
        let terminal = try await marcador(FakeConnector([.sesion(FakeSession(pty: pty))])).open(on: .prueba(), size: .standard)

        pty.emitir("hola ")
        pty.emitir("mundo")
        pty.terminarRemoto()

        #expect(await leer(terminal.output) == "hola mundo")
        terminal.close()
    }

    @Test func cerrarLaSesionCierraElCanalYLaConexion() async throws {
        let pty = FakePTY()
        let conexion = FakeSession(pty: pty)
        let terminal = try await marcador(FakeConnector([.sesion(conexion)])).open(on: .prueba(), size: .standard)

        terminal.send(Array("pendiente".utf8))
        terminal.close()

        #expect(await eventualmente { pty.cerrado && conexion.cerrada })
        #expect(pty.eventos == [.escribe("pendiente")])
        #expect(await leer(terminal.output) == "")
    }

    @Test func laConexionSigueAbiertaMientrasLaSesionViva() async throws {
        let conexion = FakeSession()
        let terminal = try await marcador(FakeConnector([.sesion(conexion)])).open(on: .prueba(), size: .standard)

        try await Task.sleep(for: .milliseconds(30))

        #expect(!conexion.cerrada)
        terminal.close()
    }

    @Test func soltarLaSesionCierraElCanalYLaConexion() async throws {
        let pty = FakePTY()
        let conexion = FakeSession(pty: pty)
        var terminal: TerminalSession? = try await marcador(FakeConnector([.sesion(conexion)])).open(on: .prueba(), size: .standard)
        #expect(terminal != nil)

        terminal = nil

        #expect(await eventualmente { pty.cerrado && conexion.cerrada })
    }

    @Test func siElPedidoDePTYFallaCierraLaConexion() async throws {
        let conexion = FakeSession(fallaDelPTY: FallaDeTransporte())

        await #expect(throws: ActionError.notConnected) {
            try await marcador(FakeConnector([.sesion(conexion)])).open(on: .prueba(), size: .standard)
        }

        #expect(conexion.cerrada)
    }

    @Test func unPTYRechazadoConMotivoConservaElError() async throws {
        let conexion = FakeSession(fallaDelPTY: ActionError.unsupported("sin PTY"))

        await #expect(throws: ActionError.unsupported("sin PTY")) {
            try await marcador(FakeConnector([.sesion(conexion)])).open(on: .prueba(), size: .standard)
        }

        #expect(conexion.cerrada)
    }

    @Test func unCanalQueLlegaDespuesDelTimeoutSeCierraConSuConexion() async throws {
        let compuerta = Compuerta()
        let pty = FakePTY()
        let conexion = FakeSession(pty: pty, compuertaPTY: compuerta)
        let marcador = marcador(FakeConnector([.sesion(conexion)]), timeout: .milliseconds(20))

        await #expect(throws: ActionError.timeout) {
            try await marcador.open(on: .prueba(), size: .standard)
        }
        #expect(conexion.cerrada)
        compuerta.abrir()

        #expect(await eventualmente { pty.cerrado })
    }

    @Test func unCanalQueLlegaDespuesDeCancelarSeCierraConSuConexion() async throws {
        let compuerta = Compuerta()
        let pty = FakePTY()
        let conexion = FakeSession(pty: pty, compuertaPTY: compuerta)
        let marcador = marcador(FakeConnector([.sesion(conexion)]))

        let apertura = Task { try await marcador.open(on: .prueba(), size: .standard) }
        #expect(await eventualmente { conexion.pedidosDePTY == 1 })
        apertura.cancel()
        await #expect(throws: CancellationError.self) { try await apertura.value }
        compuerta.abrir()

        #expect(await eventualmente { pty.cerrado && conexion.cerrada })
    }

    @Test func respetaUnaLlaveDeHostCambiada() async throws {
        let cambio = HostKeyMismatchError(host: "203.0.113.10", port: 22, expected: "SHA256:viejo", actual: "SHA256:nuevo")
        let conector = FakeConnector([.error(cambio)])

        await #expect(throws: cambio) {
            try await marcador(conector).open(on: .prueba(), size: .standard)
        }
        #expect(conector.intentos == 1)
    }

    @Test func unRechazoDeCredencialesConservaElMotivo() async throws {
        let conector = FakeConnector([.error(ActionError.permissionDenied("llave rechazada"))])

        await #expect(throws: ActionError.permissionDenied("llave rechazada")) {
            try await marcador(conector).open(on: .prueba(), size: .standard)
        }
    }

    @Test func sinConexionFallaComoNoConectado() async throws {
        await #expect(throws: ActionError.notConnected) {
            try await marcador(FakeConnector([.error(FallaDeTransporte())])).open(on: .prueba(), size: .standard)
        }
    }

    @Test func cadaAperturaUsaUnaConexionNueva() async throws {
        let conector = FakeConnector()
        let marcador = marcador(conector)

        let primera = try await marcador.open(on: .prueba(), size: .standard)
        let segunda = try await marcador.open(on: .prueba(), size: .standard)

        #expect(conector.intentos == 2)
        primera.close()
        segunda.close()
        #expect(await eventualmente { conector.sesiones.allSatisfy(\.cerrada) })
    }
}
