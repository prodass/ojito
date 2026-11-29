import Foundation

public struct ServerEvent: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case alert(AttentionReason)
        case outage
        case restart(container: String, count: Int)
    }

    public var id: Int
    public var kind: Kind
    public var start: Date
    public var end: Date?

    public init(kind: Kind, start: Date, end: Date? = nil) {
        id = 0
        self.kind = kind
        self.start = start
        self.end = end
    }

    public var isOpen: Bool {
        end == nil && openKey != nil
    }

    public var duration: TimeInterval? {
        end.map { $0.timeIntervalSince(start) }
    }

    var openKey: String? {
        switch kind {
        case .alert(let reason): reason.alertKey
        case .outage: "down"
        case .restart: nil
        }
    }
}

public struct EventLog: Hashable, Sendable {
    public static let capacity = 200

    public private(set) var events: [ServerEvent] = []
    private var restartCounts: [String: Int] = [:]
    private var nextID = 0

    public init() {}

    public mutating func record(_ event: AlertEvent, at date: Date) {
        switch event {
        case .raised(_, let reason): open(.alert(reason), at: date)
        case .resolved(_, let reason): close(key: reason.alertKey, at: date)
        case .serverDown: open(.outage, at: date)
        case .serverRecovered: close(key: "down", at: date)
        }
    }

    public mutating func recordRestarts(_ containers: [ContainerInfo], at date: Date) {
        var counts: [String: Int] = [:]
        for container in containers {
            guard let count = container.restartCount else { continue }
            counts[container.id] = count
            guard let previous = restartCounts[container.id], count > previous else { continue }
            let start = min(container.startedAt ?? date, date)
            append(ServerEvent(kind: .restart(container: container.name, count: count - previous), start: start))
        }
        restartCounts = counts
    }

    public mutating func append(_ event: ServerEvent) {
        var event = event
        event.id = nextID
        nextID += 1
        events.append(event)
        guard events.count > Self.capacity else { return }
        events.remove(at: events.firstIndex { !$0.isOpen } ?? 0)
    }

    public func openSince(_ reason: AttentionReason) -> Date? {
        openIndex(key: reason.alertKey).map { events[$0].start }
    }

    private mutating func open(_ kind: ServerEvent.Kind, at date: Date) {
        let event = ServerEvent(kind: kind, start: date)
        guard let key = event.openKey, openIndex(key: key) == nil else { return }
        append(event)
    }

    private mutating func close(key: String, at date: Date) {
        guard let index = openIndex(key: key) else { return }
        events[index].end = date
    }

    private func openIndex(key: String) -> Int? {
        events.lastIndex { $0.isOpen && $0.openKey == key }
    }
}

extension Sequence where Element == ServerEvent {
    public func restarts(of container: String, since date: Date) -> Int {
        reduce(0) { total, event in
            guard case .restart(let name, let count) = event.kind, name == container, event.start >= date else { return total }
            return total + count
        }
    }
}
