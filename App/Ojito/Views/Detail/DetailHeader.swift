import SwiftUI
import OjitoCore

struct DetailHeader: View {
    let server: ServerConfig

    @Environment(MonitorStore.self) private var store

    var body: some View {
        let status = store.status(of: server.id)
        let snapshot = store.snapshots[server.id]
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                info(status: status, snapshot: snapshot)
                Spacer(minLength: 16)
                DetailActions(server: server, actions: store.actions)
            }
            VStack(alignment: .leading, spacing: 16) {
                info(status: status, snapshot: snapshot)
                DetailActions(server: server, actions: store.actions)
            }
        }
    }

    private func info(status: ServerStatus, snapshot: MetricsSnapshot?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(server.name)
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                StatusBadge(status: status)
            }
            Text(metaLine(snapshot))
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func metaLine(_ snapshot: MetricsSnapshot?) -> AttributedString {
        var host = AttributedString(server.host)
        host.font = Theme.Fonts.mono
        let provider = server.provider.map { [$0.kind.displayName, $0.planLabel].compactMap(\.self).joined(separator: " ") }
        let memory = snapshot.map { Format.bytes($0.memory.totalBytes) }
        let leading = [snapshot?.osName, provider, memory].compactMap(\.self)
        var line = AttributedString(leading.map { "\($0) · " }.joined())
        line += host
        if let snapshot {
            line += AttributedString(" · uptime \(Format.uptime(snapshot.uptime))")
        }
        return line
    }
}

private struct DetailActions: View {
    let server: ServerConfig
    let actions: any ServerActions

    @State private var terminalFailure: String?

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    openTerminal()
                } label: {
                    Label("Terminal SSH", systemImage: "terminal")
                }
                .buttonStyle(.glassProminent)

                Button("Snapshot") {}
                    .buttonStyle(.glass)
                    .disabled(true)
                    .help("Próximamente")

                ConfirmedActionButton(
                    title: "Reboot",
                    systemImage: "arrow.clockwise",
                    confirmation: "¿Reiniciar \(server.name)?",
                    confirmLabel: "Reboot",
                    isDestructive: true,
                    appearance: .glass
                ) {
                    try await actions.reboot(server)
                }
            }
            .controlSize(.large)
        }
        .alert("No se pudo abrir Terminal", isPresented: isShowingFailure, presenting: terminalFailure) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private var isShowingFailure: Binding<Bool> {
        Binding(get: { terminalFailure != nil }, set: { if !$0 { terminalFailure = nil } })
    }

    private func openTerminal() {
        Task {
            do {
                try await TerminalLauncher.openSSH(to: server)
            } catch {
                terminalFailure = error.localizedDescription
            }
        }
    }
}

#Preview {
    DetailHeader(server: PreviewData.server)
        .environment(MonitorStore.bootstrap())
        .padding(24)
        .frame(width: 1000)
        .background(Theme.Colors.bgWindow)
}
