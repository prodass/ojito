import Foundation
import Synchronization
import Testing
@testable import OjitoCore

@Suite("Terminal real", .enabled(if: ProcessInfo.processInfo.environment["OJITO_IT_HOST"] != nil), .serialized)
struct TransportTerminalIntegrationTests {
    let servidor: ServerConfig
    let pool: SSHConnectionPool
    let marcador: TerminalDialer
    let knownHosts: URL

    init() {
        let entorno = ProcessInfo.processInfo.environment
        servidor = ServerConfig(
            name: "integración",
            host: entorno["OJITO_IT_HOST"] ?? "",
            port: entorno["OJITO_IT_PORT"].flatMap(Int.init) ?? 22,
            username: entorno["OJITO_IT_USER"] ?? "root",
            auth: .privateKeyFile(path: entorno["OJITO_IT_KEY"] ?? "")
        )
        knownHosts = FileManager.default.temporaryDirectory.appending(path: "ojito-it-\(UUID().uuidString).json")
        let llaves = KnownHostsStore(fileURL: knownHosts)
        pool = SSHConnectionPool(credentials: InMemoryCredentialStore(), knownHosts: llaves)
        marcador = TerminalDialer(credentials: InMemoryCredentialStore(), knownHosts: llaves)
    }

    @Test func ejecutaEnElPTYYRespetaElRedimensionado() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let terminal = try await marcador.open(on: servidor, size: TerminalSize(cols: 90, rows: 20))
        let lector = Lector(terminal.output)

        terminal.send(Array("echo ojito-$((40+2))\r".utf8))
        #expect(await lector.espera("ojito-42"))
        terminal.resize(TerminalSize(cols: 132, rows: 41))
        terminal.send(Array("stty size\r".utf8))
        #expect(await lector.espera("41 132"))

        terminal.close()
        #expect(await lector.terminaLaSalida())
    }

    @Test func salirDelShellTerminaLaSalidaYElPoolSigueVivo() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        _ = try await pool.run("true", on: servidor)
        let terminal = try await marcador.open(on: servidor, size: .standard)
        let lector = Lector(terminal.output)

        terminal.send(Array("exit 3\r".utf8))

        #expect(await lector.terminaLaSalida())
        terminal.close()
        let despues = try await pool.run("echo vuelve", on: servidor)
        #expect(despues.stdout == "vuelve\n")
        await pool.disconnect(servidor.id)
    }

    @Test func desconectarElPoolNoCortaLaTerminal() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        _ = try await pool.run("true", on: servidor)
        let terminal = try await marcador.open(on: servidor, size: .standard)
        let lector = Lector(terminal.output)

        await pool.disconnect(servidor.id)
        terminal.send(Array("echo sigue-$((1+1))\r".utf8))

        #expect(await lector.espera("sigue-2"))
        terminal.close()
        #expect(await lector.terminaLaSalida())
    }
}

private final class Lector: Sendable {
    private struct Estado {
        var texto = ""
        var terminada = false
    }

    private let estado = Mutex(Estado())

    init(_ salida: AsyncStream<[UInt8]>) {
        Task { [self] in
            for await bloque in salida {
                self.estado.withLock { $0.texto += String(decoding: bloque, as: UTF8.self) }
            }
            self.estado.withLock { $0.terminada = true }
        }
    }

    func espera(_ buscado: String) async -> Bool {
        await hasta { $0.texto.contains(buscado) }
    }

    func terminaLaSalida() async -> Bool {
        await hasta { $0.terminada }
    }

    private func hasta(_ listo: (Estado) -> Bool) async -> Bool {
        for _ in 0..<200 {
            if estado.withLock({ listo($0) }) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return estado.withLock { listo($0) }
    }
}
