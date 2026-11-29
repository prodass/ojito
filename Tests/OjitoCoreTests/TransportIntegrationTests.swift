import Foundation
import Testing
@testable import OjitoCore

@Suite("SSH real", .enabled(if: ProcessInfo.processInfo.environment["OJITO_IT_HOST"] != nil), .serialized)
struct TransportIntegrationTests {
    let servidor: ServerConfig
    let pool: SSHConnectionPool
    let knownHosts: URL

    init() {
        let entorno = ProcessInfo.processInfo.environment
        servidor = ServerConfig(
            name: "integración",
            host: entorno["OJITO_IT_HOST"] ?? "",
            port: entorno["OJITO_IT_PORT"].flatMap(Int.init) ?? 22,
            username: entorno["OJITO_IT_USER"] ?? "root",
            auth: .privateKeyFile(path: entorno["OJITO_IT_KEY"] ?? ""),
            monitoredServices: ["ssh"]
        )
        knownHosts = FileManager.default.temporaryDirectory.appending(path: "ojito-it-\(UUID().uuidString).json")
        pool = SSHConnectionPool(credentials: InMemoryCredentialStore(), knownHosts: KnownHostsStore(fileURL: knownHosts))
    }

    @Test func ejecutaYDevuelveSalidaYCodigo() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }

        let ok = try await pool.run("echo hola", on: servidor)
        let falla = try await pool.run("echo error >&2; exit 3", on: servidor)

        #expect(ok == CommandResult(stdout: "hola\n", stderr: "", exitCode: 0))
        #expect(falla == CommandResult(stdout: "", stderr: "error\n", exitCode: 3))
        await pool.disconnect(servidor.id)
    }

    @Test func elStdinLlegaCompletoYSeCierra() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let entrada = "línea uno\nlínea dos sin salto final"

        let eco = try await pool.run("cat", stdin: entrada, on: servidor)

        #expect(eco.stdout == entrada)
        #expect(eco.exitCode == 0)
        await pool.disconnect(servidor.id)
    }

    @Test func unComandoQueLeeStdinSinEntradaNoSeCuelga() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }

        let vacio = try await pool.run("cat", on: servidor, timeout: .seconds(2))

        #expect(vacio == CommandResult(stdout: "", stderr: "", exitCode: 0))
        await pool.disconnect(servidor.id)
    }

    @Test func correElCollectorPorStdin() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }

        let salida = try await pool.runCollector(.light, on: servidor)

        #expect(salida.exitCode == 0)
        #expect(salida.stdout.contains("===END==="))
        await pool.disconnect(servidor.id)
    }

    @Test func cortaUnComandoLentoPorTimeout() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }

        await #expect(throws: ActionError.timeout) {
            try await pool.run("sleep 10", on: servidor, timeout: .seconds(1))
        }
        let despues = try await pool.run("echo vuelve", on: servidor)

        #expect(despues.stdout == "vuelve\n")
        await pool.disconnect(servidor.id)
    }

    @Test func rechazaUnaLlaveDeHostDistintaALaGuardada() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let entrada = "[\(servidor.host.lowercased())]:\(servidor.port)"
        try JSONEncoder().encode([entrada: "SHA256:otra"]).write(to: knownHosts)

        await #expect {
            try await pool.run("echo hola", on: servidor)
        } throws: { error in
            (error as? HostKeyMismatchError)?.expected == "SHA256:otra"
        }
    }
}
