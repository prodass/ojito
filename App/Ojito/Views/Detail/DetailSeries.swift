import Foundation
import OjitoCore

struct DetailSeries: Equatable {
    var cpu: [ChartPoint] = []
    var memory: [ChartPoint] = []
    var rx: [ChartPoint] = []
    var tx: [ChartPoint] = []
    var loadPerCore: [ChartPoint] = []
    var disks: [String: [ChartPoint]] = [:]
    var dockerCPU: [ChartPoint] = []
    var dockerMemory: [ChartPoint] = []

    static let maxPoints = 300
    static let sparkPoints = 40

    @MainActor
    static func load(_ store: MonitorStore, serverID: UUID, range: HistoryRange, cores: Int?) async -> DetailSeries {
        let coreRange = range.coreRange
        async let cpu = store.series(.cpu, for: serverID, range: coreRange)
        async let memory = store.series(.memory, for: serverID, range: coreRange)
        async let rx = store.series(.networkRx, for: serverID, range: coreRange)
        async let tx = store.series(.networkTx, for: serverID, range: coreRange)
        async let load = store.series(.load, for: serverID, range: coreRange)
        async let dockerCPU = store.series(.dockerCPU, for: serverID, range: .minutes15)
        async let dockerMemory = store.series(.dockerMemory, for: serverID, range: .minutes15)
        async let disks = DiskSeries.load(store, serverID: serverID)
        let chart = { (points: [HistoryPoint]) in ChartPoint.downsampled(points.map(ChartPoint.init), window: range.duration, maxPoints: maxPoints) }
        let spark = { (points: [HistoryPoint]) in
            ChartPoint.downsampled(points.map(ChartPoint.init), window: OjitoCore.HistoryRange.minutes15.duration, maxPoints: sparkPoints)
        }
        let perCore = await load.map { HistoryPoint(date: $0.date, value: min(100, $0.value / Double(max(cores ?? 1, 1)) * 100)) }
        return await DetailSeries(
            cpu: chart(cpu), memory: chart(memory), rx: chart(rx), tx: chart(tx),
            loadPerCore: cores == nil ? [] : chart(perCore),
            disks: disks, dockerCPU: spark(dockerCPU), dockerMemory: spark(dockerMemory))
    }
}

enum DiskSeries {
    @MainActor
    static func load(_ store: MonitorStore, serverID: UUID) async -> [String: [ChartPoint]] {
        await store.diskHistory(of: serverID).mapValues { points in
            ChartPoint.downsampled(points.map(ChartPoint.init), window: OjitoCore.HistoryRange.hours24.duration, maxPoints: DetailSeries.maxPoints)
        }
    }

    static func footnote(_ points: [ChartPoint]) -> String {
        guard let first = points.first, let last = points.last else { return "sin historial todavía" }
        let span = spanText(last.date.timeIntervalSince(first.date))
        guard let days = DiskForecast.daysUntilFull(points.map(HistoryPoint.init)) else { return "últimas \(span)" }
        return "últimas \(span) · \(fillText(days))"
    }

    static func spanText(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(max(minutes, 1)) min" }
        return "\(min(24, Int((seconds / 3_600).rounded()))) h"
    }

    static func fillText(_ days: Double) -> String {
        if days < 1 { return "se llena en menos de 1 día" }
        if days > 365 { return "se llena en más de un año" }
        let rounded = Int(days.rounded())
        return rounded == 1 ? "se llena en ~1 día" : "se llena en ~\(rounded) días"
    }
}

struct ContainerTrend: Equatable {
    var cpu: [Double]
    var lastMemory: UInt64?

    static let sparkPoints = 30

    @MainActor
    static func load(_ store: MonitorStore, serverID: UUID) async -> [String: ContainerTrend] {
        await store.containerHistory(of: serverID).mapValues { history in
            let cpu = ChartPoint.downsampled(history.cpu.map(ChartPoint.init), window: OjitoCore.HistoryRange.minutes15.duration, maxPoints: sparkPoints)
            return ContainerTrend(cpu: cpu.map(\.value), lastMemory: history.memory.last.map { UInt64($0.value) })
        }
    }
}

extension ChartPoint {
    init(_ point: HistoryPoint) {
        self.init(date: point.date, value: point.value)
    }
}

extension HistoryPoint {
    init(_ point: ChartPoint) {
        self.init(date: point.date, value: point.value)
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
