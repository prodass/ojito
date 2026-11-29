import SwiftUI
import OjitoCore

struct ServicesSection: View {
    let server: ServerConfig
    let services: [ServiceInfo]
    let actions: any ServerActions
    let logs: any LogStreaming

    @State private var logsTarget: ServiceInfo?

    private static let columns = [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)]

    var body: some View {
        let failed = services.filter { $0.state == .failed }
        let others = services.filter { $0.state != .failed }
        DetailCard(title: "Servicios systemd", tint: failed.isEmpty ? nil : Theme.Colors.danger) {
            Text("\(services.count { $0.state == .active }) de \(services.count) activos")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        } content: {
            if services.isEmpty {
                Text("Sin servicios para mostrar.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.group) {
                    if !failed.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                            Text("Caídos").overlineStyle()
                            ForEach(failed) { service in
                                FailedServiceRow(service: service, server: server, actions: actions) { logsTarget = service }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                        Text(failed.isEmpty ? "Todos" : "Resto").overlineStyle()
                        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 8) {
                            ForEach(others) { service in
                                ConfirmedActionButton(
                                    confirmation: "¿Reiniciar \(service.name) en \(server.name)?",
                                    confirmLabel: "Reiniciar",
                                    appearance: .plain
                                ) { isRunning, completions in
                                    ServiceChip(service: service, isRunning: isRunning, completions: completions)
                                } perform: {
                                    try await actions.restartService(service.name, on: server)
                                }
                                .help("Reiniciar \(service.name)")
                                .contextMenu {
                                    Button("Ver logs", systemImage: "text.alignleft") { logsTarget = service }
                                }
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $logsTarget) { service in
            ServiceLogsSheet(service: service, server: server, logs: logs)
        }
    }
}

private struct FailedServiceRow: View {
    let service: ServiceInfo
    let server: ServerConfig
    let actions: any ServerActions
    let showLogs: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(Theme.Colors.danger)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(service.name)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("failed según systemd")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.dangerText)
            }
            Spacer(minLength: 8)
            Button("Ver logs", systemImage: "text.alignleft", action: showLogs)
                .buttonStyle(RowActionButtonStyle())
            ConfirmedActionButton(
                title: "Reiniciar", systemImage: "arrow.clockwise",
                confirmation: "¿Reiniciar \(service.name) en \(server.name)?", confirmLabel: "Reiniciar"
            ) {
                try await actions.restartService(service.name, on: server)
            }
        }
        .padding(.horizontal, Theme.Spacing.inner)
        .padding(.vertical, 8)
        .background(Theme.Colors.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

struct DisksSection: View {
    let disks: [DiskUsage]
    let history: [String: [ChartPoint]]
    let threshold: Double

    var body: some View {
        DetailCard(title: "Discos") {
            Text(disks.count == 1 ? "1 punto de montaje" : "\(disks.count) puntos de montaje")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        } content: {
            if disks.isEmpty {
                Text("Sin discos para mostrar.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                VStack(spacing: Theme.Spacing.column) {
                    ForEach(disks.sorted { $0.percent > $1.percent }, id: \.mountPoint) { disk in
                        DiskRow(disk: disk, history: history[disk.mountPoint] ?? [], threshold: threshold)
                    }
                }
            }
        }
    }
}

private struct ServiceChip: View {
    let service: ServiceInfo
    let isRunning: Bool
    let completions: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var isHovered = false

    var body: some View {
        let color = dotColor
        HStack(spacing: 7) {
            Image(systemName: "circle.fill")
                .resizable()
                .frame(width: 6, height: 6)
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.8), radius: 3)
                .symbolEffect(.pulse, isActive: isFailed && isVisible && !reduceMotion)
                .accessibilityHidden(true)
            Text(service.name)
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            if service.state != .active {
                Text(label)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(isFailed ? Theme.Colors.dangerText : Theme.Colors.textSecondary)
            }
            if isHovered || isRunning {
                Image(systemName: "arrow.clockwise")
                    .imageScale(.small)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .symbolEffect(.rotate, isActive: isRunning && !reduceMotion)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(fill, in: Capsule())
        .overlay { Capsule().strokeBorder(isFailed ? Theme.Colors.danger.opacity(Theme.alertStrokeOpacity) : Theme.Colors.hairline, lineWidth: 1) }
        .contentShape(Capsule())
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.state, value: service.state)
        .animation(Theme.Motion.tap, value: isHovered)
        .animation(Theme.Motion.tap, value: isRunning)
        .symbolEffect(.bounce, value: completions)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(service.name)
        .accessibilityValue(label)
        .accessibilityHint("Reinicia el servicio después de confirmar")
    }

    private var fill: Color {
        if isFailed { return Theme.Colors.danger.opacity(Theme.badgeFillOpacity) }
        return isHovered ? Theme.Colors.surfaceHover : Theme.Colors.surface
    }

    private var isFailed: Bool { service.state == .failed }

    private var label: String {
        switch service.state {
        case .active: "activo"
        case .inactive: "inactivo"
        case .failed: "falló"
        case .activating: "iniciando"
        case .unknown: "desconocido"
        }
    }

    private var dotColor: Color {
        switch service.state {
        case .active: Theme.Colors.ok
        case .failed: Theme.Colors.danger
        case .activating: Theme.Colors.warn
        case .inactive, .unknown: Theme.Colors.textTertiary
        }
    }
}

private struct DiskRow: View {
    let disk: DiskUsage
    let history: [ChartPoint]
    let threshold: Double

    var body: some View {
        let trend = history.map(\.value)
        let days = DiskForecast.daysUntilFull(history.map(HistoryPoint.init))
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            HStack(alignment: .firstTextBaseline) {
                Text(disk.mountPoint)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Text(Format.percent(disk.percent))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(disk.percent >= threshold ? Theme.Colors.dangerText : Theme.usageTextColor(disk.percent))
                    .numericTransition(disk.percent)
            }
            UsageTrack(percent: disk.percent)
            HStack {
                Text("Usado \(Format.bytes(disk.usedBytes))")
                Spacer()
                Text("Libre \(Format.bytes(disk.freeBytes))")
            }
            .font(Theme.Fonts.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.Colors.textSecondary)
            HStack(spacing: 10) {
                if trend.count > 1 {
                    MiniSparkline(values: trend, color: Theme.Colors.disk)
                        .frame(width: 120, height: 22)
                }
                Text(spanLabel(trend))
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.textTertiary)
                Spacer()
                if let days {
                    Text(DiskSeries.fillText(days))
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(days < 14 ? Theme.Colors.warnText : Theme.Colors.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Disco \(disk.mountPoint)")
        .accessibilityValue("Usado \(Format.bytes(disk.usedBytes)), libre \(Format.bytes(disk.freeBytes)), \(Format.percent(disk.percent))\(days.map { ", \(DiskSeries.fillText($0))" } ?? "")")
    }

    private func spanLabel(_ trend: [Double]) -> String {
        guard let first = history.first, let last = history.last, trend.count > 1 else { return "sin historial todavía" }
        return "últimas \(DiskSeries.spanText(last.date.timeIntervalSince(first.date))) · \(Trend(trend).label)"
    }
}

#Preview {
    DetailColumns {
        ServicesSection(server: PreviewData.server, services: PreviewData.snapshot.services, actions: MockMetricsSource(), logs: MockLogStream())
        DisksSection(disks: PreviewData.snapshot.disks, history: [:], threshold: 90)
    }
    .padding(24)
    .frame(width: 900)
    .background(AmbientBackground(mood: .calm))
}
