import Foundation
import Testing
@testable import OjitoCore

@Suite("ServerHealth")
struct ServerHealthTests {
    let id = UUID()
    let t0 = Date(timeIntervalSince1970: 10_000)

    @Test func sinPollsEsDesconocido() {
        #expect(ServerHealth().status(thresholds: .default, now: t0) == .unknown)
    }

    @Test func okFallaTresVecesCaidoYRecupera() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0) == .online)

        health.recordFailure(at: t0 + 10)
        health.recordFailure(at: t0 + 12)
        #expect(health.status(thresholds: .default, now: t0 + 12) == .online)
        #expect(health.consecutiveFailures == 2)

        health.recordFailure(at: t0 + 14)
        #expect(health.status(thresholds: .default, now: t0 + 14) == .down(since: t0 + 10))

        health.recordSuccess(.sample(id, at: t0 + 30), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 30) == .online)
        #expect(health.consecutiveFailures == 0)
        #expect(health.snapshot?.timestamp == t0 + 30)
    }

    @Test func cpuAltaSostenidaPasaAAtencionYSeLimpiaAlBajar() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, cpu: 95), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 60) == .online)

        health.recordSuccess(.sample(id, at: t0 + 130, cpu: 97), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 130) == .attention([.cpuHigh(97)]))

        health.recordSuccess(.sample(id, at: t0 + 140, cpu: 20), thresholds: .default)
        #expect(health.cpuHighSince == nil)
        #expect(health.status(thresholds: .default, now: t0 + 140) == .online)
    }

    @Test func snapshotSinCPUNoReiniciaLaRachaDeCPUAlta() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, cpu: 95), thresholds: .default)
        health.recordSuccess(.sample(id, at: t0 + 10, cpu: nil), thresholds: .default)
        #expect(health.cpuHighSince == t0)
    }
}

@Suite("ServerHealth: histéresis")
struct ServerHealthHysteresisTests {
    let id = UUID()
    let t0 = Date(timeIntervalSince1970: 10_000)

    func pct(_ value: Double) -> Double {
        MemoryUsage(usedBytes: UInt64((value * 10).rounded()), totalBytes: 1000).percent
    }

    func run(_ health: inout ServerHealth, _ engine: inout AlertEngine, _ snapshot: MetricsSnapshot) -> [AlertEvent] {
        health.recordSuccess(snapshot, thresholds: .default)
        let status = health.status(thresholds: .default, now: snapshot.timestamp)
        return engine.ingest(serverID: id, name: "db-01", status: status, at: snapshot.timestamp)
    }

    @Test func ramSubeOscilaCercaDelUmbralSinReNotificarBajaCincoPuntosYSeRearma() {
        var health = ServerHealth()
        var engine = AlertEngine()
        let server = AlertServer(id: id, name: "db-01")

        #expect(run(&health, &engine, .sample(id, at: t0, memory: 85.1)) == [.raised(server, .memoryHigh(pct(85.1)))])
        for (offset, value) in [84.9, 85.1, 84.9, 81, 80.1].enumerated() {
            let date = t0 + Double(offset + 1) * 10
            #expect(run(&health, &engine, .sample(id, at: date, memory: value)).isEmpty)
            #expect(health.status(thresholds: .default, now: date) == .attention([.memoryHigh(pct(value))]))
        }

        #expect(run(&health, &engine, .sample(id, at: t0 + 70, memory: 80)) == [.resolved(server, .memoryHigh(pct(80.1)))])
        #expect(health.status(thresholds: .default, now: t0 + 70) == .online)

        #expect(run(&health, &engine, .sample(id, at: t0 + 80, memory: 84.9)).isEmpty)
        #expect(run(&health, &engine, .sample(id, at: t0 + 90, memory: 85)) == [.raised(server, .memoryHigh(85))])
    }

    @Test func discoMantieneLaAlertaPorPuntoDeMontajeHastaBajarCincoPuntos() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, disks: ["/": 91, "/data": 70]), thresholds: .default)
        health.recordSuccess(.sample(id, at: t0 + 10, disks: ["/": 86, "/data": 89]), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 10) == .attention([.diskHigh(mountPoint: "/", percent: 86)]))

        health.recordSuccess(.sample(id, at: t0 + 20, disks: ["/": 85, "/data": 89]), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 20) == .online)
    }

    @Test func cpuAlertadaSeMantieneEntreUmbralMenosCincoYUmbral() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, cpu: 95), thresholds: .default)
        health.recordSuccess(.sample(id, at: t0 + 130, cpu: 95), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 130) == .attention([.cpuHigh(95)]))

        health.recordSuccess(.sample(id, at: t0 + 140, cpu: 86), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 140) == .attention([.cpuHigh(86)]))

        health.recordSuccess(.sample(id, at: t0 + 150, cpu: nil), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 150) == .attention([.cpuHigh(86)]))

        health.recordSuccess(.sample(id, at: t0 + 160, cpu: 85), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 160) == .online)
    }

    @Test func cpuSinAlertaPreviaNoSeSostieneDebajoDelUmbral() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, cpu: 95), thresholds: .default)
        health.recordSuccess(.sample(id, at: t0 + 60, cpu: 88), thresholds: .default)
        health.recordSuccess(.sample(id, at: t0 + 130, cpu: 95), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 130) == .online)
    }

    @Test func laCaidaSigueGanandoAunqueHayaAlertasSostenidas() {
        var health = ServerHealth()
        health.recordSuccess(.sample(id, at: t0, memory: 90), thresholds: .default)
        for offset in 1...3 { health.recordFailure(at: t0 + Double(offset)) }
        #expect(health.status(thresholds: .default, now: t0 + 3) == .down(since: t0 + 1))
    }
}

