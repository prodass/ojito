import Foundation

/// Foto completa de un servidor en un instante. Campos opcionales = no disponible
/// (ej. CPU y red en el primer poll, porque se calculan por delta).
public struct MetricsSnapshot: Hashable, Codable, Sendable {
    public var serverID: UUID
    public var timestamp: Date
    public var cpuPercent: Double?
    public var load: LoadAverage
    public var memory: MemoryUsage
    public var swap: MemoryUsage
    public var disks: [DiskUsage]
    public var network: NetworkRate?
    public var uptime: TimeInterval
    public var osName: String?
    /// `nil` = Docker no instalado o sin permisos. `[]` = sin contenedores.
    public var containers: [ContainerInfo]?
    public var services: [ServiceInfo]
    public var processes: [ProcessUsage]?
    public var traffic: TrafficSummary?
    public var dockerTimedOut: Bool
    public var sectionDates: [MetricSection: Date]
    public var cpuCores: Int?
    public var cpuBreakdown: CPUBreakdown?

    public init(
        serverID: UUID,
        timestamp: Date = .now,
        cpuPercent: Double?,
        load: LoadAverage,
        memory: MemoryUsage,
        swap: MemoryUsage,
        disks: [DiskUsage],
        network: NetworkRate?,
        uptime: TimeInterval,
        osName: String?,
        containers: [ContainerInfo]?,
        services: [ServiceInfo],
        processes: [ProcessUsage]? = nil,
        traffic: TrafficSummary? = nil,
        dockerTimedOut: Bool = false,
        sections: Set<MetricSection> = Set(MetricSection.allCases),
        cpuCores: Int? = nil,
        cpuBreakdown: CPUBreakdown? = nil
    ) {
        self.serverID = serverID
        self.timestamp = timestamp
        self.cpuPercent = cpuPercent
        self.load = load
        self.memory = memory
        self.swap = swap
        self.disks = disks
        self.network = network
        self.uptime = uptime
        self.osName = osName
        self.containers = containers
        self.services = services
        self.processes = processes
        self.traffic = traffic
        self.dockerTimedOut = dockerTimedOut
        self.sectionDates = Dictionary(uniqueKeysWithValues: sections.map { ($0, timestamp) })
        self.cpuCores = cpuCores
        self.cpuBreakdown = cpuBreakdown
    }

    /// Disco del punto de montaje raíz, o el más lleno si no hay "/".
    public var rootDisk: DiskUsage? {
        disks.first { $0.mountPoint == "/" } ?? disks.max { $0.percent < $1.percent }
    }
}

public struct LoadAverage: Hashable, Codable, Sendable {
    public var one: Double, five: Double, fifteen: Double
    public init(one: Double, five: Double, fifteen: Double) {
        self.one = one; self.five = five; self.fifteen = fifteen
    }
}

public struct MemoryUsage: Hashable, Codable, Sendable {
    public var usedBytes: UInt64
    public var totalBytes: UInt64
    public init(usedBytes: UInt64, totalBytes: UInt64) {
        self.usedBytes = usedBytes; self.totalBytes = totalBytes
    }
    public var percent: Double {
        totalBytes == 0 ? 0 : Double(usedBytes) / Double(totalBytes) * 100
    }
}

public struct DiskUsage: Hashable, Codable, Sendable {
    public var mountPoint: String
    public var usedBytes: UInt64
    public var totalBytes: UInt64
    public var availableBytes: UInt64?
    public init(mountPoint: String, usedBytes: UInt64, totalBytes: UInt64, availableBytes: UInt64? = nil) {
        self.mountPoint = mountPoint; self.usedBytes = usedBytes; self.totalBytes = totalBytes
        self.availableBytes = availableBytes
    }
    public var freeBytes: UInt64 {
        availableBytes ?? (totalBytes - min(usedBytes, totalBytes))
    }
    public var percent: Double {
        let usable = availableBytes.map { usedBytes + $0 } ?? totalBytes
        return usable == 0 ? 0 : Double(usedBytes) / Double(usable) * 100
    }
}

public struct CPUBreakdown: Hashable, Codable, Sendable {
    public var stealPercent: Double
    public var iowaitPercent: Double
    public init(stealPercent: Double, iowaitPercent: Double) {
        self.stealPercent = stealPercent; self.iowaitPercent = iowaitPercent
    }
}

