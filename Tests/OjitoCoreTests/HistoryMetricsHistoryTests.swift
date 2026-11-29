import Foundation
import Testing
@testable import OjitoCore

@Suite("MetricsHistory")
struct HistoryMetricsHistoryTests {
    let server = UUID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func snapshot(at date: Date, cpu: Double?, memPct: Double = 50, rx: Double? = 10, tx: Double = 20) -> MetricsSnapshot {
        MetricsSnapshot(
            serverID: server, timestamp: date, cpuPercent: cpu,
            load: LoadAverage(one: 0, five: 0, fifteen: 0),
            memory: MemoryUsage(usedBytes: UInt64(memPct * 10), totalBytes: 1000),
            swap: MemoryUsage(usedBytes: 0, totalBytes: 0),
            disks: [], network: rx.map { NetworkRate(rxBytesPerSecond: $0, txBytesPerSecond: tx) },
            uptime: 0, osName: nil, containers: nil, services: [])
    }

    @Test func quinceMinutosDevuelvePuntosALaResolucionDeLlegada() async {
        let history = MetricsHistory()
        for i in 0..<5 {
            await history.record(snapshot(at: start + Double(i * 2), cpu: Double(i)))
        }
        let points = await history.series(.cpu, server: server, range: .minutes15, now: start + 8)

        #expect(points == (0..<5).map { HistoryPoint(date: start + Double($0 * 2), value: Double($0)) })
    }

    @Test func cadaMetricaTieneSuSerie() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, cpu: 5, memPct: 40, rx: 100, tx: 200))
        let now = start + 1

        #expect(await history.series(.memory, server: server, range: .minutes15, now: now) == [HistoryPoint(date: start, value: 40)])
        #expect(await history.series(.networkRx, server: server, range: .minutes15, now: now) == [HistoryPoint(date: start, value: 100)])
        #expect(await history.series(.networkTx, server: server, range: .minutes15, now: now) == [HistoryPoint(date: start, value: 200)])
    }

    @Test func valoresNilNoSeGuardan() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, cpu: nil, rx: nil))
        await history.record(snapshot(at: start + 2, cpu: 7))

        #expect(await history.series(.cpu, server: server, range: .minutes15, now: start + 2) == [HistoryPoint(date: start + 2, value: 7)])
        #expect(await history.series(.memory, server: server, range: .minutes15, now: start + 2).count == 2)
    }

    @Test func quinceMinutosRecortaLoViejoYNoPasaDe450Puntos() async {
        let history = MetricsHistory()
        for i in 0..<600 {
            await history.record(snapshot(at: start + Double(i), cpu: Double(i)))
        }
        let now = start + 599
        let points = await history.series(.cpu, server: server, range: .minutes15, now: now)

        let fine = points.filter { $0.date >= start + 150 }
        #expect(fine.count == 450)
        #expect(fine.first?.value == 150)
        #expect(points.last?.value == 599)
        #expect(points.dropLast(450).allSatisfy { $0.date.addingTimeInterval(60) <= start + 150 })

        let later = await history.series(.cpu, server: server, range: .minutes15, now: now + 15 * 60 - 10)
        #expect(later.map(\.value) == (590..<600).map(Double.init))
    }

    @Test func horaPromediaPorMinuto() async {
        let history = MetricsHistory()
        for i in 0..<180 {
            await history.record(snapshot(at: start + Double(i), cpu: Double(i / 60 * 10 + i % 2)))
        }
        let points = await history.series(.cpu, server: server, range: .hour1, now: start + 179)

        #expect(points == [
            HistoryPoint(date: start, value: 0.5),
            HistoryPoint(date: start + 60, value: 10.5),
            HistoryPoint(date: start + 120, value: 20.5),
        ])
    }

    @Test func horaRecortaMinutosFueraDeRango() async {
        let history = MetricsHistory()
        for minute in 0..<90 {
            await history.record(snapshot(at: start + Double(minute * 60), cpu: Double(minute)))
        }
        let now = start + 89 * 60
        let hour = await history.series(.cpu, server: server, range: .hour1, now: now)
        let day = await history.series(.cpu, server: server, range: .hours24, now: now)

        #expect(hour.map(\.value) == (30..<90).map(Double.init))
        #expect(day.count == 90)
    }

    @Test func seisHorasRecortaMinutosFueraDeRango() async {
        let history = MetricsHistory()
        for minute in 0..<500 {
            await history.record(snapshot(at: start + Double(minute * 60), cpu: Double(minute)))
        }
        let now = start + 499 * 60
        let six = await history.series(.cpu, server: server, range: .hours6, now: now)

        #expect(HistoryRange.hours6.duration == 6 * 60 * 60)
        #expect(six.map(\.value) == (140..<500).map(Double.init))
    }

    @Test func veinticuatroHorasNoPasaDe1440Puntos() async {
        let history = MetricsHistory()
        for minute in 0..<1500 {
            await history.record(snapshot(at: start + Double(minute * 60), cpu: 1))
        }
        let day = await history.series(.cpu, server: server, range: .hours24, now: start + 1499 * 60)

        #expect(day.count == 1440)
        #expect(day.first?.date == start + 60 * 60)
    }

    @Test func servidorDesconocidoNoTienePuntos() async {
        let history = MetricsHistory()
        #expect(await history.series(.cpu, server: UUID(), range: .hours24).isEmpty)
    }

    @Test func forgetBorraElHistorial() async {
        let history = MetricsHistory()
        await history.record(snapshot(at: start, cpu: 1))
        await history.forget(server)

        #expect(await history.series(.cpu, server: server, range: .minutes15, now: start).isEmpty)
    }
}
