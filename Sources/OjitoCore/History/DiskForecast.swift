import Foundation

public enum DiskForecast {
    public static let minimumSpan: TimeInterval = 6 * 60 * 60

    public static func daysUntilFull(_ points: [HistoryPoint]) -> Double? {
        guard let first = points.first, let last = points.last,
              last.date.timeIntervalSince(first.date) >= minimumSpan else { return nil }
        let perSecond = slope(points, origin: first.date)
        guard perSecond > 0 else { return nil }
        let remaining = max(0, 100 - last.value)
        return remaining / (perSecond * 86_400)
    }

    private static func slope(_ points: [HistoryPoint], origin: Date) -> Double {
        let count = Double(points.count)
        let xs = points.map { $0.date.timeIntervalSince(origin) }
        let meanX = xs.reduce(0, +) / count
        let meanY = points.reduce(0) { $0 + $1.value } / count
        var covariance = 0.0
        var variance = 0.0
        for (x, point) in zip(xs, points) {
            covariance += (x - meanX) * (point.value - meanY)
            variance += (x - meanX) * (x - meanX)
        }
        return variance == 0 ? 0 : covariance / variance
    }
}
