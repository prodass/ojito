import SwiftUI
import OjitoCore

enum ContainerSort: CaseIterable, Hashable {
    case cpu, memory, restarts

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "RAM"
        case .restarts: "Reinicios"
        }
    }
}

struct ContainersTab: View {
    let facts: DetailFacts
    let actions: any ServerActions
    let logs: any LogStreaming

    @Environment(MonitorStore.self) private var store
    @State private var trends: [String: ContainerTrend] = [:]

    var body: some View {
        let snapshot = facts.snapshot
        let containers = snapshot?.containers
        let recent = Dictionary((containers ?? []).map { ($0.name, facts.recentRestarts(of: $0.name)) }, uniquingKeysWith: { first, _ in first })
        let memoryTotal = snapshot?.memory.totalBytes ?? 0
        DetailPage {
            if let containers, !containers.isEmpty {
                ContainerKPIs(containers: containers, memoryTotal: memoryTotal, cores: facts.cores,
                              recentRestarts: recent.values.reduce(0, +))
            }
            StaleDimming(freshness: store.freshness(of: .docker, for: facts.server.id), captionAlignment: .top) {
                ContainersSection(server: facts.server, containers: containers, dockerTimedOut: snapshot?.dockerTimedOut ?? false,
                                  memoryTotal: memoryTotal, cores: facts.cores, trends: trends, recentRestarts: recent,
                                  actions: actions, logs: logs, observedAt: snapshot?.timestamp)
            }
        }
        .task(id: snapshot?.sectionDates[.stats]) {
            let next = await ContainerTrend.load(store, serverID: facts.server.id)
            if next != trends { trends = next }
        }
    }
}

private struct ContainerKPIs: View {
    let containers: [ContainerInfo]
    let memoryTotal: UInt64
    let cores: Int?
    let recentRestarts: Int

    private static let columns = [GridItem(.adaptive(minimum: 140), spacing: Theme.Spacing.group, alignment: .top)]

    var body: some View {
        let running = containers.count { $0.state == .running }
        let unhealthy = containers.count { $0.health == .unhealthy }
        let restarting = containers.count { $0.state == .restarting }
        let memory = containers.compactMap(\.memoryBytes).reduce(0, +)
        LazyVGrid(columns: Self.columns, spacing: Theme.Spacing.group) {
            StatTile(label: "Corriendo", value: "\(running)", caption: "de \(containers.count)", state: running == containers.count ? nil : Theme.Colors.warn)
            StatTile(label: "Unhealthy", value: "\(unhealthy)", caption: "health check", state: unhealthy == 0 ? nil : Theme.Colors.danger)
            StatTile(label: "Reiniciándose", value: "\(restarting)", caption: "ahora", state: restarting == 0 ? nil : Theme.Colors.danger)
            StatTile(label: "Reinicios", value: "\(recentRestarts)", caption: "última hora", state: recentRestarts == 0 ? nil : Theme.Colors.warn)
            StatTile(label: "CPU Docker", value: cpuValue, caption: cpuCaption, state: nil)
            StatTile(label: "RAM Docker", value: Format.bytes(memory), caption: "\(Format.percent(Double(memory) / Double(max(memoryTotal, 1)) * 100)) del total", state: nil)
        }
    }

    private var cpuValue: String {
        let total = containers.compactMap(\.cpuPercent).reduce(0, +)
        return Format.percent(cores.map { total / Double(max($0, 1)) } ?? total)
    }

    private var cpuCaption: String {
        cores.map { $0 == 1 ? "del servidor · 1 núcleo" : "del servidor · \($0) núcleos" } ?? "suma · 100 % = 1 núcleo"
    }
}

struct StatTile: View {
    let label: String
    let value: String
    let caption: String
    let state: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            HStack(spacing: Theme.Spacing.tight) {
                Text(label).overlineStyle()
                if let state {
                    Circle().fill(state).frame(width: 6, height: 6)
                }
            }
            Text(value)
                .font(Theme.Fonts.metricBig)
                .foregroundStyle(Theme.Colors.textPrimary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
        }
        .padding(Theme.Spacing.group)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityElement(children: .combine)
    }
}

struct ContainersSection: View {
    let server: ServerConfig
    let containers: [ContainerInfo]?
    var dockerTimedOut = false
    let memoryTotal: UInt64
    let cores: Int?
    let trends: [String: ContainerTrend]
    let recentRestarts: [String: Int]
    let actions: any ServerActions
    let logs: any LogStreaming
    var observedAt: Date?

    @State private var inspected: ContainerInfo?
    @State private var sort = ContainerSort.cpu
    @State private var onlyProblems = false

