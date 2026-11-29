import Foundation
import Testing
@testable import OjitoCore

@Suite("CollectorParser: salud, puertos y uptime de contenedores")
struct ParsingContainerInsightsTests {
    let parserTests = ParsingCollectorParserTests()

    func parse(docker: String, restarts: String = "") throws -> [ContainerInfo] {
        var text = parserTests.minimal(replacing: "DOCKER", with: "available\n" + docker)
        text = text.replacingOccurrences(of: "===SYSTEMD===", with: "===DOCKERRESTARTS===\n\(restarts)\n===SYSTEMD===")
        return try #require(try CollectorParser.parse(text).containers)
    }

    @Test func leeLaSaludDesdeElStatus() throws {
        let containers = try parse(docker: """
            {"ID":"a1","Names":"api","Image":"app:1","State":"running","Status":"Up 3 hours (healthy)","Ports":""}
            {"ID":"a2","Names":"kc","Image":"keycloak:26","State":"running","Status":"Up 2 minutes (unhealthy)","Ports":""}
            {"ID":"a3","Names":"pg","Image":"postgres:17","State":"running","Status":"Up 5 seconds (health: starting)","Ports":""}
            {"ID":"a4","Names":"redis","Image":"redis:7","State":"running","Status":"Up 3 hours","Ports":""}
            """)
        #expect(containers.map(\.health) == [.healthy, .unhealthy, .starting, nil])
    }

    @Test func leeLosPuertosSinDuplicarIPv4EIPv6() throws {
        let containers = try parse(docker: """
            {"ID":"a1","Names":"web","Image":"nginx","State":"running","Status":"Up 1 hour","Ports":"0.0.0.0:80->80/tcp, [::]:80->80/tcp, 0.0.0.0:443->443/tcp, [::]:443->443/tcp, 9000/tcp"}
            """)
        #expect(containers.first?.ports == ["80→80/tcp", "443→443/tcp", "9000/tcp"])
    }

    @Test func leeElInicioDesdeDockerInspect() throws {
        let containers = try parse(
            docker: """
                {"ID":"a1b2c3","Names":"api","Image":"app:1","State":"running","Status":"Up 1 hour"}
                {"ID":"d4e5f6","Names":"migrate","Image":"app:1","State":"created","Status":"Created"}
                """,
            restarts: "a1b2c3ffff 2 2026-11-29T02:15:13.123456789Z\nd4e5f6ffff 0 0001-01-01T00:00:00Z")
        #expect(containers[0].restartCount == 2)
        #expect(containers[0].startedAt == ISO8601DateFormatter().date(from: "2026-11-29T02:15:13Z"))
        #expect(containers[1].restartCount == 0)
        #expect(containers[1].startedAt == nil)
    }

    @Test func aceptaElFormatoViejoDeReinicios() throws {
        let containers = try parse(docker: #"{"ID":"a1","Names":"api","Image":"app:1","State":"running","Status":"Up"}"#,
                                   restarts: "a1ff 4")
        #expect(containers.first?.restartCount == 4)
        #expect(containers.first?.startedAt == nil)
    }
}
