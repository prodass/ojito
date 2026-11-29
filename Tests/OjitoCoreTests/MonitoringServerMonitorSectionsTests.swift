import Foundation
import Testing
@testable import OjitoCore

@MainActor
@Suite("ServerMonitor por secciones")
struct MonitoringServerMonitorSectionsTests {
    let clock = TestClock()
    let web = ServerConfig(name: "web-prod-01", host: "203.0.113.14", auth: .privateKeyInKeychain)

    static let visible: Set<MetricSection> = [.core, .disk, .os, .docker, .restarts, .services]
    static let focused: Set<MetricSection> = [.core, .disk, .os, .docker, .stats, .restarts, .services]

    private func makeMonitor(_ source: ScriptedMetricsSource) -> ServerMonitor {
        let clock = clock
        return ServerMonitor(source: source, now: { clock.now }, scheduleNow: { clock.now })
    }

    private func running(_ state: ContainerInfo.State, sections: Set<MetricSection>) -> MetricsSnapshot {
        var snapshot = MetricsSnapshot.sample(web.id, at: clock.now, containers: [
            ContainerInfo(id: "a1", name: "web", image: "nginx", state: state),
        ])
        snapshot.sectionDates = Dictionary(uniqueKeysWithValues: sections.map { ($0, clock.now) })
        return snapshot
    }

    private func firstPoll(_ monitor: ServerMonitor, _ source: ScriptedMetricsSource, _ step: ScriptedMetricsSource.Step = .ok) async throws {
        monitor.setServers([web])
        await source.enqueue([step], for: web.id)
        monitor.start()
        try await waitUntil("primer poll") { monitor.snapshots[web.id] != nil }
    }

