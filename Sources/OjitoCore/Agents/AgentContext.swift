import Foundation

public enum AgentContext {
    public static let maxBytes = 24_000
    static let redaction = "[oculto]"
    static let containerLimit = 40
    static let serviceLimit = 30
    static let processLimit = 5
    static let eventLimit = 10
    static let trafficWindow: TimeInterval = 15 * 60

    public struct Input: Sendable {
        public var server: ServerConfig
        public var status: ServerStatus
        public var snapshot: MetricsSnapshot?
        public var alerts: [ActiveAlert]
        public var events: [ServerEvent]
        public var cpuHistory: [HistoryPoint]
        public var memoryHistory: [HistoryPoint]
        public var focus: String?
        public var now: Date

        public init(server: ServerConfig, status: ServerStatus, snapshot: MetricsSnapshot?, alerts: [ActiveAlert],
                    events: [ServerEvent], cpuHistory: [HistoryPoint], memoryHistory: [HistoryPoint], focus: String?, now: Date) {
            self.server = server
            self.status = status
            self.snapshot = snapshot
            self.alerts = alerts
            self.events = events
            self.cpuHistory = cpuHistory
            self.memoryHistory = memoryHistory
            self.focus = focus
            self.now = now
        }
    }

    public static func text(for input: Input) -> String {
        var sections = [header(input)]
        if let snapshot = input.snapshot {
            sections.append(system(snapshot, now: input.now))
        }
        sections.append(history(cpu: input.cpuHistory, memory: input.memoryHistory))
        sections.append(alerts(input.alerts.filter { $0.server.id == input.server.id }, now: input.now))
        sections.append(events(input.events, now: input.now))
        if let snapshot = input.snapshot {
            sections.append(containers(snapshot))
            sections.append(services(snapshot.services))
            sections.append(processes(snapshot.processes))
            sections.append(traffic(snapshot.traffic, now: input.now))
        }
        if let focus = input.focus?.trimmingCharacters(in: .whitespacesAndNewlines), !focus.isEmpty {
            sections.append("Pregunta del usuario: \(focus)")
        }
        let text = sections.filter { !$0.isEmpty }.joined(separator: "\n\n")
        return bounded(redacted(text, for: input.server))
    }

    public static func historySummary(server: ServerConfig, cpu: [HistoryPoint], memory: [HistoryPoint], events: [ServerEvent], now: Date) -> String {
        let rows = [("CPU", cpu), ("Memoria", memory)].compactMap { name, points in
            summary(points).map { "- \(name): \($0)" }
        }
        let history = rows.isEmpty ? "Historial (últimas 24 h): sin datos todavía" : (["Historial (últimas 24 h)"] + rows).joined(separator: "\n")
        let text = [history, self.events(events, now: now)].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return bounded(redacted(text, for: server))
    }

    private static func header(_ input: Input) -> String {
        var lines = ["Servidor: \(input.server.name)", "Estado: \(describe(input.status, now: input.now))"]
        if let snapshot = input.snapshot {
            lines.append("Datos tomados hace \(duration(input.now.timeIntervalSince(snapshot.timestamp))).")
        } else {
            lines.append("Todavía no hay métricas de este servidor.")
        }
        return lines.joined(separator: "\n")
    }

    private static func system(_ snapshot: MetricsSnapshot, now: Date) -> String {
        var lines = ["Sistema"]
        var identity = ["SO: \(snapshot.osName ?? "desconocido")"]
        if let cores = snapshot.cpuCores { identity.append("núcleos: \(cores)") }
        identity.append("encendido hace \(duration(snapshot.uptime))")
        lines.append("- " + identity.joined(separator: " · "))
        let load = String(format: "%.2f / %.2f / %.2f", snapshot.load.one, snapshot.load.five, snapshot.load.fifteen)
        lines.append("- CPU: \(snapshot.cpuPercent.map(percent) ?? "sin dato") · load \(load)")
        lines.append("- Memoria: \(usage(snapshot.memory)) · swap \(usage(snapshot.swap))")
        for disk in snapshot.disks {
            lines.append("- Disco \(disk.mountPoint): \(percent(disk.percent)) (\(gib(disk.usedBytes)) de \(gib(disk.totalBytes)))")
        }
        if let network = snapshot.network {
            lines.append("- Red: entrada \(rate(network.rxBytesPerSecond)) · salida \(rate(network.txBytesPerSecond))")
        }
        if snapshot.dockerTimedOut {
            lines.append("- Docker no respondió a tiempo en la última consulta.")
        }
        return lines.joined(separator: "\n")
    }

    private static func history(cpu: [HistoryPoint], memory: [HistoryPoint]) -> String {
        let rows = [("CPU", cpu), ("Memoria", memory)].compactMap { name, points in
            summary(points).map { "- \(name): \($0)" }
        }
        guard !rows.isEmpty else { return "" }
        return (["Historial (última hora)"] + rows).joined(separator: "\n")
    }

