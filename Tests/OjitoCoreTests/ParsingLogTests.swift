import Foundation
import Testing
@testable import OjitoCore

@Suite("Logs: niveles, stack traces y búfer")
struct ParsingLogTests {
    func fixture(_ name: String) throws -> [String] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "log", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init).filter { !$0.isEmpty }
    }

    @Test func detectaElNivelEnElFormatoPorDefectoDeSpringBoot3() {
        let line = "2026-11-05T21:46:46.430Z  INFO 1 --- [api-gateway] [           main] o.s.c.g.r.RouteDefinitionRouteLocator    : Loaded RoutePredicateFactory [Example]"
        #expect(LogParser.level(of: line) == .info)
        #expect(LogParser.level(of: "2026-11-05 21:46:46.430  WARN 12 --- [           main] c.e.App : viejo") == .warn)
    }

    @Test func quitaLosColoresANSIDeLogbackYDetectaElNivel() {
        let line = "2026-11-29 03:39:59,520 \u{1B}[34mINFO \u{1B}[0;39m [00000000-0000-0000-0000-000000000001] [] [http-nio-8082-exec-6] \u{1B}[33mcom.example.ops.config.RequestLoggingFilter\u{1B}[0;39m : [HTTP] GET /internal/ops/pending | user=- | status=200"
        let clean = LogParser.stripANSI(line)
        #expect(!clean.contains("\u{1B}"))
        #expect(clean.hasPrefix("2026-11-29 03:39:59,520 INFO  [00000000-"))
        #expect(LogParser.level(of: clean) == .info)
    }

    @Test func detectaElPatronPorDefectoDeLogback() {
        #expect(LogParser.level(of: "03:39:59.520 [main] ERROR com.example.App - boom") == .error)
        #expect(LogParser.level(of: "2026-11-29 03:39:59.520 [http-nio-8080-exec-1] DEBUG c.e.App - detalle") == .debug)
    }

    @Test func caeATextoPlanoSiNoCoincide() {
        #expect(LogParser.level(of: "1:M 29 Nov 2026 03:40:00.000 * Ready to accept connections tcp") == nil)
        #expect(LogParser.level(of: "ERROR sin fecha adelante") == nil)
        #expect(LogParser.level(of: #"{"level":"ERROR","msg":"json"}"#) == nil)
    }

    @Test func pliegaLosStackTracesDeJavaEnLaEntradaDelError() throws {
        var buffer = LogBuffer()
        buffer.append(try fixture("spring-boot"))

        let errores = buffer.entries.filter { $0.level == .error }
        let error = try #require(errores.first)
        #expect(error.text.hasSuffix("Request processing failed: java.lang.IllegalStateException: Pedido sin cliente"))
        #expect(error.details.first == "java.lang.IllegalStateException: Pedido sin cliente")
        #expect(error.details.contains("Caused by: java.lang.NullPointerException: Cannot invoke \"String.length()\" because \"name\" is null"))
        #expect(error.details.last == "\t... 48 common frames omitted")
        #expect(error.details.count == 9)
        #expect(buffer.entries.map(\.level) == [.info, .info, .warn, .error, .info, nil, .error, .debug])
        #expect(buffer.lineCount == 18)
    }

    @Test func unaLineaSueltaConSangriaSinEntradaPreviaEsTextoPlano() {
        var buffer = LogBuffer()
        buffer.append(["\tat com.example.Huerfano.run(Huerfano.java:1)"])
        #expect(buffer.entries.map(\.level) == [nil])
        #expect(buffer.entries.first?.details == [])
    }

    @Test func elStackTraceQueLlegaEnElSiguienteLoteSePliegaIgual() {
        var buffer = LogBuffer()
        buffer.append(["2026-11-05T21:46:46.430Z ERROR 1 --- [app] [main] c.e.App : falló"])
        buffer.append(["java.lang.RuntimeException: x", "\tat c.e.App.main(App.java:3)"])
        #expect(buffer.entries.count == 1)
        #expect(buffer.entries[0].details == ["java.lang.RuntimeException: x", "\tat c.e.App.main(App.java:3)"])
    }

    @Test func elBuferDescartaLasEntradasMasViejasAlPasarseDeLaCapacidad() {
        var buffer = LogBuffer(capacity: 5)
        buffer.append((1...4).map { "2026-11-05T21:46:4\($0).000Z  INFO 1 --- [app] [main] c.e.App : línea \($0)" })
        buffer.append(["2026-11-05T21:46:50.000Z ERROR 1 --- [app] [main] c.e.App : falló", "java.lang.RuntimeException: x", "\tat a.B.c(B.java:1)"])
        #expect(buffer.lineCount <= 5)
        #expect(buffer.entries.first?.text.hasSuffix("línea 3") == true)
        #expect(buffer.entries.last?.level == .error)
        let ids = buffer.entries.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func unaEntradaGiganteSeRecortaALaCapacidad() {
        var buffer = LogBuffer(capacity: 10)
        buffer.append(["2026-11-05T21:46:50.000Z ERROR 1 --- [app] [main] c.e.App : falló"] + (1...50).map { "\tat a.B.c\($0)(B.java:1)" })
        #expect(buffer.lineCount == 10)
        #expect(buffer.entries[0].details.count == 9)
    }

    @Test func filtraPorNivelMinimoYBuscaEnElTextoYElStackTrace() throws {
        var buffer = LogBuffer()
        buffer.append(try fixture("spring-boot"))

        #expect(buffer.filtered(minimumLevel: nil, query: "").count == buffer.entries.count)
        #expect(buffer.filtered(minimumLevel: .error, query: "").map(\.level) == [.error, .error])
        #expect(buffer.filtered(minimumLevel: .warn, query: "").map(\.level) == [.warn, .error, .error])
        #expect(buffer.filtered(minimumLevel: .info, query: "").count == 6)
        #expect(buffer.filtered(minimumLevel: nil, query: "nullpointer").count == 1)
        #expect(buffer.filtered(minimumLevel: .info, query: "HIKARI").count == 1)
        #expect(buffer.filtered(minimumLevel: nil, query: "  ").count == buffer.entries.count)
    }
}
