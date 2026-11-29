import OjitoCore
import SwiftUI

enum SidePanelTab: Hashable {
    case stats
    case agent
}

struct TerminalSidePanel: View {
    let facts: DetailFacts
    let sessions: TerminalSessions
    let rings: Namespace.ID?

    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: SidePanelTab = .stats

    var body: some View {
        VStack(spacing: Theme.Spacing.group) {
            if agent != nil {
                Picker("Panel", selection: $tab) {
                    Text("Estadísticas").tag(SidePanelTab.stats)
                    Text("Agente").tag(SidePanelTab.agent)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            switch tab {
            case .stats:
                ScrollView {
                    StatsPanel(facts: facts, rings: rings)
                }
                .scrollIndicators(.never)
                .scrollClipDisabled()
                .transition(.opacity)
            case .agent:
                AgentChatPanel(server: facts.server, sessions: sessions)
                    .equatable()
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.state, value: tab)
    }
}

private struct StatsPanel: View {
    let facts: DetailFacts
    let rings: Namespace.ID?

    var body: some View {
        let snapshot = facts.snapshot
        VStack(spacing: Theme.Spacing.group) {
            DetailCard(title: "Signos vitales") {
                HStack(alignment: .top, spacing: Theme.Spacing.tight) {
                    ForEach(VitalRing.all(facts)) { ring in
                        PanelRing(serverID: facts.server.id, ring: ring, namespace: rings)
                    }
                }
            }
            DetailCard(title: "Load y red") {
                PanelTrends(serverID: facts.server.id, update: snapshot?.timestamp, load: snapshot?.load,
                            cores: facts.cores, network: snapshot?.network)
            }
            PanelAlerts(issues: facts.issues)
            if let containers = snapshot?.containers {
                PanelContainers(containers: containers.filter(DetailFacts.needsAttention))
            }
        }
    }
}

private struct PanelTrends: View {
    let serverID: UUID
    let update: Date?
    let load: LoadAverage?
    let cores: Int?
    let network: NetworkRate?

    @Environment(MonitorStore.self) private var store
    @State private var loadValues: [Double] = []
    @State private var rxValues: [Double] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            TrendRow(label: "Load", value: load.map { Self.decimal($0.one) } ?? "—",
                     detail: cores.map { $0 == 1 ? "de 1 núcleo" : "de \($0) núcleos" },
                     values: loadValues, maxValue: max(Double(cores ?? 1), loadValues.max() ?? 0))
            TrendRow(label: "Red", value: network.map { "↓ \(Format.rate($0.rxBytesPerSecond))" } ?? "—",
                     detail: network.map { "↑ \(Format.rate($0.txBytesPerSecond))" },
                     values: rxValues, maxValue: max(rxValues.max() ?? 0, 1))
        }
        .task(id: update) {
            async let load = store.series(.load, for: serverID, range: .minutes15)
            async let rx = store.series(.networkRx, for: serverID, range: .minutes15)
            let nextLoad = await Self.spark(load)
            let nextRx = await Self.spark(rx)
            if nextLoad != loadValues { loadValues = nextLoad }
            if nextRx != rxValues { rxValues = nextRx }
        }
    }

    private static func spark(_ points: [HistoryPoint]) -> [Double] {
        ChartPoint.downsampled(points.map(ChartPoint.init), window: OjitoCore.HistoryRange.minutes15.duration,
                               maxPoints: DetailSeries.sparkPoints).map(\.value)
    }

    private static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }
}

private struct TrendRow: View {
    let label: String
    let value: String
    let detail: String?
    let values: [Double]
    let maxValue: Double

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.tight) {
                Text(label)
                    .overlineStyle()
                Spacer(minLength: Theme.Spacing.tight)
                Text(value)
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let detail {
                    Text(detail)
                        .font(Theme.Fonts.small)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .lineLimit(1)
            Sparkline(values: values, maxValue: maxValue)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([value, detail].compactMap(\.self).joined(separator: " "))
    }
}

private struct PanelAlerts: View {
    let issues: [DetailIssue]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        DetailCard(title: "Alertas activas", tint: issues.first?.severity.color) {
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                if issues.isEmpty {
                    PanelNote(text: "Sin alertas activas", systemImage: "checkmark.circle", tint: Theme.Colors.ok)
                }
                ForEach(issues) { issue in
                    PanelIssueRow(issue: issue)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : Theme.Motion.layout, value: issues.map(\.id))
        }
    }
}

private struct PanelIssueRow: View {
    let issue: DetailIssue

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.tight) {
            Image(systemName: issue.severity.symbol)
                .foregroundStyle(issue.severity.color)
                .accessibilityLabel(issue.severity.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                LiveDuration(since: issue.since, tint: issue.severity.textColor, showsIcon: false)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PanelContainers: View {
    let containers: [ContainerInfo]

    var body: some View {
        DetailCard(title: "Contenedores con problemas", tint: containers.isEmpty ? nil : Theme.Colors.warn) {
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                if containers.isEmpty {
                    PanelNote(text: "Todos en orden", systemImage: "shippingbox", tint: Theme.Colors.ok)
                }
                ForEach(containers) { container in
                    HStack(spacing: Theme.Spacing.tight) {
                        Text(container.name)
                            .font(Theme.Fonts.mono)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: Theme.Spacing.tight)
                        if container.state == .running, container.health == .unhealthy {
                            Text("No saludable")
                                .font(Theme.Fonts.badge)
                                .foregroundStyle(Theme.Colors.dangerText)
                        } else {
                            ContainerStateLabel(state: container.state)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct PanelNote: View {
    let text: String
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(spacing: Theme.Spacing.tight) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .font(Theme.Fonts.caption)
    }
}
