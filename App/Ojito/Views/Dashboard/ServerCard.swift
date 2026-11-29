import SwiftUI
import OjitoCore

struct ServerCard: View, Equatable {
    let server: ServerConfig
    let status: ServerStatus
    let snapshot: MetricsSnapshot?
    let sparkline: [Double]

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func == (lhs: ServerCard, rhs: ServerCard) -> Bool {
        lhs.server == rhs.server && lhs.status == rhs.status && lhs.snapshot == rhs.snapshot && lhs.sparkline == rhs.sparkline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if case let .down(since) = status {
                DownBlock(server: server, since: since)
                    .stateTransition()
            } else {
                metrics
                    .stateTransition()
            }
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Theme.Colors.bgCard, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius)
                .strokeBorder(Theme.cardBorder(status), lineWidth: 1)
        }
        .animation(Theme.Motion.state, value: status.severity)
        .contentShape(RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius))
        .scaleEffect(isHovered && !reduceMotion ? 1.01 : 1)
        .shadow(color: .black.opacity(isHovered ? 0.35 : 0), radius: isHovered ? 14 : 0, y: isHovered ? 6 : 0)
        .animation(Theme.Motion.tap, value: isHovered)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusDot(status: status)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(server.name)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Text(providerLine)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            StatusBadge(status: status)
        }
        .accessibilityElement(children: .combine)
    }

    private var providerLine: AttributedString {
        var host = AttributedString(server.host)
        host.font = Theme.Fonts.mono
        guard let provider = server.provider else { return host }
        let name = [provider.kind.displayName, provider.planLabel].compactMap(\.self).joined(separator: " ")
        return AttributedString("\(name) · ") + host
    }

    private var metrics: some View {
        let cpu = snapshot?.cpuPercent
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 4) {
                HStack {
                    Text("CPU · últimos 15 min")
                    Spacer()
                    Text(Format.percent(cpu))
                        .monospacedDigit()
                        .numericTransition(cpu ?? 0)
                }
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.textTertiary)
                Sparkline(values: sparkline)
                    .accessibilityElement()
                    .accessibilityLabel("Gráfico de CPU de los últimos 15 minutos")
                    .accessibilityValue("Valor actual \(Format.percent(cpu))")
            }
            VStack(spacing: 8) {
                UsageBar(label: "CPU", percent: cpu)
                UsageBar(label: "RAM", percent: snapshot?.memory.percent)
                UsageBar(label: "Disco", percent: snapshot?.rootDisk?.percent)
            }
            footer
        }
        .redacted(reason: snapshot == nil ? .placeholder : [])
    }

    private var footer: some View {
        let network = snapshot?.network
        return HStack {
            Text("Uptime \(snapshot.map { Format.uptime($0.uptime) } ?? "—")")
            Spacer(minLength: 8)
            Text("↓ \(network.map { Format.rate($0.rxBytesPerSecond) } ?? "—") · ↑ \(network.map { Format.rate($0.txBytesPerSecond) } ?? "—")")
                .monospacedDigit()
                .numericTransition(network?.rxBytesPerSecond ?? 0)
        }
        .font(Theme.Fonts.caption)
        .foregroundStyle(Theme.Colors.textSecondary)
        .lineLimit(1)
        .padding(.top, 10)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.Colors.bgControl)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    let snapshot = PreviewData.snapshot
    VStack(spacing: 16) {
        ServerCard(server: PreviewData.server, status: .online, snapshot: snapshot, sparkline: PreviewData.cpuValues)
        ServerCard(server: PreviewData.downServer, status: .down(since: .now.addingTimeInterval(-360)), snapshot: nil, sparkline: [])
        ServerCard(server: PreviewData.server, status: .unknown, snapshot: nil, sparkline: [])
    }
    .environment(MonitorStore.bootstrap())
    .environment(\.locale, Format.locale)
    .padding(24)
    .frame(width: 380)
    .background(Theme.Colors.bgWindow)
}
