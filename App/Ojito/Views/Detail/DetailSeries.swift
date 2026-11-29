import Foundation
import OjitoCore

struct DetailSeries: Equatable {
    var cpu: [ChartPoint] = []
    var memory: [ChartPoint] = []
    var rx: [ChartPoint] = []
    var tx: [ChartPoint] = []

    static let maxPoints = 300
    static let sparkPoints = 40

    @MainActor
    static func load(_ store: MonitorStore, serverID: UUID, range: HistoryRange, maxPoints: Int = maxPoints) async -> DetailSeries {
        let coreRange = range.coreRange
        async let cpu = store.series(.cpu, for: serverID, range: coreRange)
        async let memory = store.series(.memory, for: serverID, range: coreRange)
        async let rx = store.series(.networkRx, for: serverID, range: coreRange)
        async let tx = store.series(.networkTx, for: serverID, range: coreRange)
        let raw = await [cpu, memory, rx, tx]
        let end = raw.compactMap(\.last?.date).max() ?? .now
        let window = end.addingTimeInterval(-range.duration)...end
        let fills: [(seed: Double, amplitude: (Double) -> Double)] = [
            (1, { _ in 9 }), (2, { _ in 2.5 }), (3, { $0 * 0.25 }), (4, { $0 * 0.25 }),
        ]
        let series = zip(raw, fills).map { points, fill in
            let chart = points.map { ChartPoint(date: $0.date, value: $0.value) }
            let filled = store.isDemo
                ? PrototypeData.backfill(chart, window: window, seed: fill.seed, amplitude: fill.amplitude(chart.first?.value ?? 0))
                : chart
            return ChartPoint.downsampled(filled, window: range.duration, maxPoints: maxPoints)
        }
        return DetailSeries(cpu: series[0], memory: series[1], rx: series[2], tx: series[3])
    }
}

extension HistoryRange {
    static let chartRanges: [HistoryRange] = [.fifteenMinutes, .oneHour, .oneDay]

    var coreRange: OjitoCore.HistoryRange {
        switch self {
        case .fifteenMinutes: .minutes15
        case .oneHour: .hour1
        case .oneDay, .sevenDays: .hours24
        }
    }
}
