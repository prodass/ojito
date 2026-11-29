import Foundation

public struct CPUSparkline: Sendable {
    private var track = Track()
    private var latest: Date?
    private var cached: [HistoryPoint]?

    public init() {}

    public mutating func append(_ point: HistoryPoint) {
        track.append(point)
        latest = point.date
        cached = nil
    }

    public mutating func points() -> [HistoryPoint] {
        if let cached { return cached }
        let points = latest.map(track.sparkline(now:)) ?? []
        cached = points
        return points
    }
}
