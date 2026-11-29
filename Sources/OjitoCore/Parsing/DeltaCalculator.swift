import Foundation

public actor DeltaCalculator {
    private struct Previous {
        var raw: RawSample
        var date: Date
    }

    private var previous: [UUID: Previous] = [:]

    public init() {}

    public func snapshot(from raw: RawSample, serverID: UUID, at date: Date) -> MetricsSnapshot {
        let last = previous[serverID].flatMap { Self.countersAdvanced(from: $0.raw, to: raw) ? $0 : nil }
        previous[serverID] = Previous(raw: raw, date: date)
        return MetricsSnapshot(
            serverID: serverID,
            timestamp: date,
            cpuPercent: last.flatMap { Self.cpuPercent(from: $0.raw.cpu, to: raw.cpu) },
            load: raw.load,
            memory: MemoryUsage(usedBytes: raw.memory.usedBytes, totalBytes: raw.memory.totalBytes),
            swap: MemoryUsage(usedBytes: raw.memory.swapUsedBytes, totalBytes: raw.memory.swapTotalBytes),
            disks: raw.disks,
            network: last.flatMap { Self.networkRate(from: $0, to: raw, at: date) },
            uptime: raw.uptime,
            osName: raw.osName,
            containers: raw.containers,
            services: raw.services,
            processes: raw.processes,
            traffic: raw.traffic)
    }

    public func forget(_ id: UUID) {
        previous[id] = nil
    }

    private static func countersAdvanced(from old: RawSample, to new: RawSample) -> Bool {
        guard new.uptime >= old.uptime, new.cpu.total >= old.cpu.total, new.cpu.idleTotal >= old.cpu.idleTotal else {
            return false
        }
        let oldInterfaces = Dictionary(old.interfaces.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        return new.interfaces.allSatisfy { interface in
            guard let before = oldInterfaces[interface.name] else { return true }
            return interface.rxBytes >= before.rxBytes && interface.txBytes >= before.txBytes
        }
    }

    private static func cpuPercent(from old: RawSample.CPUTimes, to new: RawSample.CPUTimes) -> Double? {
        let total = new.total - old.total
        guard total > 0 else { return nil }
        let busy = total - (new.idleTotal - old.idleTotal)
        return Double(busy) / Double(total) * 100
    }

    private static func networkRate(from old: Previous, to new: RawSample, at date: Date) -> NetworkRate? {
        let seconds = date.timeIntervalSince(old.date)
        guard seconds > 0 else { return nil }
        let oldInterfaces = Dictionary(old.raw.interfaces.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var rx: UInt64 = 0
        var tx: UInt64 = 0
        for interface in new.interfaces {
            guard let before = oldInterfaces[interface.name] else { continue }
            rx += interface.rxBytes - before.rxBytes
            tx += interface.txBytes - before.txBytes
        }
        return NetworkRate(rxBytesPerSecond: Double(rx) / seconds, txBytesPerSecond: Double(tx) / seconds)
    }
}
