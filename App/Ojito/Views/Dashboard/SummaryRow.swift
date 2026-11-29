import SwiftUI
import OjitoCore

struct SummaryRow: View {
    @Environment(MonitorStore.self) private var store

    var body: some View {
        let summary = Summary(store: store)
        let traffic = Format.rateParts(summary.trafficIn)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 36) {
                HealthRing(summary: summary)
                Spacer(minLength: 0)
                stats(summary, traffic: traffic)
            }
            VStack(alignment: .leading, spacing: 24) {
                HealthRing(summary: summary)
                HStack(spacing: 28) {
                    stats(summary, traffic: traffic)
                }
            }
        }
        .padding(EdgeInsets(top: 22, leading: 24, bottom: 22, trailing: 28))
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(tint: summary.alerts > 0 ? Theme.Colors.warn.opacity(0.08) : nil)
    }

    @ViewBuilder
    private func stats(_ summary: Summary, traffic: (value: String, unit: String)) -> some View {
        HeroStat(title: "CPU promedio", value: Format.percent(summary.averageCPU), numericValue: summary.averageCPU ?? 0,
                 tint: Theme.usageTextColor(summary.averageCPU))
        HeroStat(title: "Alertas activas", value: "\(summary.alerts)", numericValue: Double(summary.alerts),
                 tint: summary.alerts > 0 ? Theme.Colors.warnText : Theme.Colors.textPrimary,
                 symbol: summary.alerts > 0 ? "bell.badge.fill" : "bell", bounceTrigger: summary.alerts)
        HeroStat(title: "Tráfico entrante", value: traffic.value, numericValue: summary.trafficIn, unit: traffic.unit,
                 symbol: "arrow.down")
    }
}

private struct HealthRing: View {
    let summary: Summary

    var body: some View {
        let fraction = summary.total == 0 ? 0 : Double(summary.reachable) / Double(summary.total) * 100
        HStack(spacing: 18) {
            ZStack {
                RingGauge(percent: fraction, color: ringColor, diameter: 64, lineWidth: 7)
                Text("\(summary.reachable)")
                    .font(Theme.Fonts.metricBig)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .numericTransition(Double(summary.reachable))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("En línea")
                    .overlineStyle()
                Text("\(summary.reachable) de \(summary.total) servidores")
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(summary.reachable)))
                Text(caption)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .contentTransition(.opacity)
            }
            .fixedSize()
        }
        .animation(Theme.Motion.state, value: summary.reachable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("En línea")
        .accessibilityValue("\(summary.reachable) de \(summary.total)")
    }

    private var ringColor: Color {
        if summary.down > 0 { return Theme.Colors.danger }
        if summary.alerts > 0 { return Theme.Colors.warn }
        return Theme.Colors.ok
    }

    private var caption: String {
        if summary.down > 0 { return summary.down == 1 ? "1 servidor caído" : "\(summary.down) servidores caídos" }
        if summary.alerts > 0 { return "Hay servidores que piden atención" }
        if summary.total > 0, summary.reachable == summary.total { return "Todo en orden" }
        return "Conectando…"
    }
}

private struct HeroStat: View {
    let title: String
    let value: String
    let numericValue: Double
    var unit: String?
    var tint: Color = Theme.Colors.textPrimary
    var symbol: String?
    var bounceTrigger = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : bounceTrigger)
                }
                Text(title)
            }
            .overlineStyle()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(Theme.Fonts.display)
                    .foregroundStyle(tint)
                    .numericTransition(numericValue)
                if let unit {
                    Text(unit)
                        .font(Theme.Fonts.metricUnit)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, unit].compactMap(\.self).joined(separator: " "))
    }
}

private struct Summary {
    var total = 0
    var reachable = 0
    var alerts = 0
    var down = 0
    var averageCPU: Double?
    var trafficIn = 0.0

    @MainActor
    init(store: MonitorStore) {
        total = store.servers.count
        var cpuValues: [Double] = []
        for server in store.servers {
            let status = store.status(of: server.id)
            if status.isAlert { alerts += 1 }
            if status.isDown { down += 1 }
            guard status.isReachable, let snapshot = store.live(server.id).snapshot else { continue }
            reachable += 1
            if let cpu = snapshot.cpuPercent { cpuValues.append(cpu) }
            trafficIn += snapshot.network?.rxBytesPerSecond ?? 0
        }
        averageCPU = cpuValues.isEmpty ? nil : cpuValues.reduce(0, +) / Double(cpuValues.count)
    }
}

#Preview {
    SummaryRow()
        .environment(MonitorStore.bootstrap())
        .environment(\.locale, Format.locale)
        .padding(24)
        .frame(width: 940)
        .background(AmbientBackground(mood: .attention))
}
