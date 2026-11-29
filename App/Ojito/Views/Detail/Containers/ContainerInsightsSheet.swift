import SwiftUI
import OjitoCore

struct ContainerInsightsSheet: View {
    let server: ServerConfig
    let containerID: String
    let logs: any LogStreaming

    @Environment(MonitorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var history = ContainerUsageHistory()

    private var container: ContainerInfo? {
        store.live(server.id).snapshot?.containers?.first { $0.id == containerID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let container {
                ContainerFacts(container: container)
                ContainerUsageCharts(history: history)
                LiveLogsView(source: .container(container.name), server: server, logs: logs)
                    .frame(minHeight: 260)
            } else {
                EmptyState(title: "El contenedor ya no está", systemImage: "shippingbox", message: "Puede que lo hayan borrado o recreado con otro ID.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(20)
        .frame(minWidth: 820, minHeight: 680)
        .environment(\.locale, Format.locale)
        .onChange(of: store.live(server.id).lastUpdate, initial: true) {
            if let container, let date = store.live(server.id).snapshot?.timestamp { history.record(container, at: date) }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox.fill")
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(container?.name ?? containerID)
                    .font(Theme.Fonts.cardTitle)
                Text("\(container?.image ?? "") · \(server.name)")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Cerrar") { dismiss() }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
        }
    }
}

struct ContainerUsageHistory {
    static let capacity = 180

    struct Sample: Identifiable {
        var date: Date
        var cpu: Double?
        var memory: UInt64?
        var id: Date { date }
    }

    private(set) var samples: [Sample] = []

    mutating func record(_ container: ContainerInfo, at date: Date) {
        guard container.cpuPercent != nil || container.memoryBytes != nil, samples.last?.date != date else { return }
        samples.append(Sample(date: date, cpu: container.cpuPercent, memory: container.memoryBytes))
        if samples.count > Self.capacity { samples.removeFirst(samples.count - Self.capacity) }
    }
}

private struct ContainerFacts: View {
    let container: ContainerInfo

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            HStack(alignment: .top, spacing: 28) {
                fact("Estado") { HealthLabel(container: container) }
                fact("Activo hace") { value(uptime(now: context.date)) }
                fact("Reinicios") { value(container.restartCount.map { "\($0)" } ?? "—") }
                fact("Puertos") {
                    Text(container.ports.isEmpty ? "Sin publicar" : container.ports.joined(separator: "  "))
                        .font(Theme.Fonts.mono)
                        .foregroundStyle(container.ports.isEmpty ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
            }
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private func fact(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).overlineStyle()
            content()
        }
        .accessibilityElement(children: .combine)
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(Theme.Fonts.metricSmall)
            .foregroundStyle(Theme.Colors.textPrimary)
    }

    private func uptime(now: Date) -> String {
        guard container.state == .running, let startedAt = container.startedAt else { return "—" }
        return Format.uptime(max(0, now.timeIntervalSince(startedAt)))
    }
}

private struct HealthLabel: View {
    let container: ContainerInfo

    var body: some View {
        Label(text, systemImage: symbol)
            .font(Theme.Fonts.bodyMedium)
            .foregroundStyle(color)
            .contentTransition(.symbolEffect(.replace))
    }

    private var text: String {
        switch (container.state, container.health) {
        case (.running, .unhealthy?): "Unhealthy"
        case (.running, .starting?): "Chequeando salud"
        case (.running, .healthy?): "Healthy"
        case (.running, nil): "Corriendo"
        case (.restarting, _): "Reiniciando"
        case (.paused, _): "Pausado"
        case (.exited, _), (.dead, _): "Detenido"
        case (.created, _): "Creado"
        case (.unknown, _): "Desconocido"
        }
    }

    private var symbol: String {
        switch (container.state, container.health) {
        case (.running, .unhealthy?): "heart.slash.fill"
        case (.running, .starting?): "heart.text.clipboard"
        case (.running, _): "heart.fill"
        case (.restarting, _): "arrow.clockwise"
        default: "stop.circle"
        }
    }

    private var color: Color {
        switch (container.state, container.health) {
        case (.running, .unhealthy?): Theme.Colors.dangerText
        case (.running, .starting?): Theme.Colors.warnText
        case (.running, _): Theme.Colors.ok
        case (.restarting, _), (.dead, _): Theme.Colors.warnText
        default: Theme.Colors.textSecondary
        }
    }
}

private struct ContainerUsageCharts: View {
    let history: ContainerUsageHistory

    var body: some View {
        let samples = history.samples
        let window = (samples.first?.date ?? .now)...max(samples.last?.date ?? .now, (samples.first?.date ?? .now) + 60)
        let cpu = samples.compactMap { sample in sample.cpu.map { ChartPoint(date: sample.date, value: $0) } }
        let memory = samples.compactMap { sample in sample.memory.map { ChartPoint(date: sample.date, value: Double($0)) } }
        HStack(spacing: Theme.Metrics.cardGap) {
            MetricChartCard(
                title: "CPU", value: Format.percent(cpu.last?.value), numericValue: cpu.last?.value ?? 0,
                footnote: footnote, points: cpu, color: Theme.Colors.accent,
                domain: 0...max(100, cpu.map(\.value).max() ?? 0), window: window)
            MetricChartCard(
                title: "RAM", value: memory.last.map { Format.bytes(UInt64($0.value)) } ?? "—", numericValue: memory.last?.value ?? 0,
                footnote: footnote, points: memory, color: Theme.Colors.memory,
                domain: 0...max(1, (memory.map(\.value).max() ?? 0) * 1.25), window: window)
        }
    }

    private var footnote: String {
        history.samples.count < 2 ? "Se mide mientras esta vista está abierta" : "Desde que abriste esta vista"
    }
}

#Preview {
    ContainerInsightsSheet(server: PreviewData.server, containerID: "a2", logs: MockLogStream())
        .environment(MonitorStore.bootstrap())
        .background(AmbientBackground(mood: .calm))
}
