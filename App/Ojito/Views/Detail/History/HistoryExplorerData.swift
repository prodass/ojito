import SwiftUI
import OjitoCore

struct HistorySeries: Identifiable, Equatable {
    let id: String
    let name: String
    let color: Color
    var points: [ChartPoint]
    var stats: HistoryStats?
    var normal: Double?
    var breaks: [Date] = []

    func run(at date: Date) -> Int {
        breaks.firstIndex { $0 > date } ?? breaks.count
    }
}

struct HistoryStats: Equatable {
    let now: Double
    let minimum: Double
    let average: Double
    let maximum: Double
    let p95: Double

    init?(_ values: [Double]) {
        guard let last = values.last, let low = values.min(), let high = values.max() else { return nil }
        let sorted = values.sorted()
        now = last
        minimum = low
        maximum = high
        average = values.reduce(0, +) / Double(values.count)
        p95 = sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)]
    }
}

struct HistoryExplorerData: Equatable {
    var series: [HistorySeries] = []
    var window: ClosedRange<Date> = Date.now.addingTimeInterval(-900)...Date.now
    var metric: HistoryMetricChoice?
    var period: HistoryPeriod?
    var gaps: [HistoryStore.Gap] = []
    var isStoring = true

    var peak: Double { series.flatMap { $0.points.map(\.value) }.max() ?? 0 }
    var isEmpty: Bool { series.allSatisfy { $0.points.isEmpty } }

    static let maxPoints = 300

    @MainActor
    static func load(_ store: MonitorStore, serverID: UUID, metric: HistoryMetricChoice, period: HistoryPeriod, mount: String?) async -> HistoryExplorerData {
        if let range = period.storedRange {
            return await loadStored(store, serverID: serverID, metric: metric, period: period, range: range, mount: mount)
        }
        let now = Date.now
        let window = now.addingTimeInterval(-period.duration)...now
        let gaps = await store.storedGaps(for: serverID, within: window)
        let breaks = gaps.map(\.end).sorted()
        var series: [HistorySeries] = []
        if metric == .disk {
            let history = await store.diskHistory(of: serverID)
            if let mount, let points = history[mount] {
                series.append(build(id: mount, name: mount, color: Theme.Colors.disk, raw: points, baseline: points, window: window,
                                    period: period, breaks: breaks))
            }
        } else {
            for entry in metric.coreMetrics {
                let baseline = await store.series(entry.metric, for: serverID, range: .hours24)
                let raw = period == .minutes15 ? await store.series(entry.metric, for: serverID, range: .minutes15) : baseline
                series.append(build(id: entry.name, name: entry.name, color: entry.color, raw: raw, baseline: baseline, window: window,
                                    period: period, breaks: breaks))
            }
        }
        return HistoryExplorerData(series: series, window: window, metric: metric, period: period,
                                   gaps: spanned(gaps, over: series.first?.points ?? []))
    }

    @MainActor
    private static func loadStored(_ store: MonitorStore, serverID: UUID, metric: HistoryMetricChoice, period: HistoryPeriod,
                                   range: HistoryStore.Range, mount: String?) async -> HistoryExplorerData {
        let entries: [(kind: HistoryStore.Kind, name: String, color: Color)] = if metric == .disk {
            mount.map { [(.disk, $0, Theme.Colors.disk)] } ?? []
        } else {
            metric.coreMetrics.map { ($0.metric.storedKind, $0.name, $0.color) }
        }
        let stored = await store.storedHistory(entries.map(\.kind), subject: metric == .disk ? mount ?? "" : "", for: serverID, range: range)
        let now = Date.now
        let window = now.addingTimeInterval(-range.duration)...now
        let gaps = stored.gaps.filter { $0.end > window.lowerBound && $0.start < window.upperBound }
        let breaks = gaps.map(\.end).sorted()
        let series = entries.map { entry in
            let points = stored.series[entry.kind] ?? []
            return HistorySeries(id: entry.name, name: entry.name, color: entry.color, points: points.map(ChartPoint.init),
                                 stats: HistoryStats(points.map(\.value)), normal: nil, breaks: breaks)
        }
        return HistoryExplorerData(series: series, window: window, metric: metric, period: period,
                                   gaps: spanned(gaps, over: series.first?.points ?? []), isStoring: stored.isStoring)
    }

    private static func spanned(_ gaps: [HistoryStore.Gap], over points: [ChartPoint]) -> [HistoryStore.Gap] {
        gaps.map { gap in
            HistoryStore.Gap(start: points.last { $0.date <= gap.start }?.date ?? gap.start,
                             end: points.first { $0.date >= gap.end }?.date ?? gap.end,
                             reason: gap.reason)
        }
    }

    private static func build(id: String, name: String, color: Color, raw: [HistoryPoint], baseline: [HistoryPoint],
                              window: ClosedRange<Date>, period: HistoryPeriod, breaks: [Date]) -> HistorySeries {
        let visible = raw.filter { $0.date >= window.lowerBound }
        let points = ChartPoint.downsampled(visible.map(ChartPoint.init), window: period.duration, maxPoints: maxPoints)
        return HistorySeries(id: id, name: name, color: color, points: points, stats: HistoryStats(visible.map(\.value)),
                             normal: VitalBaseline.normal(of: baseline), breaks: breaks)
    }
}
