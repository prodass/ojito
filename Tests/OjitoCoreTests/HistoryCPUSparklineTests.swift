import Foundation
import Testing
@testable import OjitoCore

@Suite("CPUSparkline")
struct HistoryCPUSparklineTests {
    let start = Date(timeIntervalSince1970: 6_000_000)

    @Test func vacioNoTienePuntos() {
        var sparkline = CPUSparkline()
        #expect(sparkline.points().isEmpty)
    }

    @Test func juntaMinutosViejosConLosUltimosQuinceMinutosFinos() {
        var sparkline = CPUSparkline()
        for minute in 0..<30 {
            sparkline.append(HistoryPoint(date: start + Double(minute) * 60, value: Double(minute)))
        }

        let points = sparkline.points()

        let fineCutoff = start + 29 * 60 - 15 * 60
        #expect(points.filter { $0.date > fineCutoff }.map(\.value) == (15..<30).map(Double.init))
        #expect(points.filter { $0.date <= fineCutoff }.map(\.value) == (0..<15).map(Double.init))
        #expect(points.map(\.date) == points.map(\.date).sorted())
    }

    @Test func agregarUnPuntoInvalidaLoCalculado() {
        var sparkline = CPUSparkline()
        sparkline.append(HistoryPoint(date: start, value: 10))
        #expect(sparkline.points().map(\.value) == [10])

        sparkline.append(HistoryPoint(date: start + 5, value: 20))

        #expect(sparkline.points().map(\.value) == [10, 20])
    }
}
