import Foundation
import Testing
@testable import OjitoCore

@MainActor
@Suite("ServerMonitor: eventos e historial")
struct MonitoringEventsAndHistoryTests {
    let clock = TestClock()
    let web = ServerConfig(name: "web-prod-01", host: "203.0.113.14", auth: .privateKeyInKeychain)

    private func makeMonitor(_ source: ScriptedMetricsSource, seed: @escaping ServerMonitor.Seeder = { _, _ in nil }) -> ServerMonitor {
        let clock = clock
        return ServerMonitor(source: source, cadences: .uniform(.zero), seed: seed, now: { clock.now }, scheduleNow: { clock.now }, launchGrace: 0)
    }

    private func snapshot(at date: Date, containers: [ContainerInfo], disks: [String: Double] = [:], cores: Int? = 2) -> MetricsSnapshot {
        var snapshot = MetricsSnapshot.sample(web.id, at: date, disks: disks, containers: containers)
        snapshot.cpuCores = cores
        return snapshot
    }

    @Test func unCorteQuedaEnElRegistroDesdeLaPrimeraFallaHastaQueSeRecupera() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.ok], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) }

        let firstFailure = clock.now
        await source.enqueue([.fail, .fail, .fail], for: web.id)
        try await waitUntil("caído") { monitor.events[web.id]?.first?.kind == .outage }
        #expect(monitor.events[web.id]?.first?.start == firstFailure)
        #expect(monitor.events[web.id]?.first?.isOpen == true)

        clock.advance(by: 30)
        await source.enqueue([.ok], for: web.id)
        try await waitUntil("recuperado") { monitor.events[web.id]?.first?.isOpen == false }
        #expect(monitor.events[web.id]?.first?.end == clock.now)
    }

    @Test func unaAlertaQueSeAbreYSeCierraQuedaEnElRegistro() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.snapshot(.sample(web.id, at: clock.now, memory: 95))], for: web.id)
        try await waitUntil("alerta abierta") { monitor.events[web.id]?.count == 1 }
        #expect(monitor.events[web.id]?.first?.kind == .alert(.memoryHigh(95)))

        clock.advance(by: 60)
        await source.enqueue([.snapshot(.sample(web.id, at: clock.now, memory: 20))], for: web.id)
        try await waitUntil("alerta cerrada") { monitor.events[web.id]?.first?.isOpen == false }
        #expect(monitor.events[web.id]?.first?.duration == 60)
    }

    @Test func unReinicioDeContenedorQuedaEnElRegistro() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        let app = { (count: Int) in ContainerInfo(id: "a1", name: "app", image: "img", state: .running, restartCount: count) }
        await source.enqueue([.snapshot(snapshot(at: clock.now, containers: [app(1)]))], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) }

        clock.advance(by: 120)
        await source.enqueue([.snapshot(snapshot(at: clock.now, containers: [app(3)]))], for: web.id)

        try await waitUntil("reinicio") { monitor.events[web.id]?.isEmpty == false }
        #expect(monitor.events[web.id]?.map(\.kind) == [.restart(container: "app", count: 2)])
    }

    @Test func losPollsAlimentanElHistorialDeContenedoresDockerYDiscos() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        let containers = [
            ContainerInfo(id: "a1", name: "app", image: "img", state: .running, cpuPercent: 80, memoryBytes: 300),
            ContainerInfo(id: "a2", name: "db", image: "img", state: .running, cpuPercent: 20, memoryBytes: 100),
        ]
        await source.enqueue([.snapshot(snapshot(at: clock.now, containers: containers, disks: ["/": 40]))], for: web.id)
        try await waitUntil("poll") { await source.isParked(web.id) }

        let history = await monitor.containerHistory(of: web.id)
        #expect(history["a1"]?.cpu.map(\.value) == [80])
        #expect(await monitor.series(.dockerCPU, server: web.id, range: .minutes15).map(\.value) == [50])
        #expect(await monitor.series(.dockerMemory, server: web.id, range: .minutes15).map(\.value) == [400])
        #expect(await monitor.diskHistory(of: web.id)["/"]?.map(\.value) == [40])
    }

    private func makeUnfocusedMonitor(_ source: ScriptedMetricsSource) -> ServerMonitor {
        var cadences = PollCadences.uniform(.zero)
        cadences.sections[.stats] = PollCadences.Cadence(focused: .zero, visible: nil, hidden: nil)
        let clock = clock
        return ServerMonitor(source: source, cadences: cadences, seed: { _, _ in nil }, now: { clock.now }, scheduleNow: { clock.now })
    }

    private func dockerPoll(_ containers: [ContainerInfo], withCgroups: Bool) -> MetricsSnapshot {
        var update = snapshot(at: clock.now, containers: containers)
        update.sectionDates = [.core: clock.now, .docker: clock.now]
        if withCgroups { update.sectionDates[.stats] = clock.now }
        return update
    }

    @Test func unServidorNoEnfocadoGrabaElHistorialDeContenedoresCuandoElPollDeDockerTraeCgroups() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeUnfocusedMonitor(source)
        monitor.setServers([web])
        monitor.start()
        let app = ContainerInfo(id: "a1", name: "app", image: "img", state: .running, cpuPercent: 12, memoryBytes: 300)
        await source.enqueue([.snapshot(dockerPoll([app], withCgroups: true))], for: web.id)
        try await waitUntil("poll") { await source.isParked(web.id) }

        let requested = await source.fetches.first { $0.id == web.id }?.sections ?? []
        #expect(monitor.interest.server(web.id).level == .visible)
        #expect(requested.contains(.docker))
        #expect(!requested.contains(.stats))
        #expect(await monitor.containerHistory(of: web.id)["a1"]?.cpu.map(\.value) == [12])
        #expect(await monitor.containerHistory(of: web.id)["a1"]?.memory.map(\.value) == [300])
    }

    @Test func unPollDeDockerSinCgroupsNoInventaPuntosDeContenedores() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeUnfocusedMonitor(source)
        monitor.setServers([web])
        monitor.start()
        let app = ContainerInfo(id: "a1", name: "app", image: "img", state: .running, cpuPercent: 12, memoryBytes: 300)
        await source.enqueue([.snapshot(dockerPoll([app], withCgroups: false))], for: web.id)
        try await waitUntil("poll") { await source.isParked(web.id) }

        #expect(await monitor.containerHistory(of: web.id).isEmpty)
        #expect(await monitor.series(.dockerCPU, server: web.id, range: .minutes15).isEmpty)
    }

    @Test func unPollSinLaSeccionOsUsaLosNucleosYaConocidos() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        let app = { (cpu: Double) in ContainerInfo(id: "a1", name: "app", image: "img", state: .running, cpuPercent: cpu, memoryBytes: 1) }
        await source.enqueue([.snapshot(snapshot(at: clock.now, containers: [app(100)], cores: 4))], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) }

        clock.advance(by: 5)
        var update = snapshot(at: clock.now, containers: [app(200)], cores: nil)
        update.sectionDates = [.core: clock.now, .docker: clock.now, .stats: clock.now]
        await source.enqueue([.snapshot(update)], for: web.id)
        try await waitUntil("segundo poll") { await source.isParked(web.id, afterFetches: 3) }

        #expect(await monitor.containerHistory(of: web.id)["a1"]?.cpu.map(\.value) == [100, 200])
        #expect(await monitor.series(.dockerCPU, server: web.id, range: .minutes15).map(\.value) == [25, 50])
    }

    @Test func laSemillaCargaHistorialYEventosAntesDelPrimerPoll() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let past = clock.now - 600
        let seed: ServerMonitor.Seeder = { server, now in
            MonitorSeed(
                snapshots: [MetricsSnapshot.sample(server.id, at: now - 600, cpu: 42)],
                events: [ServerEvent(kind: .alert(.memoryHigh(95)), start: now - 900)])
        }
        let monitor = makeMonitor(source, seed: seed)
        monitor.setServers([web])
        monitor.start()

        await source.enqueue([.snapshot(.sample(web.id, at: clock.now, memory: 95))], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) && monitor.status(of: web.id) != .unknown }

        #expect(monitor.events[web.id]?.count == 1)
        #expect(monitor.events[web.id]?.first?.start == clock.now - 900)
        #expect(await monitor.series(.cpu, server: web.id, range: .minutes15).first == HistoryPoint(date: past, value: 42))
        #expect(monitor.cpuHistory(of: web.id).first?.value == 42)
    }

    @Test func unTimeoutDeDockerNoBorraElHistorialNiLaBaseDeReinicios() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        let app = { (count: Int) in
            ContainerInfo(id: "a1", name: "app", image: "img", state: .running, cpuPercent: 10, memoryBytes: 1, restartCount: count)
        }
        await source.enqueue([.snapshot(snapshot(at: clock.now, containers: [app(1)]))], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) }

        clock.advance(by: 60)
        var timedOut = snapshot(at: clock.now, containers: [])
        timedOut.containers = nil
        timedOut.dockerTimedOut = true
        await source.enqueue([.snapshot(timedOut)], for: web.id)
        try await waitUntil("poll con Docker colgado") { await source.isParked(web.id, afterFetches: 3) }
        #expect(await monitor.containerHistory(of: web.id)["a1"]?.cpu.count == 1)

        clock.advance(by: 60)
        await source.enqueue([.snapshot(snapshot(at: clock.now, containers: [app(3)]))], for: web.id)
        try await waitUntil("tercer poll") { await source.isParked(web.id, afterFetches: 4) }

        #expect(monitor.events[web.id]?.map(\.kind) == [.restart(container: "app", count: 2)])
        #expect(await monitor.containerHistory(of: web.id)["a1"]?.cpu.count == 2)
    }

    @Test func pausarDuranteLaSiembraNoPierdeLosEventosNiDuplicaElHistorial() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let past = clock.now - 600
        let seed: ServerMonitor.Seeder = { server, now in
            MonitorSeed(
                snapshots: [MetricsSnapshot.sample(server.id, at: now - 600, cpu: 42)],
                events: [ServerEvent(kind: .outage, start: now - 900, end: now - 800)])
        }
        let monitor = makeMonitor(source, seed: seed)
        monitor.setServers([web])
        monitor.start()
        monitor.pause()
        monitor.resume()

        await source.enqueue([.ok], for: web.id)
        try await waitUntil("primer poll") { await source.isParked(web.id) && monitor.status(of: web.id) != .unknown }

        #expect(monitor.events[web.id]?.map(\.kind) == [.outage])
        #expect(await monitor.series(.cpu, server: web.id, range: .minutes15).filter { $0.date == past }.count == 1)
    }

    @Test func quitarElServidorDuranteLaSiembraNoDejaSparklineHuerfana() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let box = MonitorBox()
        let seed: ServerMonitor.Seeder = { server, now in
            Task { @MainActor in box.monitor?.setServers([]) }
            return MonitorSeed(snapshots: (1...20).map { MetricsSnapshot.sample(server.id, at: now - Double($0 * 60), cpu: 42) })
        }
        let monitor = makeMonitor(source, seed: seed)
        box.monitor = monitor
        monitor.setServers([web])
        monitor.start()

        try await waitUntil("servidor olvidado") { await source.forgotten == [web.id] }

        #expect(monitor.cpuHistory(of: web.id).isEmpty)
        #expect(await monitor.series(.cpu, server: web.id, range: .minutes15).isEmpty)
    }

    @Test func borrarUnServidorOlvidaSusEventos() async throws {
        let source = ScriptedMetricsSource(clock: clock)
        let monitor = makeMonitor(source)
        monitor.setServers([web])
        monitor.start()
        await source.enqueue([.snapshot(.sample(web.id, at: clock.now, memory: 95))], for: web.id)
        try await waitUntil("alerta") { monitor.events[web.id]?.isEmpty == false }

        monitor.setServers([])

        #expect(monitor.events[web.id] == nil)
    }
}

@MainActor
private final class MonitorBox {
    weak var monitor: ServerMonitor?
}
