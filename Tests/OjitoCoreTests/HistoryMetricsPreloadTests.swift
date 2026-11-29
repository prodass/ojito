import Foundation
import Testing
import OjitoCore

@Suite("MetricsHistory: precarga")
struct HistoryMetricsPreloadTests {
    @Test func anteponeSoloDatosAnterioresSinRepetirNiDesordenarMinutos() async {
        let servidor = UUID()
        let fecha = Date(timeIntervalSince1970: 1_800_000_000)
        let historial = MetricsHistory()
        await historial.record(muestraHistorial(servidor, fecha, cpu: 60), sections: [.core, .disk])
        await historial.record(muestraHistorial(servidor, fecha + 120, cpu: 70), sections: [.core, .disk])
        let puntos: [HistoryStore.SeriesKey: [HistoryPoint]] = [
            .init(kind: .cpu): [
                .init(date: fecha, value: 999),
                .init(date: fecha - 120, value: 30),
                .init(date: fecha - 5 * 3600, value: 20),
                .init(date: fecha + 60, value: 999),
                .init(date: fecha - 23 * 3600, value: 10),
                .init(date: fecha - 25 * 3600, value: 1),
            ],
            .init(kind: .disk, subject: "/srv"): [
                .init(date: fecha, value: 999),
                .init(date: fecha - 600, value: 20),
            ],
        ]
        await historial.preload(puntos, server: servidor)
        await historial.preload(puntos, server: servidor)

        let dia = await historial.series(.cpu, server: servidor, range: .hours24, now: fecha + 120)
        #expect(dia == [
            .init(date: fecha - 23 * 3600, value: 10), .init(date: fecha - 5 * 3600, value: 20),
            .init(date: fecha - 120, value: 30), .init(date: fecha, value: 60), .init(date: fecha + 120, value: 70),
        ])
        #expect(await historial.series(.cpu, server: servidor, range: .hours6, now: fecha + 120) == Array(dia.dropFirst()))
        #expect(await historial.series(.cpu, server: servidor, range: .minutes15, now: fecha + 120) == Array(dia.suffix(2)))
        let disco = await historial.diskHistory(server: servidor, now: fecha + 120)
        #expect(disco["/srv"] == [
            .init(date: fecha - 600, value: 20), .init(date: fecha, value: 25), .init(date: fecha + 120, value: 25),
        ])
    }
}
