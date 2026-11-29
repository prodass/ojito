import SwiftUI
import OjitoCore

struct ContainersSection: View {
    let server: ServerConfig
    let containers: [ContainerInfo]?
    let actions: any ServerActions

    @State private var logsTarget: ContainerInfo?

    private static let headerHeight: CGFloat = 30
    private static let rowHeight: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Contenedores Docker")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(summary)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.bgCard, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius))
        .sheet(item: $logsTarget) { container in
            LogsSheet(container: container, server: server, actions: actions)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch containers {
        case nil:
            emptyMessage("Docker no está instalado o no hay permisos para consultarlo.")
        case let list? where list.isEmpty:
            emptyMessage("Sin contenedores.")
        case let list?:
            table(list)
        }
    }

    private func emptyMessage(_ text: String) -> some View {
        Text(text)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
    }

    private func table(_ list: [ContainerInfo]) -> some View {
        Table(list) {
            TableColumn("Nombre") { container in
                Text(container.name)
                    .font(Theme.Fonts.body.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
            .width(min: 80, ideal: 110)
            TableColumn("Imagen") { container in
                Text(container.image)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .width(min: 120, ideal: 200)
            TableColumn("Estado") { container in
                ContainerStateLabel(state: container.state)
            }
            .width(min: 90, ideal: 110)
            TableColumn("CPU") { container in
                Text(Format.percent(container.cpuPercent))
                    .monospacedDigit()
                    .numericTransition(container.cpuPercent ?? 0)
            }
            .width(52)
            TableColumn("RAM") { container in
                Text(container.memoryBytes.map(Format.bytes) ?? "—")
                    .monospacedDigit()
            }
            .width(72)
            TableColumn("Acciones") { container in
                rowActions(container)
            }
            .width(min: 180, ideal: 190)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .font(Theme.Fonts.body)
        .frame(height: Self.headerHeight + Self.rowHeight * CGFloat(list.count))
        .padding(.bottom, 4)
    }

    private func rowActions(_ container: ContainerInfo) -> some View {
        HStack(spacing: 4) {
            Button {
                logsTarget = container
            } label: {
                Label("Logs", systemImage: "text.alignleft")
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
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: Self.rowHeight - 8)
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

private struct ContainerStateLabel: View {
    let state: ContainerInfo.State

    var body: some View {
        let color = Self.color(state)
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(Self.label(state))
        }
        .foregroundStyle(color)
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
    ContainersSection(server: PreviewData.server, containers: PreviewData.snapshot.containers, actions: MockMetricsSource())
        .environment(\.locale, Format.locale)
        .padding(24)
        .frame(width: 760)
        .background(Theme.Colors.bgWindow)
}
