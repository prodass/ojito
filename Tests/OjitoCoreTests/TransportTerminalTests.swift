import Testing
@testable import OjitoCore

@Suite("Terminal interactiva")
struct TransportTerminalTests {
    private func pool(_ conector: FakeConnector) -> SSHConnectionPool {
        let reloj = FakeClock()
        return SSHConnectionPool(connect: { try await conector.connect($0) }, now: { reloj.now() })
    }

    private func leer(_ salida: AsyncStream<[UInt8]>) async -> String {
        var texto = ""
        for await bloque in salida { texto += String(decoding: bloque, as: UTF8.self) }
        return texto
    }

    @Test func abreElPTYSobreLaConexionDelPoolSinNuevoLogin() async throws {
        let pty = FakePTY()
        let conector = FakeConnector([.sesion(FakeSession(pty: pty))])
        let pool = pool(conector)
        let servidor = ServerConfig.prueba()
        _ = try await pool.run("uptime", on: servidor)

        let terminal = try await pool.openTerminal(on: servidor, size: TerminalSize(cols: 120, rows: 40))

        #expect(conector.intentos == 1)
        #expect(pty.tamanoInicial == TerminalSize(cols: 120, rows: 40))
        terminal.close()
    }

    @Test func reenviaLaEntradaYElRedimensionadoEnOrden() async throws {
        let pty = FakePTY()
        let pool = pool(FakeConnector([.sesion(FakeSession(pty: pty))]))
        let terminal = try await pool.openTerminal(on: .prueba(), size: .standard)

        terminal.send(Array("ls\r".utf8))
        terminal.resize(TerminalSize(cols: 132, rows: 50))
        terminal.send(Array("exit\r".utf8))

        #expect(await eventualmente { pty.eventos.count == 3 })
        #expect(pty.eventos == [.escribe("ls\r"), .redimensiona(TerminalSize(cols: 132, rows: 50)), .escribe("exit\r")])
        terminal.close()
    }

    @Test func entregaLaSalidaHastaQueElRemotoTermina() async throws {
        let pty = FakePTY()
        let pool = pool(FakeConnector([.sesion(FakeSession(pty: pty))]))
        let terminal = try await pool.openTerminal(on: .prueba(), size: .standard)

        pty.emitir("hola ")
        pty.emitir("mundo")
        pty.terminarRemoto()

        #expect(await leer(terminal.output) == "hola mundo")
        terminal.close()
    }

    @Test func cerrarLaSesionCierraElCanalYTerminaLaSalida() async throws {
        let pty = FakePTY()
        let sesion = FakeSession(pty: pty)
        let pool = pool(FakeConnector([.sesion(sesion)]))
        let terminal = try await pool.openTerminal(on: .prueba(), size: .standard)

        terminal.send(Array("pendiente".utf8))
        terminal.close()

        #expect(await eventualmente { pty.cerrado })
        #expect(pty.eventos == [.escribe("pendiente")])
        #expect(await leer(terminal.output) == "")
        #expect(!sesion.cerrada)
    }

    @Test func soltarLaSesionCierraElCanal() async throws {
        let pty = FakePTY()
        let pool = pool(FakeConnector([.sesion(FakeSession(pty: pty))]))
        var terminal: TerminalSession? = try await pool.openTerminal(on: .prueba(), size: .standard)
        #expect(terminal != nil)

        terminal = nil

        #expect(await eventualmente { pty.cerrado })
    }

    @Test func unCanalQueLlegaDespuesDelTimeoutSeCierra() async throws {
        let compuerta = Compuerta()
        let pty = FakePTY()
        let pool = pool(FakeConnector([.sesion(FakeSession(pty: pty, compuertaPTY: compuerta))]))

        await #expect(throws: ActionError.timeout) {
            try await pool.openTerminal(on: .prueba(), size: .standard, timeout: .milliseconds(20))
        }
        compuerta.abrir()

        #expect(await eventualmente { pty.cerrado })
    }

    @Test func unCanalQueLlegaDespuesDeCancelarSeCierra() async throws {
        let compuerta = Compuerta()
        let pty = FakePTY()
        let pool = pool(FakeConnector([.sesion(FakeSession(pty: pty, compuertaPTY: compuerta))]))

        let apertura = Task { try await pool.openTerminal(on: .prueba(), size: .standard) }
        try await Task.sleep(for: .milliseconds(20))
        apertura.cancel()
        await #expect(throws: CancellationError.self) { try await apertura.value }
        compuerta.abrir()

        #expect(await eventualmente { pty.cerrado })
    }

    @Test func sinConexionFallaComoNoConectado() async throws {
        let pool = pool(FakeConnector([.error(FallaDeTransporte())]))

        await #expect(throws: ActionError.notConnected) {
            try await pool.openTerminal(on: .prueba(), size: .standard)
        }
    }
}
