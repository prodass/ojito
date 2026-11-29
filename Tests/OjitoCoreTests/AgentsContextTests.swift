import Foundation
import Testing
@testable import OjitoCore

@Suite("AgentContext")
struct AgentsContextTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let gib: UInt64 = 1 << 30

    private func server(name: String = "api-prod") -> ServerConfig {
        ServerConfig(name: name, host: "203.0.113.10", port: 2222, username: "deployer",
                     auth: .privateKeyFile(path: "/Users/demo/.ssh/id_prod"))
    }

    private func snapshot(for server: ServerConfig) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: server.id, timestamp: now, cpuPercent: 41,
            load: LoadAverage(one: 1.5, five: 1.2, fifteen: 0.9),
            memory: MemoryUsage(usedBytes: 6 * gib, totalBytes: 8 * gib),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 2 * gib),
            disks: [DiskUsage(mountPoint: "/", usedBytes: 92 * gib, totalBytes: 100 * gib)],
            network: NetworkRate(rxBytesPerSecond: 1000, txBytesPerSecond: 2000),
            uptime: 3 * 86_400, osName: "Debian GNU/Linux 12",
            containers: [
                ContainerInfo(id: "abc", name: "api", image: "registry.example.com/team/api:1.2@sha256:ffff", state: .restarting,
                              cpuPercent: 12, memoryBytes: 512 << 20, restartCount: 7, health: .unhealthy,
                              ports: ["203.0.113.10:8080->80/tcp"]),
                ContainerInfo(id: "def", name: "db", image: "postgres:16", state: .running),
            ],
            services: [ServiceInfo(name: "nginx", state: .failed), ServiceInfo(name: "ssh", state: .active)],
            processes: [ProcessUsage(pid: 4242, name: "java", cpuPercent: 80, memoryPercent: 30)],
            traffic: TrafficSummary(
                access: .available,
                minutes: [TrafficSummary.Minute(date: now - 60, requests: 120, serverErrors: 9)],
                statuses: TrafficSummary.StatusCounts(success: 100, clientError: 11, serverError: 9),
                topPaths: [TrafficSummary.Ranked(value: "/login?token=abc", count: 40)],
                topClients: [TrafficSummary.Ranked(value: "198.51.100.7", count: 90)]
            ),
            cpuCores: 4
        )
    }

    private func input(server: ServerConfig, focus: String? = nil) -> AgentContext.Input {
        AgentContext.Input(
            server: server,
            status: .attention([
                .diskHigh(mountPoint: "/", percent: 92),
                .connectionRejected(.permissionDenied("deployer@203.0.113.10: Permission denied (publickey) /Users/demo/.ssh/id_prod")),
            ]),
            snapshot: snapshot(for: server),
            alerts: [ActiveAlert(server: AlertServer(id: server.id, name: server.name), kind: .attention(.diskHigh(mountPoint: "/", percent: 92)), since: now - 600)],
            events: [ServerEvent(kind: .restart(container: "api", count: 7), start: now - 300)],
            cpuHistory: [HistoryPoint(date: now - 1800, value: 20), HistoryPoint(date: now - 600, value: 90), HistoryPoint(date: now, value: 40)],
            memoryHistory: [HistoryPoint(date: now - 1800, value: 70), HistoryPoint(date: now, value: 75)],
            focus: focus,
            now: now
        )
    }

    @Test func nuncaIncluyeHostIPPuertoUsuarioNiLlave() {
        let text = AgentContext.text(for: input(server: server(), focus: "Contenedor api en 203.0.113.10 reiniciando"))

        for secret in ["203.0.113", "198.51.100", "deployer", "2222", "id_prod", ".ssh", "registry.example.com", "token=abc", "/login", "sha256"] {
            #expect(!text.contains(secret), "se filtró \(secret)")
        }
    }

    @Test func elServidorVaPorSuNombre() {
        let text = AgentContext.text(for: input(server: server()))

        #expect(text.contains("api-prod"))
    }

    @Test func unNombreQueEsElHostSeOculta() {
        let text = AgentContext.text(for: input(server: server(name: "203.0.113.10")))

        #expect(!text.contains("203.0.113"))
    }

    @Test func llevaSnapshotHistorialAlertasYContenedores() {
        let text = AgentContext.text(for: input(server: server(), focus: "¿Por qué reinicia api?"))

        for expected in ["Debian GNU/Linux 12", "41 %", "75 %", "92 %", "api:1.2", "postgres:16", "restarting", "unhealthy",
                         "reinicios: 7", "nginx", "failed", "java", "máx 90 %", "¿Por qué reinicia api?", "conexión SSH rechazada"] {
            #expect(text.contains(expected), "falta \(expected)")
        }
    }

    @Test func sinSnapshotIgualArmaElContexto() {
        let base = input(server: server())
        let empty = AgentContext.Input(server: base.server, status: .down(since: now - 120), snapshot: nil, alerts: [], events: [],
                                       cpuHistory: [], memoryHistory: [], focus: nil, now: now)
        let text = AgentContext.text(for: empty)

        #expect(text.contains("api-prod"))
        #expect(text.contains("no responde"))
    }

    @Test func elContextoQuedaAcotado() {
        let server = server()
        var snapshot = snapshot(for: server)
        snapshot.containers = (0..<500).map { ContainerInfo(id: "\($0)", name: "worker-\($0)", image: "busybox", state: .running) }
        let base = input(server: server)
        let big = AgentContext.Input(server: server, status: .online, snapshot: snapshot, alerts: [], events: [],
                                     cpuHistory: base.cpuHistory, memoryHistory: base.memoryHistory, focus: nil, now: now)

        #expect(AgentContext.text(for: big).utf8.count <= AgentContext.maxBytes)
    }

    @Test func unHostCortoSoloSeOcultaComoPalabraCompleta() {
        let short = ServerConfig(name: "api-prod", host: "api", port: 22, username: "deployer", auth: .sshAgent)
        let text = AgentContext.text(for: input(server: short, focus: "¿Qué le pasa a api? Mirá api-prod y api.internal"))

        #expect(text.contains("Servidor: api-prod"))
        #expect(text.contains("Mirá api-prod y api.internal"))
        #expect(text.contains("¿Qué le pasa a [oculto]?"))
    }

    @Test func ocultaElUsuarioSSH() {
        let text = AgentContext.text(for: input(server: server(), focus: "Entré como deployer y falló"))

        #expect(!text.contains("deployer"))
        #expect(text.contains("Entré como [oculto] y falló"))
    }

    @Test func ocultaIPv6SinRomperHoras() {
        let redacted = AgentContext.redact("de 2001:db8::10 y fe80::1 a [::1]:22, full 2001:0db8:0000:0000:0000:ff00:0042:8329 a las 10:22:33",
                                           for: server())

        for secret in ["2001:db8", "fe80", "::1", "0042:8329"] {
            #expect(!redacted.contains(secret), "se filtró \(secret)")
        }
        #expect(redacted.contains("a las 10:22:33"))
    }

    @Test func elHistorialDelOperadorResumeVeinticuatroHorasConElMismoFiltro() {
        let server = server(name: "api-prod")
        let base = input(server: server)
        let events = [ServerEvent(kind: .alert(.serviceFailed("deployer")), start: now - 7200, end: now - 3600)]

        let text = AgentContext.historySummary(server: server, cpu: base.cpuHistory, memory: base.memoryHistory, events: events, now: now)

        #expect(text.contains("últimas 24 h"))
        #expect(text.contains("máx 90 %"))
        #expect(text.contains("duró 1 h"))
        #expect(!text.contains("deployer"))
    }

    @Test func ocultaSubdominiosDelHost() {
        let config = ServerConfig(name: "web", host: "prod.example.com", port: 22, username: "deployer", auth: .sshAgent)

        let redacted = AgentContext.redact("db.prod.example.com, PROD.example.com y api.db.prod.example.com; notprod.example.com queda", for: config)

        #expect(redacted == "[oculto], [oculto] y [oculto]; notprod.example.com queda")
    }

    @Test func ocultaUsuariosCortosComoPalabraCompleta() {
        let short = ServerConfig(name: "web", host: "203.0.113.10", port: 22, username: "pr", auth: .sshAgent)
        let single = ServerConfig(name: "web", host: "203.0.113.10", port: 22, username: "u", auth: .sshAgent)

        #expect(AgentContext.redact("entré como pr; prod y pr-1 siguen", for: short) == "entré como [oculto]; prod y pr-1 siguen")
        #expect(AgentContext.redact("u ejecutó uptime", for: single) == "[oculto] ejecutó uptime")
    }
}