@Suite("ServerHealth: bucle de reinicio")
struct ServerHealthRestartLoopTests {
    let id = UUID()
    let t0 = Date(timeIntervalSince1970: 10_000)

    func record(_ health: inout ServerHealth, at offset: TimeInterval, _ containers: [ContainerInfo]) -> ServerStatus {
        health.recordSuccess(.sample(id, at: t0 + offset, containers: containers), thresholds: .default)
        return health.status(thresholds: .default, now: t0 + offset)
    }

    func web(_ restarts: Int?, state: ContainerInfo.State = .running, id containerID: String = "c4e921837173") -> ContainerInfo {
        ContainerInfo(id: containerID, name: "web", image: "nginx:alpine", state: state, restartCount: restarts)
    }

    @Test func tresReiniciosEnCincoMinutosEsAtencionAunqueEsteRunning() {
        var health = ServerHealth()
        #expect(record(&health, at: 0, [web(4)]) == .online)
        #expect(record(&health, at: 60, [web(5)]) == .online)
        #expect(record(&health, at: 120, [web(6)]) == .online)
        #expect(record(&health, at: 180, [web(7)]) == .attention([.containerRestartLoop(name: "web", restarts: 3)]))
    }

    @Test func reiniciosEspaciadosMasDeCincoMinutosNoAlertan() {
        var health = ServerHealth()
        #expect(record(&health, at: 0, [web(0)]) == .online)
        #expect(record(&health, at: 200, [web(1)]) == .online)
        #expect(record(&health, at: 400, [web(2)]) == .online)
        #expect(record(&health, at: 600, [web(3)]) == .online)
    }

    @Test func laAlertaSeVaCuandoLosReiniciosSalenDeLaVentana() {
        var health = ServerHealth()
        _ = record(&health, at: 0, [web(0)])
        #expect(record(&health, at: 30, [web(3)]) == .attention([.containerRestartLoop(name: "web", restarts: 3)]))
        #expect(record(&health, at: 299, [web(3)]) == .attention([.containerRestartLoop(name: "web", restarts: 3)]))
        #expect(record(&health, at: 331, [web(3)]) == .online)
    }

    @Test func elBucleReemplazaAlMotivoDeContenedorReiniciandose() {
        var health = ServerHealth()
        _ = record(&health, at: 0, [web(1)])
        #expect(record(&health, at: 20, [web(4, state: .restarting)])
                == .attention([.containerRestartLoop(name: "web", restarts: 3)]))
    }

    @Test func contenedorRecreadoArrancaDeCero() {
        var health = ServerHealth()
        _ = record(&health, at: 0, [web(9)])
        #expect(record(&health, at: 10, [web(1, id: "aaaaaaaaaaaa")]) == .online)
        #expect(record(&health, at: 20, [web(3, id: "aaaaaaaaaaaa")]) == .online)
    }

    @Test func sinContadorNoHayBucle() {
        var health = ServerHealth()
        #expect(record(&health, at: 0, [web(nil)]) == .online)
        #expect(record(&health, at: 10, [web(nil)]) == .online)
    }

    @Test func bucleYCambioDeEstadoNoReNotifican() {
        var health = ServerHealth()
        var engine = AlertEngine()
        let server = AlertServer(id: id, name: "db-01")
        func ingest(_ status: ServerStatus, _ offset: TimeInterval) -> [AlertEvent] {
            engine.ingest(serverID: id, name: "db-01", status: status, at: t0 + offset)
        }

        #expect(ingest(record(&health, at: 0, [web(0, state: .restarting)]), 0)
                == [.raised(server, .containerUnhealthy(name: "web", state: .restarting))])
        #expect(ingest(record(&health, at: 10, [web(3)]), 10).isEmpty)
        #expect(ingest(record(&health, at: 20, [web(4, state: .restarting)]), 20).isEmpty)
        #expect(engine.activeAlerts.map(\.kind) == [.attention(.containerRestartLoop(name: "web", restarts: 4))])
    }
}

extension MetricsSnapshot {
    static func sample(
        _ id: UUID, at date: Date = .now, cpu: Double? = 10, memory: Double = 10,
        disks: [String: Double] = [:], containers: [ContainerInfo] = []
    ) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: id, timestamp: date, cpuPercent: cpu,
            load: LoadAverage(one: 0.1, five: 0.1, fifteen: 0.1),
            memory: MemoryUsage(usedBytes: UInt64((memory * 10).rounded()), totalBytes: 1000),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 10),
            disks: disks.sorted { $0.key < $1.key }.map { DiskUsage(mountPoint: $0.key, usedBytes: UInt64(($0.value * 10).rounded()), totalBytes: 1000) },
            network: NetworkRate(rxBytesPerSecond: 100, txBytesPerSecond: 50),
            uptime: 100, osName: "Debian GNU/Linux 12", containers: containers, services: [])
    }
}
