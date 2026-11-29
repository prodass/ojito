import Foundation
import Testing
@testable import OjitoCore

@Suite("SSHMetricsSource")
struct LiveSSHMetricsSourceTests {
    let servidor = ServerConfig.prueba()
    let reloj = RelojFalso()

    func avanzada(_ salida: String) -> String {
        salida
            .replacingOccurrences(of: "cpu  1968 0 740 54931 377 0 137 0 0 0", with: "cpu  2168 0 790 55681 377 0 137 0 0 0")
            .replacingOccurrences(of: "  eth0:    1172      12", with: "  eth0:   11172      12")
            .replacingOccurrences(of: "     126       3", with: "    5126       3")
            .replacingOccurrences(of: "117.26 549.32", with: "127.26 559.32")
    }

    func fuente(_ conector: ConectorGuionado) -> SSHMetricsSource {
        SSHMetricsSource(pool: conector.pool(), now: { reloj.ahora() })
    }

    @Test func elPrimerPollArmaElSnapshotDelFixtureSinCPUNiRed() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let fuente = fuente(ConectorGuionado([.sesion(sesion)]))

        let snapshot = try await fuente.fetch(servidor)

        #expect(snapshot == MetricsSnapshot(
            serverID: servidor.id,
            timestamp: reloj.ahora(),
            cpuPercent: nil,
            load: LoadAverage(one: 0.66, five: 0.30, fifteen: 0.10),
            memory: MemoryUsage(usedBytes: (5_294_280 - 4_574_024) * 1024, totalBytes: 5_294_280 * 1024),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 1_048_572 * 1024),
            disks: [DiskUsage(mountPoint: "/etc/hosts", usedBytes: 46_252_359_680, totalBytes: 142_599_462_912, availableBytes: 89_028_935_680)],
            network: nil,
            uptime: 117.26,
            osName: "Debian GNU/Linux 12 (bookworm)",
            containers: nil,
            services: [ServiceInfo(name: "docker", state: .inactive), ServiceInfo(name: "ssh", state: .inactive),
                       ServiceInfo(name: "cron", state: .active)],
            sections: [.core, .disk, .os, .docker, .stats, .services]))
    }

    @Test func mandaElCollectorPorStdinConLasSeccionesYLosServicios() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let fuente = fuente(ConectorGuionado([.sesion(sesion)]))

        _ = try await fuente.fetch(servidor, sections: [.processes, .core], userInitiated: false)

        #expect(sesion.comandos == ["env 'OJITO_SECTIONS=core,processes' sh -s -- 'docker' 'ssh' 'fail2ban' 'ufw'"])
        #expect(sesion.entradas == [try CollectorInvocation.script()])
    }

    @Test func lasSeccionesLentasTienenMasMargen() {
        #expect(SSHMetricsSource.timeout(for: [.core, .docker, .restarts, .services]) == .seconds(5))
        #expect(SSHMetricsSource.timeout(for: [.core, .stats]) == .seconds(15))
        #expect(SSHMetricsSource.timeout(for: [.nginx]) == .seconds(15))
        #expect(SSHMetricsSource.timeout(for: [.processes]) == .seconds(15))
    }

    @Test func elJournalSoloRecibeLosPollsQueFallanSiSonRapidos() async throws {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "ojito-poll-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let archivo = carpeta.appending(path: "connections.log")
        let journal = ConnectionJournal(fileURL: archivo)
        let sesion = SesionGuionada([resultado(try LiveFixture.texto("debian12-light")), resultado("===STAT===\n", stderr: "sh: falló", codigo: 2)])
        let fuente = SSHMetricsSource(pool: ConectorGuionado([.sesion(sesion)]).pool(), journal: journal, now: { reloj.ahora() })

        _ = try await fuente.fetch(servidor, sections: [.core, .docker], userInitiated: false)
        #expect(!FileManager.default.fileExists(atPath: archivo.path(percentEncoded: false)))
        await #expect(throws: ActionError.self) { try await fuente.fetch(servidor, sections: [.core], userInitiated: false) }

        let lineas = try String(contentsOf: archivo, encoding: .utf8).split(separator: "\n")
        #expect(lineas.count == 1)
        #expect(lineas.first?.contains(" Poll core falló en ") == true)
        #expect(lineas.first?.hasSuffix(" ms: El collector terminó con código 2.") == true)
        #expect(await journal.events(for: servidor.id).isEmpty)
    }

    @Test func conBackoffActivoSoloElPedidoDelUsuarioReintentaLaConexion() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let conector = ConectorGuionado([.error(FallaDeTransporte()), .sesion(sesion)])
        let fuente = fuente(conector)
        await #expect(throws: ActionError.notConnected) { try await fuente.fetch(servidor) }
        #expect(conector.intentos == 1)

        await #expect(throws: ActionError.notConnected) { try await fuente.fetch(servidor) }
        #expect(conector.intentos == 1)

        _ = try await fuente.fetch(servidor, sections: CollectorInvocation.defaultSections, userInitiated: true)
        #expect(conector.intentos == 2)
    }

    @Test func elSegundoPollCalculaCPUYRedPorDelta() async throws {
        let primera = try LiveFixture.texto("debian12-light")
        let sesion = SesionGuionada(salidas: [primera, avanzada(primera)])
        let fuente = fuente(ConectorGuionado([.sesion(sesion)]))

        _ = try await fuente.fetch(servidor)
        reloj.avanzar(10)
        let segundo = try await fuente.fetch(servidor)

        #expect(segundo.cpuPercent == 25)
        #expect(segundo.network == NetworkRate(rxBytesPerSecond: 1000, txBytesPerSecond: 500))
        #expect(segundo.timestamp == reloj.ahora())
    }

    @Test func forgetCierraLaConexionYLimpiaLosDeltas() async throws {
        let primera = try LiveFixture.texto("debian12-light")
        let vieja = SesionGuionada(salidas: [primera])
        let nueva = SesionGuionada(salidas: [avanzada(primera)])
        let conector = ConectorGuionado([.sesion(vieja), .sesion(nueva)])
        let fuente = fuente(conector)

        _ = try await fuente.fetch(servidor)
        await fuente.forget(servidor.id)
        reloj.avanzar(10)
        let despues = try await fuente.fetch(servidor)

        #expect(vieja.cerrada)
        #expect(conector.intentos == 2)
        #expect(despues.cpuPercent == nil)
        #expect(despues.network == nil)
    }

    @Test func unaSalidaCortadaConCodigoDeErrorEsUnComandoFallido() async throws {
        let sesion = SesionGuionada([resultado("===STAT===\n", stderr: "sh: falló", codigo: 2)])
        let fuente = fuente(ConectorGuionado([.sesion(sesion)]))

        await #expect(throws: ActionError.commandFailed(exitCode: 2, stderr: "sh: falló")) {
            try await fuente.fetch(servidor)
        }
    }

    @Test func unaSalidaCortadaSinErrorDevuelveElErrorDelParser() async throws {
        let sesion = SesionGuionada(salidas: ["===STAT===\ncpu  1 2 3 4\n"])
        let fuente = fuente(ConectorGuionado([.sesion(sesion)]))

        await #expect(throws: ParseError.truncated) { try await fuente.fetch(servidor) }
    }

    @Test func unCambioDeHostKeySeInformaComoActionError() async throws {
        let cambio = HostKeyMismatchError(host: servidor.host, port: 22, expected: "SHA256:viejo", actual: "SHA256:nuevo")
        let fuente = fuente(ConectorGuionado([.error(cambio)]))

        await #expect(throws: ActionError.hostKeyChanged(host: servidor.host, expected: "SHA256:viejo", actual: "SHA256:nuevo")) {
            try await fuente.fetch(servidor)
        }
    }

    @Test func sinConexionPropagaNotConnected() async throws {
        let fuente = fuente(ConectorGuionado([.error(FallaDeTransporte())]))

        await #expect(throws: ActionError.notConnected) { try await fuente.fetch(servidor) }
    }
}

private extension SSHMetricsSource {
    func fetch(_ server: ServerConfig) async throws -> MetricsSnapshot {
        try await fetch(server, sections: CollectorInvocation.defaultSections, userInitiated: false)
    }
}
