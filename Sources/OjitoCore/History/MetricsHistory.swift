import Foundation

public enum HistoryMetric: Sendable, CaseIterable {
    case cpu, memory, networkRx, networkTx, load, dockerCPU, dockerMemory

    var section: MetricSection {
        switch self {
        case .cpu, .memory, .networkRx, .networkTx, .load: .core
        case .dockerCPU, .dockerMemory: .stats
        }
    }

    func value(in snapshot: MetricsSnapshot) -> Double? {
        switch self {
        case .cpu: snapshot.cpuPercent
        case .memory: snapshot.memory.percent
        case .networkRx: snapshot.network?.rxBytesPerSecond
        case .networkTx: snapshot.network?.txBytesPerSecond
        case .load: snapshot.load.one
        case .dockerCPU: snapshot.dockerCPUPercentOfServer
        case .dockerMemory: snapshot.dockerMemoryBytes
        }
    }
}

extension MetricsSnapshot {
    public var dockerCPUPercentOfServer: Double? {
        guard let cores = cpuCores, cores > 0 else { return nil }
        let values = (containers ?? []).compactMap(\.cpuPercent)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(cores)
    }

    public var dockerMemoryBytes: Double? {
        let values = (containers ?? []).compactMap(\.memoryBytes)
        return values.isEmpty ? nil : Double(values.reduce(0, +))
    }
}

public struct ContainerHistory: Hashable, Sendable {
    public var cpu: [HistoryPoint]
    public var memory: [HistoryPoint]

    public init(cpu: [HistoryPoint] = [], memory: [HistoryPoint] = []) {
        self.cpu = cpu
        self.memory = memory
    }
}

public enum HistoryRange: Sendable, CaseIterable {
    case minutes15, hour1, hours6, hours24

    public var duration: TimeInterval {
        switch self {
        case .minutes15: 15 * 60
        case .hour1: 60 * 60
        case .hours6: 6 * 60 * 60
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

    private struct ContainerTrack {
        var cpu = RingBuffer(capacity: MetricsHistory.finePointLimit)
        var memory = RingBuffer(capacity: MetricsHistory.finePointLimit)
    }

    private var tracks: [UUID: [HistoryMetric: Track]] = [:]
    private var containers: [UUID: [String: ContainerTrack]] = [:]
    private var disks: [UUID: [String: Track]] = [:]

    public init() {}

    public func record(_ snapshot: MetricsSnapshot, sections: Set<MetricSection>? = nil) {
        let sections = sections ?? Set(snapshot.sectionDates.keys)
        let id = snapshot.serverID
        let date = snapshot.timestamp
        for metric in HistoryMetric.allCases where sections.contains(metric.section) {
            guard let value = metric.value(in: snapshot) else { continue }
            tracks[id, default: [:]][metric, default: Track()].append(HistoryPoint(date: date, value: value))
        }
        if sections.contains(.stats), let containers = snapshot.containers { recordContainers(containers, server: id, at: date) }
        if sections.contains(.disk) { recordDisks(snapshot.disks, server: id, at: date) }
    }

    public func preload(_ recent: [HistoryStore.SeriesKey: [HistoryPoint]], server: UUID) {
        for metric in HistoryMetric.allCases {
            let key = HistoryStore.SeriesKey(kind: .init(metric))
            guard let points = recent[key], !points.isEmpty else { continue }
            tracks[server, default: [:]][metric, default: Track()].preload(points)
        }
        for (key, points) in recent where key.kind == .disk && !points.isEmpty {
            disks[server, default: [:]][key.subject, default: Track()].preload(points)
        }
    }

    public func series(_ metric: HistoryMetric, server: UUID, range: HistoryRange, now: Date = .now) -> [HistoryPoint] {
        tracks[server]?[metric]?.series(range, now: now) ?? []
    }

    public func containerHistory(server: UUID, now: Date = .now) -> [String: ContainerHistory] {
        let cutoff = now - HistoryRange.minutes15.duration
        return (containers[server] ?? [:]).mapValues { track in
            ContainerHistory(cpu: track.cpu.elements.filter { $0.date > cutoff },
                             memory: track.memory.elements.filter { $0.date > cutoff })
        }
    }

    public func diskHistory(server: UUID, now: Date = .now) -> [String: [HistoryPoint]] {
        (disks[server] ?? [:]).mapValues { $0.series(.hours24, now: now) }
    }

    public func forget(_ id: UUID) {
        tracks[id] = nil
        containers[id] = nil
        disks[id] = nil
    }

    private func recordContainers(_ list: [ContainerInfo], server: UUID, at date: Date) {
        let previous = containers[server] ?? [:]
        var next: [String: ContainerTrack] = [:]
        for container in list {
            var track = previous[container.id] ?? ContainerTrack()
            if let cpu = container.cpuPercent { track.cpu.append(HistoryPoint(date: date, value: cpu)) }
            if let memory = container.memoryBytes { track.memory.append(HistoryPoint(date: date, value: Double(memory))) }
            next[container.id] = track
        }
        containers[server] = next
    }

    private func recordDisks(_ list: [DiskUsage], server: UUID, at date: Date) {
        let previous = disks[server] ?? [:]
        var next: [String: Track] = [:]
        for disk in list {
            var track = previous[disk.mountPoint] ?? Track()
            track.append(HistoryPoint(date: date, value: disk.percent))
            next[disk.mountPoint] = track
        }
        disks[server] = next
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
        let coarse = minutes.elements + [bucket?.point].compactMap { $0 }
        let points = range == .minutes15 ? Self.points(of: coarse, before: fine.elements.first?.date) + fine.elements : coarse
        return points.filter { $0.date > cutoff }
    }

    private static func points(of coarse: [HistoryPoint], before firstFine: Date?) -> [HistoryPoint] {
        guard let firstFine else { return coarse }
        return coarse.filter { $0.date.addingTimeInterval(60) <= firstFine }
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

    mutating func preload(_ points: [HistoryPoint]) {
        minutes.prepend(points, before: bucket?.point.date)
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

    mutating func prepend(_ points: [HistoryPoint], before cutoff: Date?) {
        let available = capacity - storage.count
        guard available > 0 else { return }
        let earliest = storage.first?.date ?? cutoff ?? .distantFuture
        let older = points.filter { $0.date < earliest }.sorted { $0.date < $1.date }
        guard !older.isEmpty else { return }
        storage.insert(contentsOf: older.suffix(available), at: 0)
    }

    var elements: [HistoryPoint] {
        Array(storage[head...] + storage[..<head])
    }
}
