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
    /// Solo en el poll `.full`. `nil` = sin nginx o modo `.light`.
    public var traffic: TrafficSummary?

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
        traffic: TrafficSummary? = nil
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
    public init(mountPoint: String, usedBytes: UInt64, totalBytes: UInt64) {
        self.mountPoint = mountPoint; self.usedBytes = usedBytes; self.totalBytes = totalBytes
    }
    public var percent: Double {
        totalBytes == 0 ? 0 : Double(usedBytes) / Double(totalBytes) * 100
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
    /// Solo disponibles en el poll `.full`.
    public var cpuPercent: Double?
    public var memoryBytes: UInt64?
    public var restartCount: Int?
    /// `nil` = el contenedor no define healthcheck.
    public var health: Health?
    public var ports: [String]
    public var startedAt: Date?

    public init(id: String, name: String, image: String, state: State, cpuPercent: Double? = nil, memoryBytes: UInt64? = nil,
                restartCount: Int? = nil, health: Health? = nil, ports: [String] = [], startedAt: Date? = nil) {
        self.id = id; self.name = name; self.image = image; self.state = state
        self.cpuPercent = cpuPercent; self.memoryBytes = memoryBytes; self.restartCount = restartCount
        self.health = health; self.ports = ports; self.startedAt = startedAt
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

/// `.light` omite `docker stats` (lento). `.full` lo incluye.
public enum PollMode: Sendable {
    case light, full
}
