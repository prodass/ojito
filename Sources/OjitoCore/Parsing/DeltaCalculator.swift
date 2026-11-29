import Foundation

public actor DeltaCalculator {
    private var previous: [UUID: RawSample] = [:]

    public init() {}

    public func snapshot(from raw: RawSample, serverID: UUID, at date: Date) -> MetricsSnapshot {
        let hasCore = raw.sections.contains(.core)
        let last = hasCore ? previous[serverID].flatMap { Self.countersAdvanced(from: $0, to: raw) ? $0 : nil } : nil
        if hasCore { previous[serverID] = raw }
        return MetricsSnapshot(
            serverID: serverID,
            timestamp: date,
            cpuPercent: last.flatMap { Self.cpuPercent(from: $0.cpu, to: raw.cpu) },
            load: raw.load,
            memory: MemoryUsage(usedBytes: raw.memory.usedBytes, totalBytes: raw.memory.totalBytes),
            swap: MemoryUsage(usedBytes: raw.memory.swapUsedBytes, totalBytes: raw.memory.swapTotalBytes),
            disks: raw.disks,
            network: last.flatMap { Self.networkRate(from: $0, to: raw) },
            uptime: raw.uptime,
            osName: raw.osName,
            containers: raw.containers,
            services: raw.services,
            processes: raw.processes,
            traffic: raw.traffic,
            dockerTimedOut: raw.dockerTimedOut,
            sections: raw.sections)
    }

    public func forget(_ id: UUID) {
        previous[id] = nil
    }

    private static func countersAdvanced(from old: RawSample, to new: RawSample) -> Bool {
        guard new.uptime >= old.uptime, new.cpu.total >= old.cpu.total, new.cpu.idleTotal >= old.cpu.idleTotal,
              new.cpu.busyTotal >= old.cpu.busyTotal else {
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
        return Double(new.busyTotal - old.busyTotal) / Double(total) * 100
    }

    private static func networkRate(from old: RawSample, to new: RawSample) -> NetworkRate? {
        let seconds = new.uptime - old.uptime
        guard seconds > 0 else { return nil }
        let oldInterfaces = Dictionary(old.interfaces.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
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
