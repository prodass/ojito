import Foundation
import Testing
@testable import OjitoCore

@Suite("Alertas de 5xx y salud de contenedores")
struct AlertsTrafficAndHealthTests {
    let id = UUID()
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func traffic(endingAt end: Date, perMinute: [(requests: Int, errors: Int)]) -> TrafficSummary {
        let minutes = perMinute.enumerated().map { index, value in
            TrafficSummary.Minute(date: end - Double(perMinute.count - 1 - index) * 60, requests: value.requests, serverErrors: value.errors)
        }
        return TrafficSummary(access: .available, minutes: minutes)
    }

    func snapshot(at date: Date, traffic: TrafficSummary?, containers: [ContainerInfo] = []) -> MetricsSnapshot {
        var snapshot = MetricsSnapshot.sample(id, at: date, containers: containers)
        snapshot.traffic = traffic
        return snapshot
    }

    @Test func cincoPorCientoDe5xxEnCincoMinutosAlerta() {
        var health = ServerHealth()
        let datos = traffic(endingAt: t0, perMinute: Array(repeating: (20, 1), count: 5))
        health.recordSuccess(snapshot(at: t0 + 30, traffic: datos), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 30) == .attention([.serverErrorsHigh(percent: 5)]))
    }

    @Test func pocoMenosDelCincoPorCientoNoAlerta() {
        var health = ServerHealth()
        let datos = traffic(endingAt: t0, perMinute: [(21, 1), (20, 1), (20, 1), (20, 1), (20, 1)])
        health.recordSuccess(snapshot(at: t0 + 30, traffic: datos), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 30) == .online)
    }

    @Test func conMuyPocosPedidosNoAlerta() {
        var health = ServerHealth()
        let datos = traffic(endingAt: t0, perMinute: [(3, 1)])
        health.recordSuccess(snapshot(at: t0 + 30, traffic: datos), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 30) == .online)
    }

    @Test func los5xxViejosQuedanFueraDeLaVentana() {
        var health = ServerHealth()
        let datos = traffic(endingAt: t0, perMinute: [(100, 50)])
        health.recordSuccess(snapshot(at: t0 + 30, traffic: datos), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 30) == .attention([.serverErrorsHigh(percent: 50)]))
        #expect(health.status(thresholds: .default, now: t0 + 6 * 60 + 1) == .online)
    }

    @Test func unPollLigeroSinTraficoConservaLaUltimaMedicion() {
        var health = ServerHealth()
        health.recordSuccess(snapshot(at: t0 + 30, traffic: traffic(endingAt: t0, perMinute: [(100, 10)])), thresholds: .default)
        health.recordSuccess(snapshot(at: t0 + 60, traffic: nil), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0 + 60) == .attention([.serverErrorsHigh(percent: 10)]))
    }

    @Test func sinPermisoNoAlerta() {
        var health = ServerHealth()
        health.recordSuccess(snapshot(at: t0, traffic: .denied), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0) == .online)
    }

    @Test func contenedorUnhealthyGeneraMotivoDeAtencion() {
        var health = ServerHealth()
        let containers = [
            ContainerInfo(id: "a1", name: "keycloak", image: "keycloak:26", state: .running, health: .unhealthy),
            ContainerInfo(id: "a2", name: "api", image: "app:1", state: .running, health: .healthy),
            ContainerInfo(id: "a3", name: "pg", image: "postgres:17", state: .running, health: .starting),
        ]
        health.recordSuccess(snapshot(at: t0, traffic: nil, containers: containers), thresholds: .default)
        #expect(health.status(thresholds: .default, now: t0) == .attention([.containerHealthCheckFailed(name: "keycloak")]))
    }

    @Test func unContenedorCaidoNoDuplicaElMotivoDeSalud() {
        let snapshot = snapshot(at: t0, traffic: nil, containers: [
            ContainerInfo(id: "a1", name: "keycloak", image: "keycloak:26", state: .restarting, health: .unhealthy),
        ])
        let status = StatusEvaluator.evaluate(snapshot: snapshot, consecutiveFailures: 0, firstFailureAt: nil, cpuHighSince: nil, now: t0)
        #expect(status == .attention([.containerUnhealthy(name: "keycloak", state: .restarting)]))
    }

    @Test func elMotorNotificaYResuelveLaAlertaDe5xx() {
        var engine = AlertEngine()
        let server = AlertServer(id: id, name: "web")
        #expect(engine.ingest(serverID: id, name: "web", status: .attention([.serverErrorsHigh(percent: 7.4)]), at: t0)
            == [.raised(server, .serverErrorsHigh(percent: 7.4))])
        #expect(engine.ingest(serverID: id, name: "web", status: .attention([.serverErrorsHigh(percent: 9)]), at: t0 + 10).isEmpty)
        #expect(engine.ingest(serverID: id, name: "web", status: .online, at: t0 + 20) == [.resolved(server, .serverErrorsHigh(percent: 9))])
    }

    @Test func textosDeLosMotivosNuevos() {
        #expect(AttentionReason.serverErrorsHigh(percent: 7.4).summary == "nginx respondió 5xx en el 7% de los pedidos (5 min)")
        #expect(AttentionReason.containerHealthCheckFailed(name: "keycloak").summary == "El contenedor keycloak no pasa su chequeo de salud")
    }
}
