import Foundation
import Synchronization
import Testing
@testable import OjitoCore

@Suite("Terminal real", .enabled(if: ProcessInfo.processInfo.environment["OJITO_IT_HOST"] != nil), .serialized)
struct TransportTerminalIntegrationTests {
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
            auth: .privateKeyFile(path: entorno["OJITO_IT_KEY"] ?? "")
        )
        knownHosts = FileManager.default.temporaryDirectory.appending(path: "ojito-it-\(UUID().uuidString).json")
        pool = SSHConnectionPool(credentials: InMemoryCredentialStore(), knownHosts: KnownHostsStore(fileURL: knownHosts))
    }

    @Test func ejecutaEnElPTYYRespetaElRedimensionado() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let terminal = try await pool.openTerminal(on: servidor, size: TerminalSize(cols: 90, rows: 20))
        let lector = Lector(terminal.output)

        terminal.send(Array("echo ojito-$((40+2))\r".utf8))
        #expect(await lector.espera("ojito-42"))
        terminal.resize(TerminalSize(cols: 132, rows: 41))
        terminal.send(Array("stty size\r".utf8))
        #expect(await lector.espera("41 132"))

        terminal.close()
        #expect(await lector.terminaLaSalida())
        await pool.disconnect(servidor.id)
    }

    @Test func salirDelShellTerminaLaSalidaYLaConexionSigueViva() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let terminal = try await pool.openTerminal(on: servidor, size: .standard)
        let lector = Lector(terminal.output)

        terminal.send(Array("exit 3\r".utf8))

        #expect(await lector.terminaLaSalida())
        let despues = try await pool.run("echo vuelve", on: servidor)
        #expect(despues.stdout == "vuelve\n")
        terminal.close()
        await pool.disconnect(servidor.id)
    }

    @Test func desconectarElServidorTerminaLaSesion() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let terminal = try await pool.openTerminal(on: servidor, size: .standard)
        let lector = Lector(terminal.output)

        await pool.disconnect(servidor.id)

        #expect(await lector.terminaLaSalida())
        terminal.close()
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
