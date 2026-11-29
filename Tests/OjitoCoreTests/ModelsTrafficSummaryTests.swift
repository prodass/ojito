import Foundation
import Testing
@testable import OjitoCore

@Suite("TrafficSummary contra el reloj")
struct ModelsTrafficSummaryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func summary(lastMinuteAgo seconds: TimeInterval, requests: Int = 12) -> TrafficSummary {
        TrafficSummary(access: .available, minutes: [
            .init(date: now - seconds - 60, requests: 3, serverErrors: 0),
            .init(date: now - seconds, requests: requests, serverErrors: 1),
        ])
    }

    @Test func traficoDeHaceTresHorasEsViejoYNoCuentaComoPedidosPorMinuto() {
        let old = summary(lastMinuteAgo: 3 * 3600)

        #expect(old.lastActivity == now - 3 * 3600)
        #expect(old.isStale(at: now))
        #expect(old.requestsPerMinute(at: now) == 0)
        #expect(old.window(ServerHealth.serverErrorWindow, endingAt: now) == (0, 0))
    }

    @Test func traficoDelUltimoMinutoEsActual() {
        let current = summary(lastMinuteAgo: 40)

        #expect(!current.isStale(at: now))
        #expect(current.requestsPerMinute(at: now) == 12)
    }

    @Test func sinPedidosRegistradosEsViejo() {
        let empty = TrafficSummary(access: .available)

        #expect(empty.lastActivity == nil)
        #expect(empty.isStale(at: now))
        #expect(empty.requestsPerMinute(at: now) == 0)
    }

    @Test func elUmbralDeViejoEsUnaHoraSinPedidos() {
        #expect(!summary(lastMinuteAgo: TrafficSummary.staleAfter - 60).isStale(at: now))
        #expect(summary(lastMinuteAgo: TrafficSummary.staleAfter + 60).isStale(at: now))
    }
}
