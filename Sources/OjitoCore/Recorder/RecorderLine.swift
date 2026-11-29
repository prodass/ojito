import Foundation

public struct RecorderLine: Equatable, Sendable {
    public struct CPU: Equatable, Sendable {
        public let user, nice, system, idle, iowait, irq, softirq, steal: UInt64?
    }

    public struct Memory: Equatable, Sendable {
        public let total, available, swapTotal, swapFree: UInt64?
    }

    public struct Network: Equatable, Sendable {
        public let rx, tx: UInt64?
    }

    public struct Load: Equatable, Sendable {
        public let one, five, fifteen: Double?
    }

    public struct Pressure: Equatable, Sendable {
        public let cpuSome, cpuFull, memorySome, memoryFull, ioSome, ioFull: UInt64?
    }

    public struct Disk: Equatable, Sendable {
        public let total, used, available: UInt64?
        public let mount: String
    }

    public struct Container: Equatable, Sendable {
        public let cpu, throttled, memory, peakMemory, oomKills: UInt64?
        public let diskRead, diskWrite, networkRx, networkTx, pids: UInt64?
        public let name: String
    }

    public struct Process: Equatable, Sendable {
        public let cpu, memory: UInt64?
        public let user, command: String
    }

    public let text: String
    public let timestamp: Int64
    public let bootTime: Int64?
    public let cores: Int?
    public let cpu: CPU
    public let memory: Memory
    public let network: Network
    public let load: Load
    public let pressure: Pressure
    public let disks: [Disk]
    public let containers: [Container]
    public let processes: [Process]

    public static func parse(_ text: String) -> Self? { try? Self(reading: text) }

    static func timestamp(in text: String) -> Int64? {
        let prefix = text.split(separator: " ", maxSplits: 2)
        guard prefix.count >= 2, prefix[0] == "1", let time = Int64(prefix[1]),
              time > 0, time <= 253_402_300_799 else { return nil }
        return time
    }

    private init(reading text: String) throws {
        guard !text.contains(where: \.isNewline), !text.utf8.contains(0),
              let timestamp = Self.timestamp(in: text) else { throw Invalid.line }
        self.text = text
        self.timestamp = timestamp
        var records = text.split(separator: "\t", omittingEmptySubsequences: false).makeIterator()
        guard let first = records.next() else { throw Invalid.line }
        var server = Fields(first)
        try server.expect("1")
        _ = try server.next()
        bootTime = try server.number()
        cores = try server.number()
        try server.expect("c")
        cpu = try CPU(user: server.number(), nice: server.number(), system: server.number(), idle: server.number(),
                      iowait: server.number(), irq: server.number(), softirq: server.number(), steal: server.number())
        try server.expect("m")
        memory = try Memory(total: server.number(), available: server.number(), swapTotal: server.number(), swapFree: server.number())
        try server.expect("n")
        network = try Network(rx: server.number(), tx: server.number())
        try server.expect("l")
        load = try Load(one: server.decimal(), five: server.decimal(), fifteen: server.decimal())
        try server.expect("p")
        pressure = try Pressure(cpuSome: server.number(), cpuFull: server.number(), memorySome: server.number(),
                                memoryFull: server.number(), ioSome: server.number(), ioFull: server.number())
        try server.finish()

        var disks: [Disk] = []
        var containers: [Container] = []
        var processes: [Process] = []
        while let record = records.next() {
            var fields = Fields(record)
            switch try fields.next() {
            case "d":
                disks.append(try Disk(total: fields.number(), used: fields.number(), available: fields.number(),
                                      mount: String(fields.next())))
            case "k":
                containers.append(try Container(cpu: fields.number(), throttled: fields.number(), memory: fields.number(),
                                                peakMemory: fields.number(), oomKills: fields.number(), diskRead: fields.number(),
                                                diskWrite: fields.number(), networkRx: fields.number(), networkTx: fields.number(),
                                                pids: fields.number(), name: String(fields.next())))
            case "t":
                processes.append(try Process(cpu: fields.number(), memory: fields.number(), user: String(fields.next()),
                                             command: String(fields.next())))
            default: throw Invalid.line
            }
            try fields.finish()
        }
        self.disks = disks
        self.containers = containers
        self.processes = processes
    }

    private enum Invalid: Error { case line }

    private struct Fields {
        var fields: [Substring].Iterator

        init(_ record: Substring) {
            fields = record.split(separator: " ").makeIterator()
        }

        mutating func next() throws -> Substring {
            guard let value = fields.next() else { throw Invalid.line }
            return value
        }

        mutating func expect(_ expected: Substring) throws {
            guard try next() == expected else { throw Invalid.line }
        }

        mutating func number<T: FixedWidthInteger>() throws -> T? {
            let value = try next()
            if value == "-" { return nil }
            guard let number = T(value), number >= 0 else { throw Invalid.line }
            return number
        }

        mutating func decimal() throws -> Double? {
            let value = try next()
            if value == "-" { return nil }
            guard let number = Double(value), number.isFinite, number >= 0 else { throw Invalid.line }
            return number
        }

        mutating func finish() throws {
            guard fields.next() == nil else { throw Invalid.line }
        }
    }
}
