import SwiftUI
import OjitoCore

struct WorkloadsCard: View {
    let snapshot: MetricsSnapshot?
    let dockerCPU: [ChartPoint]
    let dockerMemory: [ChartPoint]
    let open: (DetailTab) -> Void

    var body: some View {
        DetailCard(title: "Cargas") {
            VStack(spacing: 0) {
                WorkloadRow(title: "Contenedores", tab: .containers, open: open) { containers }
                RowSeparator()
                if snapshot?.containers?.isEmpty == false {
                    WorkloadRow(title: "Docker CPU", tab: .containers, open: open) { dockerCPURow }
                    RowSeparator()
                    WorkloadRow(title: "Docker RAM", tab: .containers, open: open) { dockerMemoryRow }
                    RowSeparator()
                }
                WorkloadRow(title: "Servicios", tab: .servicesAndDisks, open: open) { services }
                RowSeparator()
                WorkloadRow(title: "Tráfico", tab: .traffic, open: open) { traffic }
            }
        }
    }

    @ViewBuilder
    private var containers: some View {
        if let list = snapshot?.containers, !list.isEmpty {
            let running = list.count { $0.state == .running }
            let troubled = list.filter(DetailFacts.needsAttention)
            HStack(spacing: Theme.Spacing.tight) {
                Text("\(running) de \(list.count) corriendo")
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let first = troubled.first {
                    StateNote(text: troubled.count == 1 ? "\(first.name) con problemas" : "\(troubled.count) con problemas", color: Theme.Colors.dangerText)
                }
            }
        } else {
            Text(snapshot?.containers == nil ? (snapshot?.dockerTimedOut == true ? "Docker no respondió" : "Docker no disponible") : "Sin contenedores")
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    @ViewBuilder
    private var dockerCPURow: some View {
        if let cpu = snapshot?.dockerCPUPercentOfServer ?? dockerCPU.last?.value {
            HStack(spacing: Theme.Spacing.inner) {
                Text("\(Format.percent(cpu)) del servidor")
                    .foregroundStyle(Theme.Colors.textPrimary)
                WorkloadSpark(points: dockerCPU)
            }
        } else {
            Text("Sin datos todavía")
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    @ViewBuilder
    private var dockerMemoryRow: some View {
        if let memory = snapshot?.dockerMemoryBytes ?? dockerMemory.last?.value {
            let total = Double(snapshot?.memory.totalBytes ?? 0)
            HStack(spacing: Theme.Spacing.inner) {
                Text(Format.bytes(UInt64(memory)))
                    .foregroundStyle(Theme.Colors.textPrimary)
                if total > 0 {
                    Text("\(Format.percent(memory / total * 100)) del total")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                WorkloadSpark(points: dockerMemory)
            }
        } else {
            Text("Sin datos todavía")
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    @ViewBuilder
    private var services: some View {
        let list = snapshot?.services ?? []
        if list.isEmpty {
            Text("Sin servicios")
                .foregroundStyle(Theme.Colors.textSecondary)
        } else {
            let failed = list.filter { $0.state == .failed }
            HStack(spacing: Theme.Spacing.tight) {
                Text("\(list.count { $0.state == .active }) de \(list.count) activos")
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let first = failed.first {
                    StateNote(text: failed.count == 1 ? "\(first.name) caído" : "\(failed.count) caídos", color: Theme.Colors.dangerText)
                }
            }
        }
    }

    @ViewBuilder
    private var traffic: some View {
        if let traffic = snapshot?.traffic, traffic.access == .available, traffic.statuses.total > 0 {
            let now = snapshot?.timestamp ?? .now
            let errors = traffic.serverErrorPercent(at: now) ?? 0
            HStack(spacing: Theme.Spacing.inner) {
                Text("\(traffic.requestsPerMinute(at: now)) req/min")
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("\(Format.percent(errors)) 5xx")
                    .foregroundStyle(errors >= ServerHealth.serverErrorPercent ? Theme.Colors.dangerText : Theme.Colors.textSecondary)
                MiniSparkline(values: traffic.minutes.suffix(30).map { Double($0.requests) }, color: Theme.Colors.textTertiary, filled: false)
                    .frame(width: WorkloadMetrics.sparkWidth, height: WorkloadMetrics.sparkHeight)
                    .help("Pedidos por minuto, últimos 30 min")
            }
        } else {
            Text(traffic: snapshot?.traffic)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

private extension Text {
    init(traffic: TrafficSummary?) {
        switch traffic?.access {
        case nil: self.init("Sin access.log de nginx")
        case .denied: self.init("Sin permiso para leer nginx")
        case .available: self.init("Sin pedidos todavía")
        }
    }
}

private struct WorkloadRow<Value: View>: View {
    let title: String
    let tab: DetailTab
    let open: (DetailTab) -> Void
    @ViewBuilder let value: Value

    @State private var isHovered = false

    var body: some View {
        Button {
            open(tab)
        } label: {
            HStack(spacing: Theme.Spacing.inner) {
                Text(title)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: WorkloadMetrics.title, alignment: .leading)
                value
                    .lineLimit(1)
                Spacer(minLength: Theme.Spacing.tight)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHovered ? Theme.Colors.textSecondary : Theme.Colors.textTertiary)
            }
            .font(Theme.Fonts.body)
            .monospacedDigit()
            .frame(minHeight: WorkloadMetrics.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.tap, value: isHovered)
        .help("Abrir \(tab.title) (⌘\(tab.shortcutNumber))")
    }
}

private struct WorkloadSpark: View {
    let points: [ChartPoint]

    var body: some View {
        if points.count > 1 {
            MiniSparkline(values: points.map(\.value), color: Theme.Colors.textTertiary, filled: false)
                .frame(width: WorkloadMetrics.sparkWidth, height: WorkloadMetrics.sparkHeight)
                .help("Últimos 15 min")
        }
    }
}

private struct StateNote: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).foregroundStyle(color)
        }
    }
}

struct RowSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Theme.Colors.hairline)
            .frame(height: 1)
    }
}

enum WorkloadMetrics {
    static let title: CGFloat = 96
    static let rowHeight: CGFloat = 44
    static let sparkWidth: CGFloat = 64
    static let sparkHeight: CGFloat = 16
}
