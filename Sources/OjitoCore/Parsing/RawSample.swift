import Foundation

public struct RawSample: Hashable, Sendable {
    public struct CPUTimes: Hashable, Sendable {
        public var user, nice, system, idle, iowait, irq, softirq, steal: UInt64

        public init(user: UInt64, nice: UInt64, system: UInt64, idle: UInt64,
                    iowait: UInt64, irq: UInt64, softirq: UInt64, steal: UInt64) {
            self.user = user; self.nice = nice; self.system = system; self.idle = idle
            self.iowait = iowait; self.irq = irq; self.softirq = softirq; self.steal = steal
        }

        public var idleTotal: UInt64 { idle + iowait }
        public var total: UInt64 { user + nice + system + idle + iowait + irq + softirq + steal }
        public var busyTotal: UInt64 { user + nice + system + irq + softirq + steal }

        public static let zero = CPUTimes(user: 0, nice: 0, system: 0, idle: 0, iowait: 0, irq: 0, softirq: 0, steal: 0)
    }

    public struct Memory: Hashable, Sendable {
        public var totalBytes, availableBytes, swapTotalBytes, swapFreeBytes: UInt64

        public init(totalBytes: UInt64, availableBytes: UInt64, swapTotalBytes: UInt64, swapFreeBytes: UInt64) {
            self.totalBytes = totalBytes; self.availableBytes = availableBytes
            self.swapTotalBytes = swapTotalBytes; self.swapFreeBytes = swapFreeBytes
        }

        public var usedBytes: UInt64 { totalBytes > availableBytes ? totalBytes - availableBytes : 0 }
        public var swapUsedBytes: UInt64 { swapTotalBytes > swapFreeBytes ? swapTotalBytes - swapFreeBytes : 0 }

        public static let zero = Memory(totalBytes: 0, availableBytes: 0, swapTotalBytes: 0, swapFreeBytes: 0)
    }

    public struct Interface: Hashable, Sendable {
        public var name: String
        public var rxBytes, txBytes: UInt64

        public init(name: String, rxBytes: UInt64, txBytes: UInt64) {
            self.name = name; self.rxBytes = rxBytes; self.txBytes = txBytes
        }
    }

    public struct ProcessTicks: Hashable, Sendable {
        public struct Entry: Hashable, Sendable {
            public var pid: Int
            public var name: String
            public var startTime: UInt64
            public var ticks: UInt64
            public var memoryPercent: Double

            public init(pid: Int, name: String, startTime: UInt64, ticks: UInt64, memoryPercent: Double) {
                self.pid = pid; self.name = name; self.startTime = startTime; self.ticks = ticks
                self.memoryPercent = memoryPercent
            }
        }

        public var cpuTotal: UInt64
        public var entries: [Entry]

        public init(cpuTotal: UInt64, entries: [Entry]) {
            self.cpuTotal = cpuTotal; self.entries = entries
        }
    }

    public var cpu: CPUTimes
    public var load: LoadAverage
    public var memory: Memory
    public var disks: [DiskUsage]
    public var interfaces: [Interface]
    public var uptime: TimeInterval
    public var osName: String?
    public var containers: [ContainerInfo]?
    public var services: [ServiceInfo]
    public var processes: [ProcessUsage]?
    public var traffic: TrafficSummary?
    public var dockerTimedOut: Bool
    public var sections: Set<MetricSection>
    public var cpuCores: Int?
    public var containerCPUMicroseconds: [String: UInt64]
    public var containerSampleUptime: TimeInterval?
    public var processTicks: ProcessTicks?

    public init(cpu: CPUTimes, load: LoadAverage, memory: Memory, disks: [DiskUsage], interfaces: [Interface],
                uptime: TimeInterval, osName: String?, containers: [ContainerInfo]?, services: [ServiceInfo],
                processes: [ProcessUsage]? = nil, traffic: TrafficSummary? = nil, dockerTimedOut: Bool = false,
                sections: Set<MetricSection> = Set(MetricSection.allCases), cpuCores: Int? = nil,
                containerCPUMicroseconds: [String: UInt64] = [:], containerSampleUptime: TimeInterval? = nil,
                processTicks: ProcessTicks? = nil) {
        self.cpu = cpu; self.load = load; self.memory = memory; self.disks = disks; self.interfaces = interfaces
        self.uptime = uptime; self.osName = osName; self.containers = containers; self.services = services
        self.processes = processes
        self.traffic = traffic
        self.dockerTimedOut = dockerTimedOut
        self.sections = sections
        self.cpuCores = cpuCores
        self.containerCPUMicroseconds = containerCPUMicroseconds
        self.containerSampleUptime = containerSampleUptime
        self.processTicks = processTicks
    }
}

public enum ParseError: Error, Sendable, Equatable {
    case truncated
    case missing(String)
}
