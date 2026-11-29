import Foundation
import Testing
@testable import OjitoCore

@Suite("EventLog")
struct HistoryEventLogTests {
    let server = AlertServer(id: UUID(), name: "web-prod-01")
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func container(_ name: String, restarts: Int?, startedAt: Date? = nil, id: String? = nil) -> ContainerInfo {
        ContainerInfo(id: id ?? name, name: name, image: "img", state: .running, restartCount: restarts, startedAt: startedAt)
    }

    @Test func unaAlertaQueSubeQuedaAbiertaDesdeSuInicio() {
        var log = EventLog()
        log.record(.raised(server, .memoryHigh(91)), at: start)

        #expect(log.events.map(\.kind) == [.alert(.memoryHigh(91))])
        #expect(log.events.first?.start == start)
        #expect(log.events.first?.end == nil)
        #expect(log.events.first?.isOpen == true)
    }

    @Test func alResolverseSeCierraConSuDuracion() {
        var log = EventLog()
        log.record(.raised(server, .memoryHigh(91)), at: start)
        log.record(.resolved(server, .memoryHigh(80)), at: start + 720)

        let event = log.events.first
        #expect(log.events.count == 1)
        #expect(event?.end == start + 720)
        #expect(event?.isOpen == false)
        #expect(event?.duration == 720)
    }

    @Test func unaAlertaAbiertaNoSeDuplicaSiVuelveASubir() {
        var log = EventLog()
        log.record(.raised(server, .cpuHigh(93)), at: start)
        log.record(.raised(server, .cpuHigh(95)), at: start + 10)

        #expect(log.events.count == 1)
        #expect(log.events.first?.start == start)
    }

    @Test func despuesDeCerrarseUnaAlertaNuevaAbreOtroEvento() {
        var log = EventLog()
        log.record(.raised(server, .cpuHigh(93)), at: start)
        log.record(.resolved(server, .cpuHigh(70)), at: start + 60)
        log.record(.raised(server, .cpuHigh(94)), at: start + 120)

        #expect(log.events.map(\.isOpen) == [false, true])
        #expect(log.events.map(\.id) == [0, 1])
    }

    @Test func resolverSinAlertaAbiertaNoHaceNada() {
        var log = EventLog()
        log.record(.resolved(server, .cpuHigh(70)), at: start)

        #expect(log.events.isEmpty)
    }

    @Test func servidorCaidoYRecuperadoEsUnCorteConDuracion() {
        var log = EventLog()
        log.record(.serverDown(server), at: start)
        log.record(.serverDown(server), at: start + 5)
        log.record(.serverRecovered(server), at: start + 180)

        #expect(log.events.map(\.kind) == [.outage])
        #expect(log.events.first?.duration == 180)
    }

    @Test func elPrimerConteoDeReiniciosNoEsUnEvento() {
        var log = EventLog()
        log.recordRestarts([container("app", restarts: 3)], at: start)

        #expect(log.events.isEmpty)
    }

    @Test func unConteoQueSubeEsUnReinicioEnLaHoraEnQueArranco() {
        var log = EventLog()
        log.recordRestarts([container("app", restarts: 3)], at: start)
        log.recordRestarts([container("app", restarts: 5, startedAt: start + 90)], at: start + 120)

        #expect(log.events.map(\.kind) == [.restart(container: "app", count: 2)])
        #expect(log.events.first?.start == start + 90)
        #expect(log.events.first?.isOpen == false)
    }

    @Test func unReinicioSinHoraDeArranqueUsaLaHoraDelPoll() {
        var log = EventLog()
        log.recordRestarts([container("app", restarts: 0)], at: start)
        log.recordRestarts([container("app", restarts: 1)], at: start + 120)

        #expect(log.events.first?.start == start + 120)
    }

    @Test func unConteoQueBajaOUnContenedorNuevoNoSonReinicios() {
        var log = EventLog()
        log.recordRestarts([container("app", restarts: 4)], at: start)
        log.recordRestarts([container("app", restarts: 0), container("app", restarts: 2, id: "nuevo")], at: start + 60)
        log.recordRestarts([container("app", restarts: 1)], at: start + 120)

        #expect(log.events.map(\.kind) == [.restart(container: "app", count: 1)])
    }

    @Test func losReiniciosDeUnContenedorSeCuentanDesdeUnaFecha() {
        var log = EventLog()
        log.recordRestarts([container("worker", restarts: 0), container("app", restarts: 0)], at: start)
        log.recordRestarts([container("worker", restarts: 2), container("app", restarts: 1)], at: start + 600)
        log.recordRestarts([container("worker", restarts: 5), container("app", restarts: 1)], at: start + 4_000)

        #expect(log.events.restarts(of: "worker", since: start + 3_000) == 3)
        #expect(log.events.restarts(of: "worker", since: start) == 5)
        #expect(log.events.restarts(of: "app", since: start + 3_000) == 0)
    }

    @Test func elTopeDescartaLoMasViejoPeroNoLasAlertasAbiertas() {
        var log = EventLog()
        log.record(.raised(server, .serviceFailed("backup.timer")), at: start)
        log.recordRestarts([container("worker", restarts: 0)], at: start)
        for count in 1...(EventLog.capacity + 50) {
            log.recordRestarts([container("worker", restarts: count)], at: start + Double(count))
        }

        #expect(log.events.count == EventLog.capacity)
        #expect(log.events.first?.kind == .alert(.serviceFailed("backup.timer")))
        #expect(log.events.last?.start == start + Double(EventLog.capacity + 50))
        #expect(log.events[1].start == start + 52)
    }

    @Test func unEventoSembradoMantieneSusFechasYEvitaDuplicarLaAlerta() {
        var log = EventLog()
        log.append(ServerEvent(kind: .alert(.serviceFailed("backup.timer")), start: start - 7_800))
        log.append(ServerEvent(kind: .outage, start: start - 68_400, end: start - 68_220))
        log.record(.raised(server, .serviceFailed("backup.timer")), at: start)

        #expect(log.events.count == 2)
        #expect(log.events.map(\.id) == [0, 1])
        #expect(log.events.first?.start == start - 7_800)
        #expect(log.openSince(.serviceFailed("backup.timer")) == start - 7_800)
    }
}
