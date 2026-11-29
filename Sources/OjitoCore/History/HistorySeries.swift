import Foundation

extension HistoryStore {
    public enum Kind: String, Hashable, Sendable {
        case cpu, memory, networkRx, networkTx, load, dockerCPU, dockerMemory
        case swap, steal, iowait, disk, containerCPU, containerMemory
        case psiCPU, psiMemory, psiIO, containerNetworkRx, containerNetworkTx, containerDiskRead, containerDiskWrite

        init(_ metric: HistoryMetric) {
            self = switch metric {
            case .cpu: .cpu
            case .memory: .memory
            case .networkRx: .networkRx
            case .networkTx: .networkTx
            case .load: .load
            case .dockerCPU: .dockerCPU
            case .dockerMemory: .dockerMemory
            }
        }

        static let preloaded = HistoryMetric.allCases.map(Kind.init) + [.disk]

        private var scale: Double {
            switch self {
            case .cpu, .memory, .load, .dockerCPU, .steal, .iowait, .disk, .containerCPU, .psiCPU, .psiMemory, .psiIO: 100
            case .networkRx, .networkTx, .dockerMemory, .swap, .containerMemory,
                 .containerNetworkRx, .containerNetworkTx, .containerDiskRead, .containerDiskWrite: 1
            }
        }

        func encode(_ value: Double) -> Int64? {
            Int64(exactly: (value * scale).rounded())
        }

        func decode(_ value: Double) -> Double { value / scale }
    }

    public struct SeriesKey: Hashable, Sendable {
        public let kind: Kind
        public let subject: String

        public init(kind: Kind, subject: String = "") {
            self.kind = kind
            self.subject = subject
        }

        static func samples(in snapshot: MetricsSnapshot, sections: Set<MetricSection>) -> [(Self, Double)] {
            var samples = HistoryMetric.allCases.compactMap { metric -> (Self, Double)? in
                guard sections.contains(metric.section), let value = metric.value(in: snapshot) else { return nil }
                return (Self(kind: Kind(metric)), value)
            }
            if sections.contains(.core) {
                samples.append((Self(kind: .swap), Double(snapshot.swap.usedBytes)))
                if let cpu = snapshot.cpuBreakdown {
                    samples.append((Self(kind: .steal), cpu.stealPercent))
                    samples.append((Self(kind: .iowait), cpu.iowaitPercent))
                }
            }
            if sections.contains(.disk) {
                for disk in snapshot.disks {
                    samples.append((Self(kind: .disk, subject: disk.mountPoint), disk.percent))
                }
            }
            if sections.contains(.stats), let containers = snapshot.containers {
                for container in containers {
                    if let value = container.cpuPercent {
                        samples.append((Self(kind: .containerCPU, subject: container.name), value))
                    }
                    if let value = container.memoryBytes {
                        samples.append((Self(kind: .containerMemory, subject: container.name), Double(value)))
                    }
                }
            }
            return samples
        }
    }

    public enum Range: Sendable {
        case days7, days30, year1

        public var duration: TimeInterval {
            switch self {
            case .days7: 7 * 86_400
            case .days30: 30 * 86_400
            case .year1: 365 * 86_400
            }
        }
    }

    public struct Gap: Equatable, Sendable {
        public enum Reason: Int64, Sendable {
            case notMonitored = 0
            case unreachable = 1
            case recorderStopped = 2
        }

        public let start: Date
        public let end: Date
        public let reason: Reason

        public init(start: Date, end: Date, reason: Reason) {
            self.start = start
            self.end = end
            self.reason = reason
        }
    }
}