    var body: some View {
        DetailCard(title: "Contenedores Docker") {
            if let containers, !containers.isEmpty {
                ContainerListControls(sort: $sort, onlyProblems: $onlyProblems)
            }
        } content: {
            content
        }
        .sheet(item: $inspected) { container in
            ContainerInsightsSheet(server: server, containerID: container.id, logs: logs)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch containers {
        case nil where dockerTimedOut:
            ContainerNote(text: "Docker no respondió a tiempo. Se vuelve a consultar en unos segundos.", systemImage: "hourglass")
        case nil:
            ContainerNote(text: "Docker no está instalado o no hay permisos para consultarlo.", systemImage: "shippingbox")
        case let list? where list.isEmpty:
            ContainerNote(text: "Sin contenedores.", systemImage: "tray")
        case let list?:
            ContainerTable(entries: sort.ordered(entries(list), onlyProblems: onlyProblems), scope: .server, actions: actions) {
                inspected = $0.container
            }
        }
    }

    private func entries(_ list: [ContainerInfo]) -> [ContainerTableEntry] {
        list.map {
            ContainerTableEntry(server: server, container: $0, trend: trends[$0.id], recentRestarts: recentRestarts[$0.name] ?? 0,
                                memoryTotal: memoryTotal, cores: cores, observedAt: observedAt)
        }
    }
}

struct ContainerListControls: View {
    @Binding var sort: ContainerSort
    @Binding var onlyProblems: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.inner) {
            Toggle("Solo con problemas", isOn: $onlyProblems)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize()
            GlassSegments(options: ContainerSort.allCases, selection: $sort, style: .title, compact: true) {
                GlassSegmentLabel(title: $0.title, symbol: nil, badge: nil)
            }
            .accessibilityLabel("Ordenar por")
        }
    }
}

struct ContainerNote: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.vertical, 8)
    }
}

struct ContainerTableEntry: Identifiable, Equatable {
    let server: ServerConfig
    let container: ContainerInfo
    let trend: ContainerTrend?
    let recentRestarts: Int
    let memoryTotal: UInt64
    let cores: Int?
    let observedAt: Date?

    var id: String { "\(server.id.uuidString)/\(container.id)" }
}

extension ContainerSort {
    func ordered(_ entries: [ContainerTableEntry], onlyProblems: Bool) -> [ContainerTableEntry] {
        let filtered = onlyProblems ? entries.filter { DetailFacts.needsAttention($0.container) } : entries
        return filtered.sorted { lhs, rhs in
            let left = DetailFacts.needsAttention(lhs.container), right = DetailFacts.needsAttention(rhs.container)
            if left != right { return left }
            switch self {
            case .cpu: return (lhs.container.cpuPercent ?? -1) > (rhs.container.cpuPercent ?? -1)
            case .memory: return (lhs.container.memoryBytes ?? 0) > (rhs.container.memoryBytes ?? 0)
            case .restarts: return Self.restarts(lhs) > Self.restarts(rhs)
            }
        }
    }

    private static func restarts(_ entry: ContainerTableEntry) -> (Int, Int) {
        (entry.recentRestarts, entry.container.restartCount ?? 0)
    }
}

enum ContainerTableScope {
    case server, allServers
}

struct ContainerTable: View {
    let entries: [ContainerTableEntry]
    let scope: ContainerTableScope
    let actions: any ServerActions
    let select: (ContainerTableEntry) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            table
            ScrollView(.horizontal) {
                table.frame(width: ContainerColumns.minimumWidth(scope))
            }
        }
    }

    private var table: some View {
        LazyVStack(spacing: 2) {
            ContainerColumnsHeader(scope: scope)
            if entries.isEmpty {
                ContainerNote(text: "Ningún contenedor con problemas.", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
            }
            ForEach(entries) { entry in
                ContainerRow(entry: entry, scope: scope, actions: actions) {
                    select(entry)
                }
                .equatable()
                .transition(.opacity)
            }
        }
        .frame(minWidth: ContainerColumns.minimumWidth(scope))
        .animation(Theme.Motion.layout, value: entries.map(\.id))
    }
}

private enum ContainerColumns {
    static let state: CGFloat = 124
    static let uptime: CGFloat = 60
    static let restarts: CGFloat = 70
    static let cpu: CGFloat = 104
    static let memory: CGFloat = 138
    static let ports: CGFloat = 92
    static let actions: CGFloat = 90
    static let server: CGFloat = 120
    static let spacing: CGFloat = 12

