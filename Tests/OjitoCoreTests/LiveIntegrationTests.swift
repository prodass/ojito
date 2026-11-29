import Foundation
import Testing
@testable import OjitoCore

@Suite("Live contra SSH real", .enabled(if: ProcessInfo.processInfo.environment["OJITO_IT_HOST"] != nil), .serialized)
struct LiveIntegrationTests {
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
        knownHosts = FileManager.default.temporaryDirectory.appending(path: "ojito-it-live-\(UUID().uuidString).json")
        pool = SSHConnectionPool(credentials: InMemoryCredentialStore(), knownHosts: KnownHostsStore(fileURL: knownHosts))
    }

    @Test func dosPollsDanCPUYForgetLimpiaLosDeltas() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let fuente = SSHMetricsSource(pool: pool)

        let primero = try await fuente.fetch(servidor, sections: Set(MetricSection.allCases), userInitiated: false)
        try await Task.sleep(for: .seconds(1))
        let segundo = try await fuente.fetch(servidor, sections: [.core], userInitiated: false)
        await fuente.forget(servidor.id)
        let tercero = try await fuente.fetch(servidor, sections: [.core], userInitiated: false)

        #expect(primero.cpuPercent == nil)
        #expect(primero.memory.totalBytes > 0)
        #expect(segundo.cpuPercent != nil)
        #expect(segundo.network != nil)
        #expect(tercero.cpuPercent == nil)
        await fuente.forget(servidor.id)
    }

    @Test func testConnectionDevuelveElSistema() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let acciones = SSHActions(pool: pool, credentials: InMemoryCredentialStore())

        let nombre = try await acciones.testConnection(servidor)

        #expect(!nombre.isEmpty)
        #expect(nombre != SSHActions.unknownOSName)
        await pool.disconnect(servidor.id)
    }

    @Test func losLogsDeUnContenedorInexistenteFallanSinEjecutarElNombre() async throws {
        defer { try? FileManager.default.removeItem(at: knownHosts) }
        let acciones = SSHActions(pool: pool, credentials: InMemoryCredentialStore())
        let marca = "/tmp/ojito-it-\(UUID().uuidString)"

        await #expect(throws: ActionError.self) {
            _ = try await acciones.containerLogs("x'; touch \(marca); '", lines: 5, on: servidor)
        }
        let existe = try await pool.run("test -e \(ShellQuote.quote(marca))", on: servidor)

        #expect(existe.exitCode != 0)
        await pool.disconnect(servidor.id)
    }
}
