import SwiftUI
import OjitoCore

struct DetailHeader: View {
    let server: ServerConfig

    @Environment(MonitorStore.self) private var store

    var body: some View {
        let status = store.status(of: server.id)
        let snapshot = store.snapshots[server.id]
        VStack(alignment: .leading, spacing: 28) {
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
            HeaderGauges(snapshot: status.isReachable ? snapshot : nil)
                .staggeredAppearance(index: 2)
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SurfaceBackground(radius: Theme.Metrics.panelRadius, tint: status.isAlert ? Theme.statusColor(status) : nil)
                .heroSource(server.id)
        }
        .animation(Theme.Motion.state, value: status.severity)
    }

    private func info(status: ServerStatus, snapshot: MetricsSnapshot?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(server.provider.map { [$0.kind.displayName, $0.planLabel].compactMap(\.self).joined(separator: " ") } ?? "Servidor")
                .overlineStyle()
            HStack(spacing: 12) {
                StatusDot(status: status, size: 11)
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
        let memory = snapshot.map { Format.bytes($0.memory.totalBytes) }
        let leading = [snapshot?.osName, memory].compactMap(\.self)
        var line = AttributedString(leading.map { "\($0) · " }.joined())
        line += host
        if let snapshot {
            line += AttributedString(" · uptime \(Format.uptime(snapshot.uptime))")
        }
        return line
    }
}

private struct HeaderGauges: View {
    let snapshot: MetricsSnapshot?

    var body: some View {
        let memory = snapshot?.memory
        let disk = snapshot?.rootDisk
        HStack(alignment: .top, spacing: 40) {
            HeroRing(label: "CPU", percent: snapshot?.cpuPercent, color: Theme.Colors.accent,
                     caption: snapshot.map { Format.loadAverage($0.load) })
            HeroRing(label: "Memoria", percent: memory?.percent, color: Theme.Colors.memory,
                     caption: memory.map { "\(Format.bytes($0.usedBytes)) / \(Format.bytes($0.totalBytes))" })
            HeroRing(label: "Disco", percent: disk?.percent, color: Theme.Colors.disk,
                     caption: disk.map(Format.diskUsage))
            HeroRing(label: "Swap", percent: snapshot.flatMap { $0.swap.totalBytes > 0 ? $0.swap.percent : nil }, color: Theme.Colors.textMuted,
                     caption: snapshot.map { Format.bytes($0.swap.usedBytes) })
            Spacer(minLength: 0)
        }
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

                Button {
                } label: {
                    Label("Snapshot", systemImage: "camera.aperture")
                }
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
        .environment(\.locale, Format.locale)
        .padding(24)
        .frame(width: 1000)
        .background(AmbientBackground(mood: .calm))
}
