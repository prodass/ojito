import Foundation
import Testing
@testable import OjitoCore

@Suite("AlertEngine")
struct AlertEngineTests {
    let id = UUID()
    let otherID = UUID()
    let t0 = Date(timeIntervalSince1970: 1_000)
    var server: AlertServer { AlertServer(id: id, name: "db-01") }

    @Test func subidaDeUnMotivo() {
        var engine = AlertEngine()
        let events = engine.ingest(serverID: id, name: "db-01", status: .attention([.diskHigh(mountPoint: "/", percent: 91)]), at: t0)
        #expect(events == [.raised(server, .diskHigh(mountPoint: "/", percent: 91))])
        #expect(engine.activeAlerts.count == 1)
    }

    @Test func noRepiteMientrasElMotivoPersisteAunqueCambieElPorcentaje() {
        var engine = AlertEngine()
        _ = engine.ingest(serverID: id, name: "db-01", status: .attention([.diskHigh(mountPoint: "/", percent: 91)]), at: t0)
        let events = engine.ingest(serverID: id, name: "db-01", status: .attention([.diskHigh(mountPoint: "/", percent: 93)]), at: t0.addingTimeInterval(10))
        #expect(events.isEmpty)
        #expect(engine.activeAlerts.map(\.kind) == [.attention(.diskHigh(mountPoint: "/", percent: 93))])
        #expect(engine.activeAlerts.first?.since == t0)
    }

    @Test func distintoPuntoDeMontajeEsOtroMotivo() {
        var engine = AlertEngine()
        _ = engine.ingest(serverID: id, name: "db-01", status: .attention([.diskHigh(mountPoint: "/", percent: 91)]), at: t0)
        let events = engine.ingest(serverID: id, name: "db-01", status: .attention([
            .diskHigh(mountPoint: "/", percent: 91), .diskHigh(mountPoint: "/data", percent: 95),
        ]), at: t0)
        #expect(events == [.raised(server, .diskHigh(mountPoint: "/data", percent: 95))])
    }

    @Test func resolucionAlVolverAOnline() {
        var engine = AlertEngine()
        _ = engine.ingest(serverID: id, name: "db-01", status: .attention([.memoryHigh(88)]), at: t0)
        let events = engine.ingest(serverID: id, name: "db-01", status: .online, at: t0.addingTimeInterval(60))
        #expect(events == [.resolved(server, .memoryHigh(88))])
        #expect(engine.activeAlerts.isEmpty)
    }

    @Test func caidaYRecuperacion() {
        var engine = AlertEngine()
        _ = engine.ingest(serverID: id, name: "db-01", status: .online, at: t0)
        let down = engine.ingest(serverID: id, name: "db-01", status: .down(since: t0), at: t0.addingTimeInterval(30))
        #expect(down == [.serverDown(server)])
        #expect(engine.activeAlerts.map(\.kind) == [.down])
        #expect(engine.activeAlerts.first?.since == t0)

        let again = engine.ingest(serverID: id, name: "db-01", status: .down(since: t0), at: t0.addingTimeInterval(60))
        #expect(again.isEmpty)

        let up = engine.ingest(serverID: id, name: "db-01", status: .online, at: t0.addingTimeInterval(90))
        #expect(up == [.serverRecovered(server)])
        #expect(engine.activeAlerts.isEmpty)
    }

    @Test func caidaSinEstadoPrevioAvisa() {
        var engine = AlertEngine()
        let events = engine.ingest(serverID: id, name: "staging-01", status: .down(since: t0), at: t0)
        #expect(events == [.serverDown(AlertServer(id: id, name: "staging-01"))])
    }

    @Test func motivosPreviosNoSeRepitenTrasUnaCaida() {
        var engine = AlertEngine()
        let disk = AttentionReason.diskHigh(mountPoint: "/", percent: 91)
        _ = engine.ingest(serverID: id, name: "db-01", status: .attention([disk]), at: t0)
        _ = engine.ingest(serverID: id, name: "db-01", status: .down(since: t0), at: t0)
        #expect(engine.activeAlerts.map(\.kind) == [.down])
        let up = engine.ingest(serverID: id, name: "db-01", status: .attention([disk]), at: t0)
        #expect(up == [.serverRecovered(server)])
        #expect(engine.activeAlerts.map(\.kind) == [.attention(disk)])
    }

    @Test func variosMotivosSimultaneos() {
        var engine = AlertEngine()
        let raised = engine.ingest(serverID: id, name: "db-01", status: .attention([
            .cpuHigh(95), .serviceFailed("nginx"), .containerUnhealthy(name: "worker", state: .restarting),
        ]), at: t0)
        #expect(raised.count == 3)

        let changed = engine.ingest(serverID: id, name: "db-01", status: .attention([
            .cpuHigh(97), .containerUnhealthy(name: "worker", state: .dead), .memoryHigh(90),
        ]), at: t0)
        #expect(changed == [.raised(server, .memoryHigh(90)), .resolved(server, .serviceFailed("nginx"))])
        #expect(engine.activeAlerts.count == 3)
    }

    @Test func desconocidoNoCambiaNada() {
        var engine = AlertEngine()
        _ = engine.ingest(serverID: id, name: "db-01", status: .attention([.memoryHigh(88)]), at: t0)
        #expect(engine.ingest(serverID: id, name: "db-01", status: .unknown, at: t0).isEmpty)
        #expect(engine.activeAlerts.count == 1)
    }

    @Test func alertasActivasPrimeroCaidosYDespuesEnOrdenDeLlegada() {
        var engine = AlertEngine()
        _ = engine.ingest(serverID: id, name: "db-01", status: .attention([.memoryHigh(88)]), at: t0)
        _ = engine.ingest(serverID: otherID, name: "staging-01", status: .down(since: t0), at: t0)
        #expect(engine.activeAlerts.map(\.server.name) == ["staging-01", "db-01"])
    }

    @Test func textosEnEspanol() {
        let s = AlertServer(id: id, name: "staging-01")
        #expect(AlertEvent.serverDown(s).body == "No responde")
        #expect(AlertEvent.serverRecovered(s).body == "Se recuperó")
        #expect(AlertEvent.raised(s, .diskHigh(mountPoint: "/", percent: 91.4)).body == "Disco al 91% en /")
        #expect(AlertEvent.raised(s, .cpuHigh(95)).body == "CPU al 95%")
        #expect(AlertEvent.raised(s, .memoryHigh(88)).body == "RAM al 88%")
        #expect(AlertEvent.raised(s, .serviceFailed("nginx")).body == "Falló el servicio nginx")
        #expect(AlertEvent.raised(s, .containerUnhealthy(name: "worker", state: .restarting)).body == "El contenedor worker se está reiniciando")
        #expect(AlertEvent.resolved(s, .diskHigh(mountPoint: "/", percent: 91)).body == "Se normalizó: disco al 91% en /")
        #expect(AlertEvent.resolved(s, .cpuHigh(95)).body == "Se normalizó: CPU al 95%")
        #expect(AlertEvent.raised(s, .containerRestartLoop(name: "web", restarts: 4)).body
                == "El contenedor web se reinició 4 veces en 5 min")
        #expect(AlertEvent.serverDown(s).title == "staging-01")
    }
}
