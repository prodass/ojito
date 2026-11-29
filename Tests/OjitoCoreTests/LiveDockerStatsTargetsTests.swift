import Foundation
import Testing
@testable import OjitoCore

@Suite("SSHMetricsSource: docker stats solo de los contenedores pedidos")
struct LiveDockerStatsTargetsTests {
    let servidor = ServerConfig.prueba()
    let colector = "sh -s -- 'full' 'docker' 'ssh' 'fail2ban' 'ufw'"

    func fuente(_ sesion: SesionGuionada) -> SSHMetricsSource {
        SSHMetricsSource(pool: ConectorGuionado([.sesion(sesion)]).pool())
    }

    @Test func sinContenedoresPedidosNoPideStats() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])

        _ = try await fuente(sesion).fetch(servidor, mode: .full)

        #expect(sesion.comandos == [colector])
    }

    @Test func pideStatsSoloDeLosContenedoresVisiblesOrdenados() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let fuente = fuente(sesion)

        await fuente.setStatsTargets(["d833c5579643", "1669f6f1b341"], for: servidor.id)
        _ = try await fuente.fetch(servidor, mode: .full)

        #expect(sesion.comandos == ["OJITO_STATS='1669f6f1b341 d833c5579643' \(colector)"])
    }

    @Test func elModoLigeroNuncaPideStats() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let fuente = fuente(sesion)

        await fuente.setStatsTargets(["d833c5579643"], for: servidor.id)
        _ = try await fuente.fetch(servidor, mode: .light)

        #expect(sesion.comandos == ["sh -s -- 'light' 'docker' 'ssh' 'fail2ban' 'ufw'"])
    }

    @Test func descartaIDsQueNoSonHexadecimales() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let fuente = fuente(sesion)

        await fuente.setStatsTargets(["abc'; rm -rf /", "ABCDEF123456", "a1b2", "c4e921837173"], for: servidor.id)
        _ = try await fuente.fetch(servidor, mode: .full)

        #expect(sesion.comandos == ["OJITO_STATS='c4e921837173' \(colector)"])
    }

    @Test func losPedidosSonPorServidorYOlvidarLosBorra() async throws {
        let sesion = SesionGuionada(salidas: [try LiveFixture.texto("debian12-light")])
        let fuente = SSHMetricsSource(pool: ConectorGuionado([.sesion(sesion)]).pool())

        await fuente.setStatsTargets(["c4e921837173"], for: UUID())
        await fuente.setStatsTargets(["d833c5579643"], for: servidor.id)
        await fuente.forget(servidor.id)
        _ = try await fuente.fetch(servidor, mode: .full)

        #expect(sesion.comandos == [colector])
    }
}