    private static func summary(_ points: [HistoryPoint]) -> String? {
        let values = points.map(\.value)
        guard let low = values.min(), let high = values.max(), let last = values.last else { return nil }
        let average = values.reduce(0, +) / Double(values.count)
        return "mín \(percent(low)) · prom \(percent(average)) · máx \(percent(high)) · ahora \(percent(last))"
    }

    private static func alerts(_ alerts: [ActiveAlert], now: Date) -> String {
        guard !alerts.isEmpty else { return "Alertas activas: ninguna" }
        let rows = alerts.map { alert in
            let what = switch alert.kind {
            case .down: "no responde"
            case .attention(let reason): describe(reason)
            }
            return "- \(what) · desde hace \(duration(now.timeIntervalSince(alert.since)))"
        }
        return (["Alertas activas"] + rows).joined(separator: "\n")
    }

    private static func events(_ events: [ServerEvent], now: Date) -> String {
        let recent = events.sorted { $0.start > $1.start }.prefix(eventLimit)
        guard !recent.isEmpty else { return "" }
        let rows = recent.map { event in
            let what = switch event.kind {
            case .alert(let reason): describe(reason)
            case .outage: "caída"
            case let .restart(container, count): "reinicio de \(container) (\(count))"
            }
            var row = "- \(what) · hace \(duration(now.timeIntervalSince(event.start)))"
            if let lasted = event.duration { row += " · duró \(duration(lasted))" } else if event.isOpen { row += " · sigue abierto" }
            return row
        }
        return (["Eventos recientes"] + rows).joined(separator: "\n")
    }

    private static func containers(_ snapshot: MetricsSnapshot) -> String {
        guard let containers = snapshot.containers else {
            return snapshot.dockerTimedOut ? "" : "Contenedores: sin Docker o sin acceso"
        }
        guard !containers.isEmpty else { return "Contenedores: ninguno" }
        let ordered = containers.sorted { lhs, rhs in
            let left = needsAttention(lhs), right = needsAttention(rhs)
            return left != right ? left : lhs.name < rhs.name
        }
        var rows = ordered.prefix(containerLimit).map { container in
            var parts = [container.name, image(container.image), container.state.rawValue]
            if let health = container.health { parts.append(health.rawValue) }
            if let cpu = container.cpuPercent { parts.append("CPU \(percent(cpu))") }
            if let memory = container.memoryBytes { parts.append("memoria \(mib(memory))") }
            if let restarts = container.restartCount, restarts > 0 { parts.append("reinicios: \(restarts)") }
            return "- " + parts.joined(separator: " · ")
        }
        if containers.count > containerLimit { rows.append("- … y \(containers.count - containerLimit) más") }
        return (["Contenedores (\(containers.count))"] + rows).joined(separator: "\n")
    }

    private static func needsAttention(_ container: ContainerInfo) -> Bool {
        container.state != .running || container.health == .unhealthy || (container.restartCount ?? 0) > 0
    }

    private static func services(_ services: [ServiceInfo]) -> String {
        guard !services.isEmpty else { return "" }
        let ordered = services.sorted { lhs, rhs in
            (lhs.state == .failed) != (rhs.state == .failed) ? lhs.state == .failed : lhs.name < rhs.name
        }
        let rows = ordered.prefix(serviceLimit).map { "- \($0.name): \($0.state.rawValue)" }
        return (["Servicios"] + rows).joined(separator: "\n")
    }

    private static func processes(_ processes: [ProcessUsage]?) -> String {
        guard let processes, !processes.isEmpty else { return "" }
        let rows = processes.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(processLimit).map {
            "- \($0.name): CPU \(percent($0.cpuPercent)) · memoria \(percent($0.memoryPercent))"
        }
        return (["Procesos con más CPU"] + rows).joined(separator: "\n")
    }

    private static func traffic(_ traffic: TrafficSummary?, now: Date) -> String {
        guard let traffic, traffic.access == .available else { return "" }
        let window = traffic.window(trafficWindow, endingAt: now)
        let statuses = traffic.statuses
        return [
            "Tráfico HTTP (últimos 15 min)",
            "- \(window.requests) pedidos · \(window.serverErrors) errores 5xx",
            "- Códigos acumulados: 2xx \(statuses.success) · 3xx \(statuses.redirect) · 4xx \(statuses.clientError) · 5xx \(statuses.serverError)",
        ].joined(separator: "\n")
    }

    private static func describe(_ status: ServerStatus, now: Date) -> String {
        switch status {
        case .unknown: "sin datos todavía"
        case .online: "en línea"
        case .attention(let reasons): "atención: " + reasons.map(describe).joined(separator: "; ")
        case .down(let since): "no responde desde hace \(duration(now.timeIntervalSince(since)))"
        }
    }

