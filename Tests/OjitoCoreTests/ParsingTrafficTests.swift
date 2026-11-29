import Foundation
import Testing
@testable import OjitoCore

@Suite("CollectorParser: tráfico de nginx")
struct ParsingTrafficTests {
    let parserTests = ParsingCollectorParserTests()

    func minuto(_ hhmm: String) -> Date {
        ISO8601DateFormatter().date(from: "2026-11-29T\(hhmm):00Z")!
    }

    @Test func resumeElAccessLogDelFixture() throws {
        let raw = try CollectorParser.parse(parserTests.fixture("ubuntu-nginx-full"))
        let traffic = try #require(raw.traffic)

        #expect(traffic.access == .available)
        #expect(traffic.minutes == [
            .init(date: minuto("03:40"), requests: 5, serverErrors: 0),
            .init(date: minuto("03:41"), requests: 4, serverErrors: 1),
            .init(date: minuto("03:42"), requests: 4, serverErrors: 1),
            .init(date: minuto("03:43"), requests: 2, serverErrors: 0),
        ])
        #expect(traffic.statuses == .init(success: 8, redirect: 2, clientError: 3, serverError: 2))
        #expect(traffic.statuses.total == 15)
        #expect(traffic.bytesServed == 8726)
        #expect(traffic.topPaths == [
            .init(value: "/api/orders", count: 6), .init(value: "/api/users/42", count: 2),
            .init(value: "/health", count: 2), .init(value: "-", count: 1), .init(value: "/", count: 1),
        ])
        #expect(traffic.topClients.map(\.value) == ["203.0.113.10", "198.51.100.7", "203.0.113.25", "203.0.113.40", "198.51.100.33"])
        #expect(traffic.topClients.first?.count == 5)
    }

    @Test func respetaLaZonaHorariaDelLog() throws {
        let text = parserTests.minimal()
        let body = "available\nM 1 29/Nov/2026:00:40 -0300 7 0\nB 0"
        let raw = try CollectorParser.parse(text.replacingOccurrences(of: "===SYSTEMD===", with: "===NGINX===\n\(body)\n===SYSTEMD==="))
        #expect(raw.traffic?.minutes == [.init(date: minuto("03:40"), requests: 7, serverErrors: 0)])
    }

    @Test func sinPermisoDeLecturaInformaDenied() throws {
        let text = parserTests.minimal().replacingOccurrences(of: "===SYSTEMD===", with: "===NGINX===\ndenied\n===SYSTEMD===")
        #expect(try CollectorParser.parse(text).traffic == .denied)
    }

    @Test func sinNginxOModoLigeroNoHayTrafico() throws {
        let vacio = parserTests.minimal().replacingOccurrences(of: "===SYSTEMD===", with: "===NGINX===\n===SYSTEMD===")
        #expect(try CollectorParser.parse(vacio).traffic == nil)
        #expect(try CollectorParser.parse(parserTests.fixture("debian12-light")).traffic == nil)
        #expect(try CollectorParser.parse(parserTests.fixture("ubuntu2404-full")).traffic == nil)
    }

    @Test func ignoraLineasMalFormadas() throws {
        let body = "available\nM x 29/Nov/2026:03:40 +0000 nope 0\nM 1 fecha-rara +0000 3 0\nS 4 2\nS 1 9\nP 3\nB 12"
        let text = parserTests.minimal().replacingOccurrences(of: "===SYSTEMD===", with: "===NGINX===\n\(body)\n===SYSTEMD===")
        let traffic = try #require(try CollectorParser.parse(text).traffic)
        #expect(traffic.minutes.isEmpty)
        #expect(traffic.statuses == .init(success: 4))
        #expect(traffic.topPaths.isEmpty)
        #expect(traffic.bytesServed == 12)
    }

    @Test func laVentanaSumaLosMinutosRecientes() {
        let traffic = TrafficSummary(access: .available, minutes: [
            .init(date: minuto("03:30"), requests: 100, serverErrors: 100),
            .init(date: minuto("03:40"), requests: 10, serverErrors: 1),
            .init(date: minuto("03:44"), requests: 10, serverErrors: 0),
        ])
        let ventana = traffic.window(300, endingAt: minuto("03:44") + 30)
        #expect(ventana.requests == 20)
        #expect(ventana.serverErrors == 1)
    }
}
