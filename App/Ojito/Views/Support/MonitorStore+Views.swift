import Foundation
import OjitoCore

extension MonitorStore {
    func server(_ id: UUID) -> ServerConfig? {
        servers.first { $0.id == id }
    }

    var latestUpdate: Date? {
        lastUpdate.values.max()
    }

    func cpuSeries(for id: UUID, range: HistoryRange, maxPoints: Int) -> [ChartPoint] {
        let history = cpuHistory[id] ?? []
        guard let newest = history.last?.date else { return [] }
        let start = newest.addingTimeInterval(-range.duration)
        let points = history.lazy
            .filter { $0.date >= start }
            .map { ChartPoint(date: $0.date, value: $0.value) }
        return ChartPoint.downsampled(Array(points), window: range.duration, maxPoints: maxPoints)
    }

    func reconnect() {
        stop()
        start()
    }
}

enum HistoryRange: CaseIterable, Identifiable, Hashable {
    case fifteenMinutes, oneHour, oneDay, sevenDays

    var id: Self { self }

    var label: String {
        switch self {
        case .fifteenMinutes: "15 min"
        case .oneHour: "1 h"
        case .oneDay: "24 h"
        case .sevenDays: "7 d"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .fifteenMinutes: 15 * 60
        case .oneHour: 3_600
        case .oneDay: 86_400
        case .sevenDays: 7 * 86_400
        }
    }

    var isAvailable: Bool { self != .sevenDays }
}

struct ChartPoint: Identifiable, Hashable {
    var date: Date
    var value: Double
    var id: Date { date }

    static func downsampled(_ points: [ChartPoint], window: TimeInterval, maxPoints: Int) -> [ChartPoint] {
        guard points.count > maxPoints, maxPoints > 0 else { return points }
        let bucket = window / Double(maxPoints)
        var result: [ChartPoint] = []
        result.reserveCapacity(maxPoints + 1)
        var currentKey: Int?
        var sum = 0.0
        var count = 0
        var lastDate = Date.distantPast
        for point in points {
            let key = Int(point.date.timeIntervalSinceReferenceDate / bucket)
            if key != currentKey, count > 0 {
                result.append(ChartPoint(date: lastDate, value: sum / Double(count)))
                sum = 0
                count = 0
            }
            currentKey = key
            sum += point.value
            count += 1
            lastDate = point.date
        }
        if count > 0, let last = points.last {
            result.append(ChartPoint(date: last.date, value: last.value))
        }
        return result
    }

    static func flat(_ value: Double, endingAt end: Date, window: TimeInterval) -> [ChartPoint] {
        [ChartPoint(date: end.addingTimeInterval(-window), value: value), ChartPoint(date: end, value: value)]
    }
}
