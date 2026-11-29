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
        #expect(await historial.series(.cpu, server: servidor, range: .minutes15, now: fecha + 120) == Array(dia.suffix(3)))
        let disco = await historial.diskHistory(server: servidor, now: fecha + 120)
        #expect(disco["/srv"] == [
            .init(date: fecha - 600, value: 20), .init(date: fecha, value: 25), .init(date: fecha + 120, value: 25),
        ])
    }

    @Test func losQuinceMinutosCompletanConLoGuardadoLoQueTodaviaNoMidioLaApp() async {
        let servidor = UUID()
        let arranque = Date(timeIntervalSince1970: 1_800_000_000)
        let historial = MetricsHistory()
        let guardados = stride(from: 16, through: 2, by: -2).map { minutos in
            HistoryPoint(date: arranque - Double(minutos * 60), value: Double(minutos))
        }
        await historial.preload([.init(kind: .cpu): guardados], server: servidor)
        await historial.record(muestraHistorial(servidor, arranque, cpu: 50), sections: [.core])
        await historial.record(muestraHistorial(servidor, arranque + 5, cpu: 55), sections: [.core])

        let recientes = await historial.series(.cpu, server: servidor, range: .minutes15, now: arranque + 5)

        #expect(recientes == [
            .init(date: arranque - 14 * 60, value: 14), .init(date: arranque - 12 * 60, value: 12),
            .init(date: arranque - 10 * 60, value: 10), .init(date: arranque - 8 * 60, value: 8),
            .init(date: arranque - 6 * 60, value: 6), .init(date: arranque - 4 * 60, value: 4),
            .init(date: arranque - 2 * 60, value: 2),
            .init(date: arranque, value: 50), .init(date: arranque + 5, value: 55),
        ])
    }

    @Test func losQuinceMinutosSinNadaGuardadoSiguenSiendoSoloLoMedido() async {
        let servidor = UUID()
        let arranque = Date(timeIntervalSince1970: 1_800_000_000)
        let historial = MetricsHistory()
        await historial.record(muestraHistorial(servidor, arranque, cpu: 50), sections: [.core])
        await historial.record(muestraHistorial(servidor, arranque + 5, cpu: 55), sections: [.core])

        #expect(await historial.series(.cpu, server: servidor, range: .minutes15, now: arranque + 5) == [
            .init(date: arranque, value: 50), .init(date: arranque + 5, value: 55),
        ])
    }
}
