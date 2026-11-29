import SwiftUI
import OjitoCore

struct ContainersSection: View {
    let server: ServerConfig
    let containers: [ContainerInfo]?
    var dockerTimedOut = false
    let actions: any ServerActions
    let logs: any LogStreaming
    var onVisibleChange: (Set<String>) -> Void = { _ in }
    var onInspect: (String?) -> Void = { _ in }

    @State private var inspected: ContainerInfo?
    @State private var visible: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label("Contenedores Docker", systemImage: "shippingbox")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(summary)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .contentTransition(.opacity)
            }
            content
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .sheet(item: $inspected) { container in
            ContainerInsightsSheet(server: server, containerID: container.id, logs: logs)
        }
        .onChange(of: inspected?.id) { onInspect(inspected?.id) }
        .onChange(of: visible) { onVisibleChange(visible) }
        .onDisappear {
            onVisibleChange([])
            onInspect(nil)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch containers {
        case nil where dockerTimedOut:
            emptyMessage("Docker no respondió a tiempo. Se vuelve a consultar en el próximo poll.", systemImage: "hourglass")
        case nil:
            emptyMessage("Docker no está instalado o no hay permisos para consultarlo.", systemImage: "shippingbox")
        case let list? where list.isEmpty:
            emptyMessage("Sin contenedores.", systemImage: "tray")
        case let list?:
            LazyVStack(spacing: 2) {
                ContainerColumnsHeader()
                ForEach(Array(list.enumerated()), id: \.element.id) { index, container in
                    ContainerRow(container: container, server: server, actions: actions) {
                        inspected = container
                    }
                    .staggeredAppearance(index: index)
                    .onAppear { visible.insert(container.id) }
                    .onDisappear { visible.remove(container.id) }
                }
            }
        }
    }

    private func emptyMessage(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.vertical, 8)
    }

    private var summary: String {
        guard let containers, !containers.isEmpty else { return "" }
        let running = containers.count { $0.state == .running }
        let restarting = containers.count { $0.state == .restarting }
        let other = containers.count - running - restarting
        var parts = ["\(running) corriendo"]
        if restarting > 0 { parts.append("\(restarting) reiniciando") }
        if other > 0 { parts.append("\(other) detenidos") }
        return parts.joined(separator: " · ")
    }
}

private enum ContainerColumns {
    static let state: CGFloat = 110
    static let cpu: CGFloat = 96
    static let memory: CGFloat = 72
    static let actions: CGFloat = 196
    static let spacing: CGFloat = 14
}

private struct ContainerColumnsHeader: View {
    var body: some View {
        HStack(spacing: ContainerColumns.spacing) {
            Text("Nombre").frame(maxWidth: .infinity, alignment: .leading)
            Text("Estado").frame(width: ContainerColumns.state, alignment: .leading)
            Text("CPU").frame(width: ContainerColumns.cpu, alignment: .leading)
            Text("RAM").frame(width: ContainerColumns.memory, alignment: .trailing)
            Color.clear.frame(width: ContainerColumns.actions, height: 1)
        }
        .overlineStyle()
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

private struct ContainerRow: View {
    let container: ContainerInfo
    let server: ServerConfig
    let actions: any ServerActions
    let showLogs: () -> Void

    @State private var isHovered = false

    var body: some View {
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
            ContainerStateLabel(state: container.state)
                .frame(width: ContainerColumns.state, alignment: .leading)
            HStack(spacing: 8) {
                UsageTrack(percent: container.cpuPercent ?? 0)
                    .frame(width: 44)
                Text(Format.percent(container.cpuPercent))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.usageTextColor(container.cpuPercent))
                    .numericTransition(container.cpuPercent ?? 0)
            }
            .frame(width: ContainerColumns.cpu, alignment: .leading)
            Text(container.memoryBytes.map(Format.bytes) ?? "—")
                .font(Theme.Fonts.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: ContainerColumns.memory, alignment: .trailing)
            HStack(spacing: 6) {
                Button(action: showLogs) {
                    Label("Detalle", systemImage: "waveform.path.ecg.text")
                }
                .buttonStyle(RowActionButtonStyle())
                ConfirmedActionButton(
                    title: "Reiniciar",
                    systemImage: "arrow.clockwise",
                    confirmation: "¿Reiniciar \(container.name) en \(server.name)?",
                    confirmLabel: "Reiniciar"
                ) {
                    try await actions.restartContainer(container.name, on: server)
                }
            }
            .frame(width: ContainerColumns.actions, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(isHovered ? Theme.Colors.surfaceHover : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.tap, value: isHovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(container.name)
    }
}

private struct ContainerStateLabel: View {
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

#Preview {
    ContainersSection(server: PreviewData.server, containers: PreviewData.snapshot.containers, actions: MockMetricsSource(), logs: MockLogStream())
        .environment(\.locale, Format.locale)
        .padding(24)
        .frame(width: 820)
        .background(AmbientBackground(mood: .calm))
}
