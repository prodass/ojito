import Foundation

public enum CollectorParser {
    static let excludedInterfacePrefixes = ["docker", "veth", "br-"]
    static let excludedFilesystems: Set<String> = ["tmpfs", "devtmpfs", "overlay", "shm"]
    static let excludedMountPoints: Set<String> = ["/boot/efi"]
    static let dockerAvailableMarker = "available"
    static let dockerTimeoutMarker = "timeout"

    static let sectionMarkers: [String: MetricSection] = [
        "STAT": .core, "DF": .disk, "OS": .os, "DOCKER": .docker, "DOCKERSTATS": .stats, "CGROUPS": .stats,
        "DOCKERRESTARTS": .restarts, "SYSTEMD": .services, "PROCESSES": .processes, "NGINX": .nginx,
    ]

    public static func parse(_ output: String) throws -> RawSample {
        let sections = try split(output)
        let present = Set(sections.keys.compactMap { sectionMarkers[$0] })
        let hasCore = present.contains(.core)
        let cgroups = cgroups(sections["CGROUPS"] ?? [])
        return RawSample(
            cpu: hasCore ? try cpu(sections["STAT"] ?? []) : .zero,
            load: load(sections["LOADAVG"] ?? []),
            memory: hasCore ? try memory(sections["MEMINFO"] ?? []) : .zero,
            disks: disks(sections["DF"] ?? []),
            interfaces: interfaces(sections["NETDEV"] ?? []),
            uptime: uptime(sections["UPTIME"] ?? []),
            osName: osName(sections["OS"] ?? []),
            containers: containers(sections["DOCKER"] ?? [], stats: sections["DOCKERSTATS"] ?? [],
                                   restarts: sections["DOCKERRESTARTS"] ?? [], cgroups: cgroups.counters),
            services: services(sections["SYSTEMD"] ?? []),
            processes: sections["PROCESSES"].map(processes),
            traffic: traffic(sections["NGINX"] ?? []),
            dockerTimedOut: sections["DOCKER"]?.contains { $0 == dockerTimeoutMarker } ?? false,
            sections: present,
            cpuCores: sections["CPUS"]?.first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) },
            containerCPUMicroseconds: cgroups.counters.mapValues(\.cpuMicroseconds),
            containerSampleUptime: cgroups.uptime,
            processTicks: sections["PROCESSES"].flatMap(processTicks))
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
            return DiskUsage(mountPoint: mountPoint, usedBytes: used * blockSize, totalBytes: total * blockSize,
                             availableBytes: UInt64(parts[3]).map { $0 * blockSize })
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
        lines.filter { !$0.hasPrefix("T ") && !$0.hasPrefix("P ") }.compactMap { line in
            let parts = line.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard parts.count == 4, let pid = Int(parts[0]), let cpu = Double(parts[1]), let memory = Double(parts[2]) else {
                return nil
            }
            return ProcessUsage(pid: pid, name: parts[3].trimmingCharacters(in: .whitespaces), cpuPercent: cpu, memoryPercent: memory)
        }
    }

    static func processTicks(_ lines: [Substring]) -> RawSample.ProcessTicks? {
        guard let header = lines.first(where: { $0.hasPrefix("T ") }) else { return nil }
        let totals = fields(header)
        guard totals.count == 4, let cpuTotal = UInt64(totals[1]), let memoryKB = UInt64(totals[2]),
              let pageSize = UInt64(totals[3]) else {
            return nil
        }
        let memoryBytes = Double(memoryKB) * 1024
        let entries = lines.filter { $0.hasPrefix("P ") }.compactMap { line -> RawSample.ProcessTicks.Entry? in
            let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: false)
            guard parts.count == 6, let pid = Int(parts[1]), let start = UInt64(parts[2]), let ticks = UInt64(parts[3]),
                  let rssPages = UInt64(parts[4]) else {
                return nil
            }
            let memory = memoryBytes > 0 ? Double(rssPages) * Double(pageSize) / memoryBytes * 100 : 0
            return RawSample.ProcessTicks.Entry(pid: pid, name: String(parts[5]), startTime: start, ticks: ticks,
                                                memoryPercent: memory)
        }
        return RawSample.ProcessTicks(cpuTotal: cpuTotal, entries: entries)
    }

    static func traffic(_ lines: [Substring]) -> TrafficSummary? {
        guard let marker = lines.first else { return nil }
        switch marker {
        case "denied": return .denied
        case "available": break
        default: return nil
        }
        var summary = TrafficSummary(access: .available)
        let formatter = nginxMinuteFormatter
        for line in lines.dropFirst() {
            let parts = fields(line)
            guard let kind = parts.first else { continue }
            switch kind {
            case "M":
                guard parts.count == 6, let date = formatter.date(from: "\(parts[2]) \(parts[3])"),
                      let requests = Int(parts[4]), let errors = Int(parts[5]) else { continue }
                summary.minutes.append(.init(date: date, requests: requests, serverErrors: errors))
            case "S":
                guard parts.count == 3, let count = Int(parts[1]) else { continue }
                switch parts[2] {
                case "2": summary.statuses.success += count
                case "3": summary.statuses.redirect += count
                case "4": summary.statuses.clientError += count
                case "5": summary.statuses.serverError += count
                default: continue
                }
            case "B":
                summary.bytesServed = parts.count == 2 ? UInt64(parts[1]) ?? 0 : 0
            case "P", "I":
                guard parts.count == 3, let count = Int(parts[1]) else { continue }
                let ranked = TrafficSummary.Ranked(value: String(parts[2]), count: count)
                if kind == "P" { summary.topPaths.append(ranked) } else { summary.topClients.append(ranked) }
            default:
                continue
            }
        }
        summary.minutes.sort { $0.date < $1.date }
        return summary
    }

    static let nginxMinuteFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd/MMM/yyyy:HH:mm Z"
        return formatter
    }()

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
        var ports: String?

        enum CodingKeys: String, CodingKey {
            case id = "ID", name = "Names", image = "Image", state = "State", status = "Status", ports = "Ports"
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

    struct CgroupCounters {
        var cpuMicroseconds: UInt64
        var memoryBytes: UInt64
        var memoryLimitBytes: UInt64?
    }

    static func cgroups(_ lines: [Substring]) -> (counters: [String: CgroupCounters], uptime: TimeInterval?) {
        var counters: [String: CgroupCounters] = [:]
        var uptime: TimeInterval?
        for line in lines {
            let parts = fields(line)
            switch parts.first {
            case "U":
                uptime = parts.count == 2 ? Double(parts[1]) : nil
            case "C":
                guard parts.count == 6, let cpu = UInt64(parts[2]), let current = UInt64(parts[3]),
                      let inactive = UInt64(parts[4]) else { continue }
                counters[String(parts[1])] = CgroupCounters(
                    cpuMicroseconds: cpu, memoryBytes: current > inactive ? current - inactive : 0,
                    memoryLimitBytes: UInt64(parts[5]))
            default:
                continue
            }
        }
        return (counters, uptime)
    }

    static func containers(_ lines: [Substring], stats statsLines: [Substring], restarts restartLines: [Substring],
                           cgroups: [String: CgroupCounters] = [:]) -> [ContainerInfo]? {
        guard lines.contains(where: { $0 == dockerAvailableMarker }) else { return nil }
        let stats = statsLines.compactMap { decode(DockerStats.self, from: $0) }
        let inspected = inspections(restartLines)
        return lines.compactMap { decode(DockerContainer.self, from: $0) }.map { container in
            let stat = stats.first { $0.id == container.id } ?? stats.first { $0.name == container.name }
            let inspection = container.id.isEmpty ? nil : inspected.first { $0.id.hasPrefix(container.id) }
            let counters = cgroups[container.id]
            return ContainerInfo(
                id: container.id, name: container.name, image: container.image,
                state: containerState(state: container.state ?? "", status: container.status ?? ""),
                cpuPercent: counters != nil ? nil
                    : stat?.cpuPercent.flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) },
                memoryBytes: counters?.memoryBytes ?? stat?.memoryUsage.flatMap(bytes(fromDockerSize:)),
                restartCount: inspection?.restarts,
                health: health(fromStatus: container.status ?? ""),
                ports: ports(container.ports ?? ""),
                startedAt: inspection?.startedAt,
                memoryLimitBytes: counters?.memoryLimitBytes)
        }
    }

    static func inspections(_ lines: [Substring]) -> [(id: Substring, restarts: Int, startedAt: Date?)] {
        lines.compactMap { line in
            let parts = fields(line)
            guard parts.count == 2 || parts.count == 3, !parts[0].isEmpty, let count = Int(parts[1]) else { return nil }
            return (parts[0], count, parts.count == 3 ? dockerDate(parts[2]) : nil)
        }
    }

    static func dockerDate(_ text: Substring) -> Date? {
        let seconds = text.split(separator: ".", maxSplits: 1).first.map { $0.hasSuffix("Z") ? String($0) : $0 + "Z" } ?? ""
        guard let date = try? Date(seconds, strategy: .iso8601), date.timeIntervalSince1970 > 0 else { return nil }
        return date
    }

    static func health(fromStatus status: String) -> ContainerInfo.Health? {
        if status.contains("(unhealthy)") { return .unhealthy }
        if status.contains("(healthy)") { return .healthy }
        if status.contains("(health: starting)") { return .starting }
        return nil
    }

    static func ports(_ text: String) -> [String] {
        var result: [String] = []
        for entry in text.split(separator: ",") {
            let trimmed = entry.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let mapping = trimmed.split(separator: "->", maxSplits: 1)
            let port = mapping.count == 2
                ? "\(mapping[0].split(separator: ":").last ?? "")→\(mapping[1])"
                : trimmed
            if !result.contains(port) { result.append(port) }
        }
        return result
    }

    static let decoder = JSONDecoder()

    static func decode<T: Decodable>(_ type: T.Type, from line: Substring) -> T? {
        guard line.hasPrefix("{") else { return nil }
        return try? decoder.decode(type, from: Data(line.utf8))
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