    @Test func elPrimerPollPideLoQueTocaSegunElInteres() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)

        try await firstPoll(monitor, source)

        let fetch = try #require(await source.fetches.first)
        #expect(fetch.sections == Self.visible)
        #expect(!fetch.userInitiated)
    }

    @Test func cambiarElInteresPolleaEnseguidaSoloLasSeccionesNuevas() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        try await firstPoll(monitor, source)

        await source.enqueue([.ok], for: web.id)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id))
        try await waitUntil("poll al enfocar") { await source.fetchCount(web.id) == 2 && !monitor.refreshing.contains(web.id) }
        await source.enqueue([.ok], for: web.id)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id, visibleSections: [.processes]))
        try await waitUntil("poll de la pestaña") { await source.fetchCount(web.id) == 3 }

        #expect(await source.fetches.map(\.sections) == [Self.visible, [.docker, .stats], [.processes]])
    }

    @Test func unInteresQueNoCambiaNadaDelServidorNoLoDespierta() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        try await firstPoll(monitor, source)

        monitor.setInterest(MonitorInterest(focusedServerID: UUID()))
        try await Task.sleep(for: .milliseconds(50))

        #expect(await source.fetchCount(web.id) == 1)
    }

    @Test func conLaAppOcultaSoloSePideLoQueVencio() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        try await firstPoll(monitor, source)

        monitor.setInterest(MonitorInterest(focusedServerID: web.id, visibleSections: [.processes], isAppVisible: false))
        try await Task.sleep(for: .milliseconds(50))
        #expect(await source.fetchCount(web.id) == 1)
        #expect(monitor.coreCadence(of: web.id) == .seconds(60))
    }

    @Test func laCadenciaDeCoreSigueAlInteres() {
        let monitor = makeMonitor(ScriptedMetricsSource(clock: clock))
        #expect(monitor.coreCadence(of: web.id) == .seconds(30))

        monitor.setInterest(MonitorInterest(focusedServerID: web.id))

        #expect(monitor.coreCadence(of: web.id) == .seconds(5))
    }

    @Test func dosPollNowSeguidosHacenUnSoloExecQueSalteaElBackoff() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        try await firstPoll(monitor, source)

        monitor.pollNow(web.id)
        monitor.pollNow(web.id)

        try await waitUntil("poll pedido") { await source.isParked(web.id, afterFetches: 2) }
        #expect(monitor.refreshing == [web.id])
        try await Task.sleep(for: .milliseconds(50))
        #expect(await source.fetchCount(web.id) == 2)
        let fetch = try #require(await source.fetches.last)
        #expect(fetch.userInitiated)
        #expect(fetch.sections == [.core, .disk, .docker, .restarts, .services])

        await source.enqueue([.ok], for: web.id)
        try await waitUntil("termina el pedido") { monitor.refreshing.isEmpty }
        try await Task.sleep(for: .milliseconds(50))
        #expect(await source.fetchCount(web.id) == 2)
    }

    @Test func pollNowConUnPollEnVueloNoEncolaOtro() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        try await waitUntil("poll en vuelo") { await source.isParked(web.id, afterFetches: 1) }

        monitor.pollNow(web.id)
        await source.enqueue([.ok], for: web.id)
        try await waitUntil("termina") { monitor.snapshots[web.id] != nil }
        try await Task.sleep(for: .milliseconds(50))

        #expect(await source.fetchCount(web.id) == 1)
        #expect(monitor.refreshing.isEmpty)
    }

    @Test func pollNowDeTodosPideCadaServidor() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        let db = ServerConfig(name: "db-01", host: "198.51.100.8", auth: .privateKeyInKeychain)
        monitor.setServers([web, db])
        await source.enqueue([.ok], for: web.id)
        await source.enqueue([.ok], for: db.id)
        monitor.start()
        try await waitUntil("primeros polls") { monitor.snapshots.count == 2 }

        monitor.pollNow()

        try await waitUntil("pedidos") {
            let parked = await source.areParked([web.id, db.id])
            let count = await source.fetches.count
            return parked && count == 4
        }
        #expect(await source.fetches.suffix(2).allSatisfy(\.userInitiated))
    }

    @Test func unPollParcialConservaLasSeccionesNoPedidasConSuMarca() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        let start = clock.now
        try await firstPoll(monitor, source, .ok(cpu: 20))

        clock.advance(by: 1)
        await source.enqueue([.ok(cpu: 99)], for: web.id)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id, visibleSections: [.processes]))
        try await waitUntil("poll parcial") { monitor.lastUpdate[web.id] == start + 1 }

        let snapshot = try #require(monitor.snapshots[web.id])
        #expect(snapshot.cpuPercent == 20)
        #expect(snapshot.sectionDates[.core] == start)
        #expect(snapshot.sectionDates[.disk] == start)
        #expect(snapshot.sectionDates[.processes] == start + 1)
        #expect(snapshot.sectionDates[.stats] == start + 1)
        #expect(monitor.cpuHistory(of: web.id).map(\.value) == [20])
    }

    @Test func losReiniciosSePidenEnElProximoDockerCuandoCambiaElEstadoDeUnContenedor() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id))
        try await firstPoll(monitor, source, .snapshot(running(.running, sections: Self.focused)))

        clock.advance(by: 10)
        await source.enqueue([.snapshot(running(.exited, sections: [.core, .docker, .stats, .processes]))], for: web.id)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id, visibleSections: [.processes]))
        try await waitUntil("docker con el cambio") { monitor.snapshots[web.id]?.containers?.first?.state == .exited }

        clock.advance(by: 10)
        await source.enqueue([.ok], for: web.id)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id))
        try await waitUntil("siguiente docker") { await source.fetchCount(web.id) == 3 }

        #expect(await source.fetches.map(\.sections) == [
            Self.focused, [.core, .docker, .stats, .processes], [.core, .docker, .stats, .restarts],
        ])
    }

    @Test func siLaHoraDelSistemaRetrocedeElPolleoSigueConElRelojMonotono() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monotonic = TestClock()
        let clock = clock
        let monitor = ServerMonitor(source: source, now: { clock.now }, scheduleNow: { monotonic.now })
        try await firstPoll(monitor, source)

        clock.advance(by: -3_600)
        monotonic.advance(by: 31)
        await source.enqueue([.ok], for: web.id)
        monitor.setInterest(MonitorInterest(focusedServerID: web.id))
        try await waitUntil("poll con la hora atrasada") { await source.fetchCount(web.id) == 2 }

        #expect(await source.fetches.last?.sections == [.core, .docker, .stats, .services])
    }
}