    private static func describe(_ reason: AttentionReason) -> String {
        switch reason {
        case .cpuHigh(let value): "CPU al \(percent(value))"
        case .memoryHigh(let value): "memoria al \(percent(value))"
        case let .diskHigh(mountPoint, value): "disco \(mountPoint) al \(percent(value))"
        case .serviceFailed(let name): "servicio \(name) fallido"
        case let .containerUnhealthy(name, state): "contenedor \(name) en estado \(state.rawValue)"
        case let .containerRestartLoop(name, restarts): "contenedor \(name) reiniciando en bucle (\(restarts) reinicios)"
        case .containerHealthCheckFailed(let name): "contenedor \(name) con health check fallido"
        case .serverErrorsHigh(let value): "errores 5xx al \(percent(value)) de los pedidos"
        case .recorderModified: "el script del grabador cambió por fuera de Ojito"
        case .connectionRejected(let rejection): "conexión SSH rechazada (\(describe(rejection)))"
        }
    }

    private static func describe(_ rejection: ConnectionRejection) -> String {
        switch rejection {
        case .hostKeyChanged: "la llave del servidor cambió"
        case .permissionDenied: "el servidor rechazó la autenticación"
        case .localCredential: "falta la credencial en esta Mac"
        case .unsupported: "método de conexión no soportado"
        }
    }

    private static func image(_ reference: String) -> String {
        let withoutDigest = reference.split(separator: "@", maxSplits: 1).first.map(String.init) ?? reference
        return withoutDigest.split(separator: "/").last.map(String.init) ?? withoutDigest
    }

    private static func redacted(_ text: String, for server: ServerConfig) -> String {
        redact(text, for: server)
    }

    static func redact(_ text: String, for server: ServerConfig) -> String {
        var result = text
        if case .privateKeyFile(let path) = server.auth {
            for secret in [path, URL(filePath: path).lastPathComponent].filter({ $0.count >= minimumSecretLength }) {
                result = result.replacingOccurrences(of: secret, with: redaction)
            }
        }
        result = replacingHost(server.host, in: result)
        result = replacingWord(server.username, in: result, caseInsensitive: false, minimumLength: 1)
        result = result.replacing(#/\b(?:\d{1,3}\.){3}\d{1,3}\b/#, with: redaction)
        return replacing(ipv6, in: result)
    }

    private static let minimumSecretLength = 3

    private static let ipv6 = try! NSRegularExpression(pattern: """
        (?<![0-9A-Za-z:])(?:[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){7}|(?:[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4})*)?::\
        (?:[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4})*)?)(?![0-9A-Za-z:])
        """)

    private static let wordStart = #"(?<![A-Za-z0-9_.\-])"#
    private static let wordEnd = #"(?![A-Za-z0-9_\-]|\.[A-Za-z0-9])"#

    private static func replacingHost(_ host: String, in text: String) -> String {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard host.contains(where: \.isLetter), host.count >= minimumSecretLength else {
            return replacingWord(host, in: text, caseInsensitive: true)
        }
        let pattern = wordStart + #"(?:[A-Za-z0-9\-]+\.)*"# + NSRegularExpression.escapedPattern(for: host) + wordEnd
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        return replacing(regex, in: text)
    }

    private static func replacingWord(_ word: String, in text: String, caseInsensitive: Bool, minimumLength: Int = minimumSecretLength) -> String {
        let word = word.trimmingCharacters(in: .whitespaces)
        guard word.count >= minimumLength else { return text }
        let pattern = wordStart + NSRegularExpression.escapedPattern(for: word) + wordEnd
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else { return text }
        return replacing(regex, in: text)
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                       withTemplate: NSRegularExpression.escapedTemplate(for: redaction))
    }

    private static func bounded(_ text: String) -> String {
        guard text.utf8.count > maxBytes else { return text }
        var result = Substring(text)
        while result.utf8.count > maxBytes { result = result.dropLast() }
        return String(result)
    }

    private static func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    private static func usage(_ memory: MemoryUsage) -> String {
        "\(percent(memory.percent)) (\(gib(memory.usedBytes)) de \(gib(memory.totalBytes)))"
    }

    private static func gib(_ bytes: UInt64) -> String {
        String(format: "%.1f GiB", Double(bytes) / 1_073_741_824)
    }

    private static func mib(_ bytes: UInt64) -> String {
        String(format: "%.0f MiB", Double(bytes) / 1_048_576)
    }

    private static func rate(_ bytesPerSecond: Double) -> String {
        bytesPerSecond >= 1_048_576
            ? String(format: "%.1f MiB/s", bytesPerSecond / 1_048_576)
            : String(format: "%.1f KiB/s", bytesPerSecond / 1024)
    }

    private static func duration(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 1 { return "menos de 1 min" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) h" }
        return "\(hours / 24) d"
    }
}
