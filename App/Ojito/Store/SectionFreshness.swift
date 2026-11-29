import Foundation

struct SectionFreshness: Hashable {
    let receivedAt: Date
    let staleAt: Date?

    init(receivedAt: Date, cadence: Duration?) {
        self.receivedAt = receivedAt
        staleAt = cadence.map { receivedAt.addingTimeInterval($0.timeInterval * 2) }
    }

    func isStale(at now: Date) -> Bool {
        staleAt.map { now > $0 } ?? false
    }

    func age(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(receivedAt))
    }
}
