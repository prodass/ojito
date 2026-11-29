import SwiftUI
import OjitoCore

struct ServerCard: View, Equatable {
    let server: ServerConfig
    let status: ServerStatus
    let snapshot: MetricsSnapshot?
    let sparkline: [Double]
    var freshness: SectionFreshness?

    @State private var isHovered = false

    nonisolated static func == (lhs: ServerCard, rhs: ServerCard) -> Bool {
        lhs.server == rhs.server && lhs.status == rhs.status && lhs.snapshot == rhs.snapshot && lhs.sparkline == rhs.sparkline && lhs.freshness == rhs.freshness
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if case let .down(since) = status {
                DownBlock(server: server, since: since)
                    .stateTransition()
            } else if let rejection = status.connectionRejection {
                RejectionBlock(server: server, rejection: rejection)
                    .stateTransition()
            } else {
                StaleDimming(freshness: freshness) { metrics }
                    .stateTransition()
            }
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            SurfaceBackground(tint: status.isAlert ? Theme.statusColor(status) : nil, isHighlighted: isHovered)
                .heroSource(server.id)
        }
        .animation(Theme.Motion.state, value: status.severity)
        .contentShape(RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        .hoverLift(isHovered)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            StatusDot(status: status, size: 9)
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
        let isLoading = snapshot == nil
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.percent(cpu))
                        .font(Theme.Fonts.metricHero)
                        .foregroundStyle(Theme.usageTextColor(cpu))
                        .numericTransition(cpu ?? 0)
                    Text("CPU · 15 min")
                        .overlineStyle()
                }
                .fixedSize()
                Sparkline(values: sparkline, color: Theme.Colors.accent)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("Gráfico de CPU de los últimos 15 minutos")
                    .accessibilityValue("Valor actual \(Format.percent(cpu))")
            }
            HStack(spacing: 18) {
                RingMetric(label: "RAM", percent: snapshot?.memory.percent)
                RingMetric(label: "Disco", percent: snapshot?.rootDisk?.percent)
                Spacer(minLength: 4)
                network
            }
            footer
        }
        .redacted(reason: isLoading ? .placeholder : [])
        .shimmer(isActive: isLoading)
    }

    private var network: some View {
        let network = snapshot?.network
        return VStack(alignment: .trailing, spacing: 3) {
            Label(network.map { Format.rate($0.rxBytesPerSecond) } ?? "—", systemImage: "arrow.down")
                .foregroundStyle(Theme.Colors.netIn)
                .numericTransition(network?.rxBytesPerSecond ?? 0)
            Label(network.map { Format.rate($0.txBytesPerSecond) } ?? "—", systemImage: "arrow.up")
                .foregroundStyle(Theme.Colors.netOut)
                .numericTransition(network?.txBytesPerSecond ?? 0)
        }
        .font(Theme.Fonts.caption.weight(.medium))
        .monospacedDigit()
        .labelStyle(TrailingIconLabelStyle())
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Red")
        .accessibilityValue("Entrada \(network.map { Format.rate($0.rxBytesPerSecond) } ?? "—"), salida \(network.map { Format.rate($0.txBytesPerSecond) } ?? "—")")
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock")
                .imageScale(.small)
            Text("Uptime \(snapshot.map { Format.uptime($0.uptime) } ?? "—")")
            Spacer(minLength: 8)
            if let os = snapshot?.osName {
                Text(os)
                    .lineLimit(1)
            }
        }
        .font(Theme.Fonts.small)
        .foregroundStyle(Theme.Colors.textTertiary)
        .accessibilityElement(children: .combine)
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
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
    .frame(width: 400)
    .background(AmbientBackground(mood: .calm))
}
