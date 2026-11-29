import Testing
@testable import OjitoCore

@Suite("Apertura de sesiones")
struct TransportSessionOpeningTests {
    @Test func unaSesionQueLlegaDespuesDelTimeoutSeCierra() async throws {
        let compuerta = Compuerta()
        let tardia = FakeSession()

        await #expect(throws: ActionError.timeout) {
            try await openSession(timeout: .milliseconds(20)) {
                await compuerta.esperar()
                return tardia
            }
        }
        compuerta.abrir()

        #expect(await eventualmente { tardia.cerrada })
    }

    @Test func unaSesionQueLlegaDespuesDeCancelarSeCierra() async throws {
        let compuerta = Compuerta()
        let tardia = FakeSession()

        let apertura = Task {
            try await openSession(timeout: .seconds(30)) {
                await compuerta.esperar()
                return tardia
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        apertura.cancel()
        await #expect(throws: CancellationError.self) { try await apertura.value }
        compuerta.abrir()

        #expect(await eventualmente { tardia.cerrada })
    }

    @Test func unaSesionATiempoQuedaAbierta() async throws {
        let sesion = FakeSession()

        let abierta = try await openSession(timeout: .seconds(5)) { sesion }

        #expect(abierta === sesion)
        try await Task.sleep(for: .milliseconds(20))
        #expect(!sesion.cerrada)
    }
}
