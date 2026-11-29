import Foundation
import Observation
import OjitoCore

@MainActor
@Observable
final class ServerLiveState {
    let id: UUID
    private(set) var status: ServerStatus = .unknown
    private(set) var snapshot: MetricsSnapshot?
    private(set) var lastUpdate: Date?
    private(set) var providerState: ProviderMachineState?
    private(set) var events: [ServerEvent] = []
    @ObservationIgnored private weak var monitor: ServerMonitor?
    @ObservationIgnored private var seriesCache: [SeriesKey: [ChartPoint]] = [:]

    private struct SeriesKey: Hashable {
        let range: HistoryRange
        let maxPoints: Int
    }

    init(id: UUID) {
        self.id = id
    }

    var canPowerOn: Bool {
        guard case .down = status else { return false }
        return providerState?.power == .off
    }

    func cpuSeries(range: HistoryRange, maxPoints: Int) -> [ChartPoint] {
        let key = SeriesKey(range: range, maxPoints: maxPoints)
        if let cached = seriesCache[key] { return cached }
        let series = Self.series(from: monitor?.cpuHistory(of: id) ?? [], range: range, maxPoints: maxPoints)
        seriesCache[key] = series
        return series
    }

    @discardableResult
    func sync(from monitor: ServerMonitor) -> Bool {
        if self.monitor !== monitor {
            self.monitor = monitor
            seriesCache = [:]
        }
        let nextStatus = monitor.status(of: id)
        if status != nextStatus { status = nextStatus }
        let nextProvider = monitor.providerStates[id]
        if providerState != nextProvider { providerState = nextProvider }
        let nextEvents = monitor.events[id] ?? []
        if events != nextEvents { events = nextEvents }
        let nextUpdate = monitor.lastUpdate[id]
        guard lastUpdate != nextUpdate else { return false }
        lastUpdate = nextUpdate
        snapshot = monitor.snapshots[id]
        seriesCache = [:]
        return true
    }

    private static func series(from history: [HistoryPoint], range: HistoryRange, maxPoints: Int) -> [ChartPoint] {
        guard let newest = history.last?.date else { return [] }
        let start = newest.addingTimeInterval(-range.duration)
        let points = history.lazy
            .filter { $0.date >= start }
            .map { ChartPoint(date: $0.date, value: $0.value) }
        return ChartPoint.downsampled(Array(points), window: range.duration, maxPoints: maxPoints)
    }
}
