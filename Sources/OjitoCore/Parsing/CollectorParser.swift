import Foundation

public enum CollectorParser {
    static let excludedInterfacePrefixes = ["docker", "veth", "br-"]
    static let excludedFilesystems: Set<String> = ["tmpfs", "devtmpfs", "overlay", "shm"]
    static let excludedMountPoints: Set<String> = ["/boot/efi"]
    static let dockerAvailableMarker = "available"

    public static func parse(_ output: String) throws -> RawSample {
        let sections = try split(output)
        return RawSample(
            cpu: try cpu(sections["STAT"] ?? []),
            load: load(sections["LOADAVG"] ?? []),
            memory: try memory(sections["MEMINFO"] ?? []),
            disks: disks(sections["DF"] ?? []),
            interfaces: interfaces(sections["NETDEV"] ?? []),
            uptime: uptime(sections["UPTIME"] ?? []),
            osName: osName(sections["OS"] ?? []),
            containers: containers(sections["DOCKER"] ?? [], stats: sections["DOCKERSTATS"] ?? [],
                                   restarts: sections["DOCKERRESTARTS"] ?? []),
            services: services(sections["SYSTEMD"] ?? []),
            processes: sections["PROCESSES"].map(processes))
    }

    static func split(_ output: String) throws -> [String: [Substring]] {
        var sections: [String: [Substring]] = [:]
        var current: String?
        for line in output.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("==="), line.hasSuffix("==="), line.count > 6 {
                let name = String(line.dropFirst(3).dropLast(3))
                if name == "END" { return sections }
                current = name
                sections[name, default: []] = []
            } else if let current {
                sections[current]?.append(line)
            }
        }
        throw ParseError.truncated
    }

    static func fields(_ line: Substring) -> [Substring] {
        line.split(whereSeparator: \.isWhitespace)
    }

    static func cpu(_ lines: [Substring]) throws -> RawSample.CPUTimes {
        guard let line = lines.first(where: { $0.hasPrefix("cpu ") }) else { throw ParseError.missing("STAT") }
        let values = fields(line).dropFirst().map { UInt64($0) ?? 0 }
        guard values.count >= 4 else { throw ParseError.missing("STAT") }
        func value(_ index: Int) -> UInt64 { index < values.count ? values[index] : 0 }
        return RawSample.CPUTimes(user: value(0), nice: value(1), system: value(2), idle: value(3),
                                  iowait: value(4), irq: value(5), softirq: value(6), steal: value(7))
    }

    static func load(_ lines: [Substring]) -> LoadAverage {
        let values = lines.first.map(fields)?.prefix(3).map { Double($0) ?? 0 } ?? []
        guard values.count == 3 else { return LoadAverage(one: 0, five: 0, fifteen: 0) }
        return LoadAverage(one: values[0], five: values[1], fifteen: values[2])
    }

    static func memory(_ lines: [Substring]) throws -> RawSample.Memory {
        var kilobytes: [Substring: UInt64] = [:]
        for line in lines {
            let parts = fields(line)
            guard parts.count >= 2, parts[0].hasSuffix(":"), let value = UInt64(parts[1]) else { continue }
            kilobytes[parts[0].dropLast()] = value
        }
        guard let total = kilobytes["MemTotal"], let available = kilobytes["MemAvailable"] else {
            throw ParseError.missing("MEMINFO")
        }
        return RawSample.Memory(totalBytes: total * 1024, availableBytes: available * 1024,
                                swapTotalBytes: (kilobytes["SwapTotal"] ?? 0) * 1024,
                                swapFreeBytes: (kilobytes["SwapFree"] ?? 0) * 1024)
    }

    static func disks(_ lines: [Substring]) -> [DiskUsage] {
        guard let header = lines.first else { return [] }
        let blockSize = fields(header).first { $0.hasSuffix("-blocks") }
            .flatMap { UInt64($0.dropLast("-blocks".count)) } ?? 1024
        return lines.dropFirst().compactMap { line in
            let parts = fields(line)
            guard parts.count >= 6, let total = UInt64(parts[1]), let used = UInt64(parts[2]), total > 0 else { return nil }
            let mountPoint = parts[5...].joined(separator: " ")
            guard !excludedFilesystems.contains(String(parts[0])), !excludedMountPoints.contains(mountPoint) else { return nil }
            return DiskUsage(mountPoint: mountPoint, usedBytes: used * blockSize, totalBytes: total * blockSize)
        }
    }

    static func interfaces(_ lines: [Substring]) -> [RawSample.Interface] {
        lines.compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let counters = fields(line[line.index(after: colon)...])
            guard counters.count >= 9, let rx = UInt64(counters[0]), let tx = UInt64(counters[8]) else { return nil }
            guard name != "lo", !excludedInterfacePrefixes.contains(where: name.hasPrefix) else { return nil }
            return RawSample.Interface(name: name, rxBytes: rx, txBytes: tx)
        }
    }

    static func uptime(_ lines: [Substring]) -> TimeInterval {
        lines.first.flatMap { fields($0).first }.flatMap { Double($0) } ?? 0
    }

    static func osName(_ lines: [Substring]) -> String? {
        guard let line = lines.first else { return nil }
        let value = line.hasPrefix("PRETTY_NAME=") ? line.dropFirst("PRETTY_NAME=".count) : line
        let name = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ").union(.whitespaces))
        return name.isEmpty ? nil : name
    }

    static func services(_ lines: [Substring]) -> [ServiceInfo] {
        var result: [ServiceInfo] = []
        for line in lines {
            let parts = fields(line)
            if parts.count == 2 {
                result.append(ServiceInfo(name: String(parts[0]), state: serviceState(parts[1])))
            } else if parts.count >= 4, parts[2] == "failed" {
                let name = parts[0].hasSuffix(".service") ? String(parts[0].dropLast(".service".count)) : String(parts[0])
                if !result.contains(where: { $0.name == name }) {
                    result.append(ServiceInfo(name: name, state: .failed))
                }
            }
        }
        return result
    }

    static func processes(_ lines: [Substring]) -> [ProcessUsage] {
        lines.compactMap { line in
            let parts = line.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard parts.count == 4, let pid = Int(parts[0]), let cpu = Double(parts[1]), let memory = Double(parts[2]) else {
                return nil
            }
            return ProcessUsage(pid: pid, name: parts[3].trimmingCharacters(in: .whitespaces), cpuPercent: cpu, memoryPercent: memory)
        }
    }

    static func serviceState(_ text: Substring) -> ServiceInfo.State {
        switch text {
        case "reloading": .active
        default: ServiceInfo.State(rawValue: String(text)) ?? .unknown
        }
    }
}