public struct NetworkRate: Hashable, Codable, Sendable {
    public var rxBytesPerSecond: Double
    public var txBytesPerSecond: Double
    public init(rxBytesPerSecond: Double, txBytesPerSecond: Double) {
        self.rxBytesPerSecond = rxBytesPerSecond; self.txBytesPerSecond = txBytesPerSecond
    }
}

public struct ContainerInfo: Identifiable, Hashable, Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case running, restarting, exited, paused, created, dead, unknown
    }
    public enum Health: String, Codable, Sendable {
        case starting, healthy, unhealthy
    }
    public var id: String
    public var name: String
    public var image: String
    public var state: State
    public var cpuPercent: Double?
    public var memoryBytes: UInt64?
    public var restartCount: Int?
    public var health: Health?
    public var ports: [String]
    public var startedAt: Date?
    public var memoryLimitBytes: UInt64?

    public init(id: String, name: String, image: String, state: State, cpuPercent: Double? = nil, memoryBytes: UInt64? = nil,
                restartCount: Int? = nil, health: Health? = nil, ports: [String] = [], startedAt: Date? = nil,
                memoryLimitBytes: UInt64? = nil) {
        self.id = id; self.name = name; self.image = image; self.state = state
        self.cpuPercent = cpuPercent; self.memoryBytes = memoryBytes; self.restartCount = restartCount
        self.health = health; self.ports = ports; self.startedAt = startedAt
        self.memoryLimitBytes = memoryLimitBytes
    }
}

public struct ServiceInfo: Identifiable, Hashable, Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case active, inactive, failed, activating, unknown
    }
    public var id: String { name }
    public var name: String
    public var state: State
    public init(name: String, state: State) {
        self.name = name; self.state = state
    }
}

public struct ProcessUsage: Identifiable, Hashable, Codable, Sendable {
    public var id: Int { pid }
    public var pid: Int
    public var name: String
    public var cpuPercent: Double
    public var memoryPercent: Double

    public init(pid: Int, name: String, cpuPercent: Double, memoryPercent: Double) {
        self.pid = pid; self.name = name; self.cpuPercent = cpuPercent; self.memoryPercent = memoryPercent
    }
}

public enum MetricSection: String, CaseIterable, Hashable, Codable, Sendable {
    case core, disk, os, docker, restarts, services, processes, nginx, stats, recorder
}

extension MetricsSnapshot {
    public func merging(_ update: MetricsSnapshot) -> MetricsSnapshot {
        var merged = self
        merged.timestamp = update.timestamp
        let sections = Set(update.sectionDates.keys)
        if sections.contains(.core) {
            merged.cpuPercent = update.cpuPercent
            merged.cpuBreakdown = update.cpuBreakdown
            merged.load = update.load
            merged.memory = update.memory
            merged.swap = update.swap
            merged.network = update.network
            merged.uptime = update.uptime
        }
        if sections.contains(.disk) { merged.disks = update.disks }
        if sections.contains(.os) {
            merged.osName = update.osName
            merged.cpuCores = update.cpuCores
        }
        if sections.contains(.services) { merged.services = update.services }
        if sections.contains(.processes) { merged.processes = update.processes }
        if sections.contains(.nginx) { merged.traffic = update.traffic }
        if sections.contains(.docker) {
            merged.containers = update.containers.map {
                Self.carrying(containers ?? [], into: $0, restarts: !sections.contains(.restarts), stats: !sections.contains(.stats))
            }
            merged.dockerTimedOut = update.dockerTimedOut
        }
        merged.sectionDates.merge(update.sectionDates) { _, newer in newer }
        return merged
    }

    private static func carrying(_ previous: [ContainerInfo], into current: [ContainerInfo], restarts: Bool, stats: Bool) -> [ContainerInfo] {
        guard restarts || stats else { return current }
        let before = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return current.map { container in
            guard let old = before[container.id] else { return container }
            var kept = container
            if restarts {
                kept.restartCount = old.restartCount
                kept.startedAt = old.startedAt
            }
            if stats {
                kept.cpuPercent = old.cpuPercent
                kept.memoryBytes = old.memoryBytes
                kept.memoryLimitBytes = old.memoryLimitBytes
            }
            return kept
        }
    }
}
