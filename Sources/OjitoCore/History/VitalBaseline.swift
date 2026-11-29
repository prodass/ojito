import Foundation

public enum VitalBaseline {
    public enum Level: Sendable, Equatable {
        case holgado, exigido, alLimite
    }

    public enum Comparison: Sendable, Equatable {
        case above, usual, below
    }

    public static let minimumSpan: TimeInterval = 30 * 60
    public static let relaxedFraction = 0.75
    public static let relativeTolerance = 0.2

    public static func normal(of points: [HistoryPoint]) -> Double? {
        guard let first = points.first, let last = points.last,
              last.date.timeIntervalSince(first.date) >= minimumSpan else { return nil }
        let sorted = points.map(\.value).sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    public static func level(of value: Double, threshold: Double) -> Level {
        if value >= threshold { return .alLimite }
        if value >= threshold * relaxedFraction { return .exigido }
        return .holgado
    }

    public static func comparison(of value: Double, normal: Double, floor: Double) -> Comparison {
        let tolerance = max(abs(normal) * relativeTolerance, floor)
        if value > normal + tolerance { return .above }
        if value < normal - tolerance { return .below }
        return .usual
    }
}