extension CollectorParser {
    struct DockerContainer: Decodable {
        var id: String
        var name: String
        var image: String
        var state: String?
        var status: String?

        enum CodingKeys: String, CodingKey {
            case id = "ID", name = "Names", image = "Image", state = "State", status = "Status"
        }
    }

    struct DockerStats: Decodable {
        var id: String?
        var name: String?
        var cpuPercent: String?
        var memoryUsage: String?

        enum CodingKeys: String, CodingKey {
            case id = "ID", name = "Name", cpuPercent = "CPUPerc", memoryUsage = "MemUsage"
        }
    }

    static func containers(_ lines: [Substring], stats statsLines: [Substring], restarts restartLines: [Substring]) -> [ContainerInfo]? {
        guard lines.contains(where: { $0 == dockerAvailableMarker }) else { return nil }
        let stats = statsLines.compactMap { decode(DockerStats.self, from: $0) }
        let restarts = restartCounts(restartLines)
        return lines.compactMap { decode(DockerContainer.self, from: $0) }.map { container in
            let stat = stats.first { $0.id == container.id } ?? stats.first { $0.name == container.name }
            return ContainerInfo(
                id: container.id, name: container.name, image: container.image,
                state: containerState(state: container.state ?? "", status: container.status ?? ""),
                cpuPercent: stat?.cpuPercent.flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) },
                memoryBytes: stat?.memoryUsage.flatMap(bytes(fromDockerSize:)),
                restartCount: container.id.isEmpty ? nil : restarts.first { $0.id.hasPrefix(container.id) }?.count)
        }
    }

    static func restartCounts(_ lines: [Substring]) -> [(id: Substring, count: Int)] {
        lines.compactMap { line in
            let parts = fields(line)
            guard parts.count == 2, !parts[0].isEmpty, let count = Int(parts[1]) else { return nil }
            return (parts[0], count)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from line: Substring) -> T? {
        guard line.hasPrefix("{") else { return nil }
        return try? JSONDecoder().decode(type, from: Data(line.utf8))
    }

    static func containerState(state: String, status: String) -> ContainerInfo.State {
        if let known = ContainerInfo.State(rawValue: state.lowercased()) { return known }
        guard state.isEmpty else { return .unknown }
        let status = status.lowercased()
        if status.contains("(paused)") { return .paused }
        if status.hasPrefix("up") { return .running }
        if status.hasPrefix("exited") { return .exited }
        if status.hasPrefix("restarting") { return .restarting }
        if status.hasPrefix("created") { return .created }
        if status.hasPrefix("dead") { return .dead }
        return .unknown
    }

    static let sizeUnits: [(suffix: String, multiplier: Double)] = [
        ("KiB", 1024), ("MiB", 1_048_576), ("GiB", 1_073_741_824), ("TiB", 1_099_511_627_776),
        ("kB", 1000), ("KB", 1000), ("MB", 1_000_000), ("GB", 1_000_000_000), ("TB", 1_000_000_000_000),
        ("B", 1),
    ]

    static func bytes(fromDockerSize usage: String) -> UInt64? {
        let used = usage.split(separator: "/").first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard let unit = sizeUnits.first(where: { used.hasSuffix($0.suffix) }),
              let value = Double(used.dropLast(unit.suffix.count)) else { return nil }
        return UInt64(value * unit.multiplier)
    }
}
