import Foundation

enum RecorderSeries {
    typealias Key = HistoryStore.SeriesKey

    static func samples(from old: RecorderLine, to new: RecorderLine, server: UUID) -> [(Key, Double)] {
        let interval = Double(new.timestamp - old.timestamp)
        guard let boot = old.bootTime, boot == new.bootTime, interval > 0, interval <= 600 else { return [] }
        let cpu = cpuDelta(old.cpu, new.cpu)
        let memory = memoryUsage(total: new.memory.total, available: new.memory.available)
        let swap = memoryUsage(total: new.memory.swapTotal, available: new.memory.swapFree)
        let rx = rate(old.network.rx, new.network.rx, interval: interval)
        let tx = rate(old.network.tx, new.network.tx, interval: interval)
        var recorded: [(Key, Double)] = []
        let disks = new.disks.compactMap { disk -> DiskUsage? in
            guard disk.mount != "/boot/efi", let used = bytes(disk.used), let total = bytes(disk.total), total > 0 else { return nil }
            let available = bytes(disk.available)
            guard available.map({ $0 <= UInt64.max - used }) ?? true else { return nil }
            return DiskUsage(mountPoint: disk.mount, usedBytes: used, totalBytes: total, availableBytes: available)
        }
        let previous = Dictionary(old.containers.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var containerMemory: UInt64 = 0
        let containers = new.containers.map { container in
            let prior = previous[container.name]
            append(.containerNetworkRx, rate(prior?.networkRx, container.networkRx, interval: interval), subject: container.name, to: &recorded)
            append(.containerNetworkTx, rate(prior?.networkTx, container.networkTx, interval: interval), subject: container.name, to: &recorded)
            append(.containerDiskRead, rate(prior?.diskRead, container.diskRead, interval: interval), subject: container.name, to: &recorded)
            append(.containerDiskWrite, rate(prior?.diskWrite, container.diskWrite, interval: interval), subject: container.name, to: &recorded)
            let measuredCPU = delta(prior?.cpu, container.cpu).map { Double($0) / (interval * 10) }
            let measuredMemory = bytes(container.memory).flatMap { value -> UInt64? in
                guard value <= UInt64.max - containerMemory else { return nil }
                containerMemory += value
                return value
            }
            return ContainerInfo(id: container.name, name: container.name, image: "", state: .running,
                                 cpuPercent: measuredCPU, memoryBytes: measuredMemory)
        }
        let zero = MemoryUsage(usedBytes: 0, totalBytes: 0)
        let snapshot = MetricsSnapshot(
            serverID: server, timestamp: Date(timeIntervalSince1970: Double(new.timestamp)),
            cpuPercent: cpu.map { Double($0.busyTotal) / Double($0.total) * 100 },
            load: .init(one: new.load.one ?? 0, five: new.load.five ?? 0, fifteen: new.load.fifteen ?? 0),
            memory: memory ?? zero, swap: swap ?? zero, disks: disks,
            network: .init(rxBytesPerSecond: rx ?? 0, txBytesPerSecond: tx ?? 0),
            uptime: 0, osName: nil, containers: containers, services: [], sections: [.core, .disk, .stats],
            cpuCores: new.cores, cpuBreakdown: cpu.map {
                .init(stealPercent: Double($0.steal) / Double($0.total) * 100,
                      iowaitPercent: Double($0.iowait) / Double($0.total) * 100)
            })
        recorded += Key.samples(in: snapshot, sections: [.core, .disk, .stats]).filter { key, _ in
            switch key.kind {
            case .memory: memory != nil
            case .swap: swap != nil
            case .load: new.load.one != nil
            case .networkRx: rx != nil
            case .networkTx: tx != nil
            default: true
            }
        }
        append(.psiCPU, percent(old.pressure.cpuSome, new.pressure.cpuSome, interval: interval), to: &recorded)
        append(.psiMemory, percent(old.pressure.memorySome, new.pressure.memorySome, interval: interval), to: &recorded)
        append(.psiIO, percent(old.pressure.ioSome, new.pressure.ioSome, interval: interval), to: &recorded)
        return recorded
    }

    private static func append(_ kind: HistoryStore.Kind, _ value: Double?, subject: String = "", to samples: inout [(Key, Double)]) {
        if let value { samples.append((Key(kind: kind, subject: subject), value)) }
    }

    private static func cpuDelta(_ old: RecorderLine.CPU, _ new: RecorderLine.CPU) -> RawSample.CPUTimes? {
        guard let user = delta(old.user, new.user), let nice = delta(old.nice, new.nice),
              let system = delta(old.system, new.system), let idle = delta(old.idle, new.idle),
              let iowait = delta(old.iowait, new.iowait), let irq = delta(old.irq, new.irq),
              let softirq = delta(old.softirq, new.softirq), let steal = delta(old.steal, new.steal) else { return nil }
        var total: UInt64 = 0
        for counter in [user, nice, system, idle, iowait, irq, softirq, steal] {
            guard counter <= UInt64.max - total else { return nil }
            total += counter
        }
        guard total > 0 else { return nil }
        return .init(user: user, nice: nice, system: system, idle: idle, iowait: iowait, irq: irq, softirq: softirq, steal: steal)
    }

    private static func memoryUsage(total: UInt64?, available: UInt64?) -> MemoryUsage? {
        guard let total = bytes(total), let available = bytes(available) else { return nil }
        return MemoryUsage(usedBytes: total - min(total, available), totalBytes: total)
    }

    private static func bytes(_ kibibytes: UInt64?) -> UInt64? {
        guard let kibibytes, kibibytes <= UInt64.max / 1024 else { return nil }
        return kibibytes * 1024
    }

    private static func delta(_ old: UInt64?, _ new: UInt64?) -> UInt64? {
        guard let old, let new, new >= old else { return nil }
        return new - old
    }

    private static func rate(_ old: UInt64?, _ new: UInt64?, interval: TimeInterval) -> Double? {
        delta(old, new).map { Double($0) * 1024 / interval }
    }

    private static func percent(_ old: UInt64?, _ new: UInt64?, interval: TimeInterval) -> Double? {
        delta(old, new).map { Double($0) / (interval * 10) }
    }
}
