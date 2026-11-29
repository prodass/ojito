import Foundation

public struct MonitorSeed: Sendable {
    public var snapshots: [MetricsSnapshot]
    public var events: [ServerEvent]

    public init(snapshots: [MetricsSnapshot] = [], events: [ServerEvent] = []) {
        self.snapshots = snapshots
        self.events = events
    }
}
