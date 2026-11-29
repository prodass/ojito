import Foundation

public struct ServerHealth: Hashable, Sendable {
    public private(set) var snapshot: MetricsSnapshot?
    public private(set) var consecutiveFailures = 0
    public private(set) var firstFailureAt: Date?
    public private(set) var cpuHighSince: Date?

    public init() {}

    public mutating func recordSuccess(_ snapshot: MetricsSnapshot, thresholds: Thresholds) {
        self.snapshot = snapshot
        consecutiveFailures = 0
        firstFailureAt = nil
        guard let cpu = snapshot.cpuPercent else { return }
        cpuHighSince = cpu >= thresholds.cpuPercent ? (cpuHighSince ?? snapshot.timestamp) : nil
    }

    public mutating func recordFailure(at date: Date) {
        consecutiveFailures += 1
        firstFailureAt = firstFailureAt ?? date
    }

    public func status(thresholds: Thresholds, now: Date) -> ServerStatus {
        StatusEvaluator.evaluate(
            snapshot: snapshot,
            consecutiveFailures: consecutiveFailures,
            firstFailureAt: firstFailureAt,
            cpuHighSince: cpuHighSince,
            thresholds: thresholds,
            now: now)
    }
}
