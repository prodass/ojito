import Foundation

public enum HistoryMetric: Sendable, CaseIterable {
    case cpu, memory, networkRx, networkTx

    func value(in snapshot: MetricsSnapshot) -> Double? {
        switch self {
        case .cpu: snapshot.cpuPercent
        case .memory: snapshot.memory.percent
        case .networkRx: snapshot.network?.rxBytesPerSecond
        case .networkTx: snapshot.network?.txBytesPerSecond
        }
    }
}

public enum HistoryRange: Sendable, CaseIterable {
    case minutes15, hour1, hours24

    public var duration: TimeInterval {
        switch self {
        case .minutes15: 15 * 60
        case .hour1: 60 * 60
        case .hours24: 24 * 60 * 60
        }
    }
}

public struct HistoryPoint: Hashable, Sendable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date; self.value = value
    }
}

public actor MetricsHistory {
    static let finePointLimit = 450
    static let minutePointLimit = 24 * 60

    private var tracks: [UUID: [HistoryMetric: Track]] = [:]

    public init() {}

    public func record(_ snapshot: MetricsSnapshot) {
        for metric in HistoryMetric.allCases {
            guard let value = metric.value(in: snapshot) else { continue }
            tracks[snapshot.serverID, default: [:]][metric, default: Track()]
                .append(HistoryPoint(date: snapshot.timestamp, value: value))
        }
    }

    public func series(_ metric: HistoryMetric, server: UUID, range: HistoryRange, now: Date = .now) -> [HistoryPoint] {
        tracks[server]?[metric]?.series(range, now: now) ?? []
    }

    public func cpuSparkline(server: UUID, now: Date) -> [HistoryPoint] {
        tracks[server]?[.cpu]?.sparkline(now: now) ?? []
    }

    public func forget(_ id: UUID) {
        tracks[id] = nil
    }
}

struct Track {
    struct Bucket {
        var minute: Int
        var sum: Double
        var count: Int

        var point: HistoryPoint {
            HistoryPoint(date: Date(timeIntervalSince1970: Double(minute) * 60), value: sum / Double(count))
        }
    }

    var fine = RingBuffer(capacity: MetricsHistory.finePointLimit)
    var minutes = RingBuffer(capacity: MetricsHistory.minutePointLimit)
    var bucket: Bucket?

    func series(_ range: HistoryRange, now: Date) -> [HistoryPoint] {
        let cutoff = now - range.duration
        let points = range == .minutes15 ? fine.elements : minutes.elements + [bucket?.point].compactMap { $0 }
        return points.filter { $0.date > cutoff }
    }

    func sparkline(now: Date) -> [HistoryPoint] {
        let recent = series(.minutes15, now: now)
        let coarse = series(.hours24, now: now)
        guard let firstFine = recent.first?.date else { return coarse }
        return coarse.filter { $0.date.addingTimeInterval(60) <= firstFine } + recent
    }

    mutating func append(_ point: HistoryPoint) {
        fine.append(point)
        let minute = Int((point.date.timeIntervalSince1970 / 60).rounded(.down))
        if let current = bucket, current.minute == minute {
            bucket?.sum += point.value
            bucket?.count += 1
            return
        }
        if let current = bucket { minutes.append(current.point) }
        bucket = Bucket(minute: minute, sum: point.value, count: 1)
    }
}

struct RingBuffer {
    private var storage: [HistoryPoint] = []
    private var head = 0
    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    mutating func append(_ point: HistoryPoint) {
        if storage.count < capacity {
            storage.append(point)
        } else {
            storage[head] = point
            head = (head + 1) % capacity
        }
    }

    var elements: [HistoryPoint] {
        Array(storage[head...] + storage[..<head])
    }
}