    static func minimumWidth(_ scope: ContainerTableScope) -> CGFloat {
        scope == .allServers ? 900 + server + spacing : 900
    }
}

private struct ContainerColumnsHeader: View {
    let scope: ContainerTableScope

    var body: some View {
        HStack(spacing: ContainerColumns.spacing) {
            Text("Nombre").frame(maxWidth: .infinity, alignment: .leading)
            if scope == .allServers {
                Text("Servidor").frame(width: ContainerColumns.server, alignment: .leading)
            }
            Text("Estado").frame(width: ContainerColumns.state, alignment: .leading)
            Text("Uptime").frame(width: ContainerColumns.uptime, alignment: .leading)
            Text("Reinicios").frame(width: ContainerColumns.restarts, alignment: .leading)
            Text("CPU").frame(width: ContainerColumns.cpu, alignment: .leading)
            Text("RAM / límite").frame(width: ContainerColumns.memory, alignment: .leading)
            Text("Puertos").frame(width: ContainerColumns.ports, alignment: .leading)
            Color.clear.frame(width: ContainerColumns.actions, height: 1)
        }
        .overlineStyle()
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

private struct ContainerRow: View, Equatable {
    let entry: ContainerTableEntry
    let scope: ContainerTableScope
    let actions: any ServerActions
    let showDetail: () -> Void

    @State private var isHovered = false

    private var container: ContainerInfo { entry.container }
    private var server: ServerConfig { entry.server }
    private var trend: ContainerTrend? { entry.trend }
    private var recentRestarts: Int { entry.recentRestarts }
    private var memoryTotal: UInt64 { entry.memoryTotal }
    private var cores: Int? { entry.cores }

    nonisolated static func == (lhs: ContainerRow, rhs: ContainerRow) -> Bool {
        lhs.entry == rhs.entry && lhs.scope == rhs.scope
    }

    var body: some View {
        let needsAttention = DetailFacts.needsAttention(container)
        HStack(spacing: ContainerColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                Text(container.name)
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(container.image)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if scope == .allServers {
                Text(server.name)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: ContainerColumns.server, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 3) {
                ContainerStateLabel(state: container.state)
                if let health = container.health {
                    Text(Self.healthLabel(health))
                        .font(Theme.Fonts.small)
                        .foregroundStyle(health == .unhealthy ? Theme.Colors.dangerText : Theme.Colors.textTertiary)
                }
            }
            .frame(width: ContainerColumns.state, alignment: .leading)
            Text(container.startedAt.map { DetailTime.duration(from: $0, to: .now) } ?? "—")
                .font(Theme.Fonts.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: ContainerColumns.uptime, alignment: .leading)
            HStack(spacing: 4) {
                Text(container.restartCount.map(String.init) ?? "—")
                    .font(Theme.Fonts.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textSecondary)
                if recentRestarts > 0 {
                    Text("+\(recentRestarts)")
                        .font(Theme.Fonts.badge)
                        .foregroundStyle(Theme.Colors.dangerText)
                        .padding(.horizontal, 5)
                        .background(Theme.Colors.danger.opacity(Theme.badgeFillOpacity), in: Capsule())
                        .help(recentRestarts == 1 ? "1 reinicio en la última hora" : "\(recentRestarts) reinicios en la última hora")
                }
            }
            .frame(width: ContainerColumns.restarts, alignment: .leading)
            HStack(spacing: 8) {
                if let values = trend?.cpu, values.count > 1, container.cpuPercent != nil {
                    MiniSparkline(values: values, color: Theme.Colors.textTertiary, filled: false)
                        .frame(width: 40, height: 16)
                }
                Text(Format.percent(container.cpuPercent))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.usageTextColor(container.cpuPercent.map { $0 / Double(max(cores ?? 1, 1)) }))
                    .numericTransition(container.cpuPercent ?? 0)
            }
            .frame(width: ContainerColumns.cpu, alignment: .leading)
            .help("CPU de los últimos 15 min · 100 % = 1 núcleo")
            memory
                .frame(width: ContainerColumns.memory, alignment: .leading)
            ports
                .frame(width: ContainerColumns.ports, alignment: .leading)
            HStack(spacing: 4) {
                Button(action: showDetail) {
                    Image(systemName: scope == .allServers ? "arrow.up.forward.app" : "waveform.path.ecg.text")
                }
                .buttonStyle(RowActionButtonStyle())
                .help(scope == .allServers ? "Abrir \(server.name) en Contenedores" : "Detalle y logs de \(container.name)")
                ConfirmedActionButton(
                    confirmation: "¿Reiniciar \(container.name) en \(server.name)?",
                    confirmLabel: "Reiniciar"
                ) { isRunning, completions in
                    ActionLabel(title: "Reiniciar", systemImage: "arrow.clockwise", isRunning: isRunning, completions: completions)
                        .labelStyle(.iconOnly)
                } perform: {
                    try await actions.restartContainer(container.name, on: server)
                }
                .help("Reiniciar \(container.name)")
                powerButton
            }
            .frame(width: ContainerColumns.actions, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(rowFill(needsAttention), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .modifier(RowOpensDetail(isEnabled: scope == .allServers, action: showDetail))
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.tap, value: isHovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(container.name)
    }

    @ViewBuilder
    private var powerButton: some View {
        if container.state == .exited || container.state == .created || container.state == .dead {
            ConfirmedActionButton(confirmation: nil, confirmLabel: "Iniciar") { isRunning, completions in
                ActionLabel(title: "Iniciar", systemImage: "play.fill", isRunning: isRunning, completions: completions)
                    .labelStyle(.iconOnly)
            } perform: {
                try await actions.startContainer(container.name, on: server)
            }
            .help("Iniciar \(container.name)")
        } else {
            ConfirmedActionButton(
                confirmation: "¿Detener \(container.name) en \(server.name)?",
                confirmationMessage: "Queda apagado hasta que lo inicies de nuevo. Lo que dependa de él deja de responder.",
                confirmLabel: "Detener",
                isDestructive: true
            ) { isRunning, completions in
                ActionLabel(title: "Detener", systemImage: "stop.fill", isRunning: isRunning, completions: completions)
                    .labelStyle(.iconOnly)
            } perform: {
                try await actions.stopContainer(container.name, on: server)
            }
            .help("Detener \(container.name)")
        }
    }

    @ViewBuilder
    private var memory: some View {
        if let used = container.memoryBytes ?? trend?.lastMemory {
            let limit = memoryLimit
            let fraction = Double(used) / Double(max(limit, 1))
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Format.bytes(used)) / \(Format.bytes(limit))")
                    .font(Theme.Fonts.caption)
                    .monospacedDigit()
                    .foregroundStyle(fraction >= 0.9 ? Theme.Colors.dangerText : Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .help(container.memoryBytes == nil ? "Último valor antes de que el contenedor saliera" : "Uso contra el límite del contenedor")
                CapacityBar(fraction: fraction, color: Theme.usageColor(fraction * 100))
            }
        } else {
            Text("—")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
    }

    private var ports: some View {
        HStack(spacing: 4) {
            Text(container.ports.first ?? "—")
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if container.ports.count > 1 {
                Text("+\(container.ports.count - 1)")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .help(container.ports.joined(separator: "\n"))
    }

    private var memoryLimit: UInt64 {
        guard let limit = container.memoryLimitBytes, limit > 0, memoryTotal == 0 || limit < memoryTotal else { return memoryTotal }
        return limit
    }

    private func rowFill(_ needsAttention: Bool) -> Color {
        if isHovered { return Theme.Colors.surfaceHover }
        return needsAttention ? Theme.Colors.danger.opacity(0.07) : .clear
    }

    static func healthLabel(_ health: ContainerInfo.Health) -> String {
        switch health {
        case .healthy: "healthy"
        case .unhealthy: "unhealthy"
        case .starting: "iniciando"
        }
    }
}

private struct RowOpensDetail: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture(perform: action)
                .pointerStyle(.link)
                .accessibilityAction(named: "Abrir en el Detalle", action)
        } else {
            content
        }
    }
}

struct ContainerStateLabel: View {
    let state: ContainerInfo.State

    var body: some View {
        let color = Self.color(state)
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .shadow(color: color.opacity(0.8), radius: 3)
                .accessibilityHidden(true)
            Text(Self.label(state))
                .contentTransition(.interpolate)
        }
        .font(Theme.Fonts.badge)
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(Theme.badgeFillOpacity), in: Capsule())
        .animation(Theme.Motion.state, value: state)
    }

    static func label(_ state: ContainerInfo.State) -> String {
        switch state {
        case .running: "Corriendo"
        case .restarting: "Reiniciando"
        case .exited: "Detenido"
        case .paused: "Pausado"
        case .created: "Creado"
        case .dead: "Muerto"
        case .unknown: "Desconocido"
        }
    }

    static func color(_ state: ContainerInfo.State) -> Color {
        switch state {
        case .running: Theme.Colors.ok
        case .restarting, .paused: Theme.Colors.warn
        case .dead: Theme.Colors.danger
        case .exited, .created, .unknown: Theme.Colors.textTertiary
        }
    }
}
