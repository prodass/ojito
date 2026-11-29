import SwiftUI
import OjitoCore

struct HistoryExplorerSheet: View {
    let facts: DetailFacts

    @State private var metric: HistoryMetricChoice
    @State private var period: HistoryPeriod = .hour1
    @State private var mount: String?
    @State private var data = HistoryExplorerData()

    @Environment(MonitorStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    init(facts: DetailFacts, metric: HistoryMetricChoice) {
        self.facts = facts
        _metric = State(initialValue: metric)
    }

    private struct LoadKey: Hashable {
        let metric: HistoryMetricChoice
        let period: HistoryPeriod
        let mount: String?
        let tick: Int
    }

    var body: some View {
        let tick = Int((store.live(facts.server.id).lastUpdate?.timeIntervalSince1970 ?? 0) / HistoryExplorerMetrics.refreshSeconds)
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            header
            controls
            content
            HistoryStatsRow(series: current?.series ?? [], scale: metric.scale, latestTitle: period.storedRange == nil ? "Ahora" : "Último")
            Text(period.storedRange == nil ? "Historial guardado en esta Mac, con detalle por minuto. Las franjas marcan los momentos sin datos."
                                          : "Promedios del historial guardado en esta Mac. Las franjas marcan los momentos sin datos.")
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        .padding(Theme.Spacing.column)
        .frame(minWidth: 900, idealWidth: 980, minHeight: 620, idealHeight: 700)
        .task(id: LoadKey(metric: metric, period: period, mount: activeMount, tick: period.storedRange == nil ? tick : 0)) {
            let next = await HistoryExplorerData.load(store, serverID: facts.server.id, metric: metric, period: period, mount: activeMount)
            guard !Task.isCancelled else { return }
            if next.series != data.series || next.gaps != data.gaps || next.metric != data.metric || next.period != data.period
                || next.isStoring != data.isStoring { data = next }
        }
    }

    private var current: HistoryExplorerData? {
        data.metric == metric && data.period == period ? data : nil
    }

    private var emptyMessage: String {
        if current == nil { return "Cargando historial…" }
        if period.storedRange != nil, current?.isStoring == false { return "El historial no se está guardando en esta Mac." }
        if period.storedRange != nil { return "Todavía no hay historial guardado para este período." }
        return "Todavía no hay datos de \(metric.title) en este período."
    }

    private var mounts: [String] {
        facts.snapshot?.disks.map(\.mountPoint) ?? []
    }

    private var activeMount: String? {
        guard metric == .disk else { return nil }
        if let mount, mounts.contains(mount) { return mount }
        return facts.snapshot?.worstDisk?.mountPoint ?? mounts.first
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.inner) {
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                Text("Historial")
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(facts.server.name)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            Spacer(minLength: Theme.Spacing.tight)
            Button("Cerrar") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.glass)
        }
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.inner) {
                metricPicker
                mountPicker
                Spacer(minLength: Theme.Spacing.tight)
                periodPicker
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                HStack(spacing: Theme.Spacing.inner) {
                    metricPicker
                    mountPicker
                }
                periodPicker
            }
        }
    }

    private var metricPicker: some View {
        GlassSegments(options: HistoryMetricChoice.available(for: facts.snapshot), selection: $metric, style: .title, compact: true) { option in
            GlassSegmentLabel(title: option.title, symbol: nil, badge: nil)
        }
        .accessibilityLabel("Métrica")
    }

    private var periodPicker: some View {
        GlassSegments(options: HistoryPeriod.allCases, selection: $period, style: .title, compact: true) { option in
            GlassSegmentLabel(title: option.label, symbol: nil, badge: nil)
        }
        .accessibilityLabel("Período")
    }

    @ViewBuilder
    private var mountPicker: some View {
        if metric == .disk, mounts.count > 1 {
            Picker("Disco", selection: Binding(get: { activeMount ?? "" }, set: { mount = $0 })) {
                ForEach(mounts, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel("Punto de montaje")
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.inner) {
            if let current, !current.isEmpty {
                let events = HistoryEvents.inPeriod(facts.events, window: current.window)
                HistoryChart(data: current, metric: metric, threshold: metric.threshold(facts.thresholds), events: events)
                    .frame(minHeight: 300, maxHeight: .infinity)
                HistoryLegend(data: current, events: events, threshold: metric.threshold(facts.thresholds), scale: metric.scale)
            } else {
                Text(emptyMessage)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(Theme.Spacing.group)
        .frame(maxHeight: .infinity)
        .surface()
    }
}

enum HistoryExplorerMetrics {
    static let refreshSeconds: Double = 10
}

private struct HistoryLegend: View {
    let data: HistoryExplorerData
    let events: [ServerEvent]
    let threshold: Double?
    let scale: HistoryScale

    var body: some View {
        HStack(spacing: Theme.Spacing.group) {
            if data.series.count > 1 {
                ForEach(data.series) { series in
                    item(color: series.color, text: series.name)
                }
            }
            if let normal = data.series.first?.normal {
                dashed(Theme.Colors.textTertiary, text: "Normal \(scale.exact(normal))")
            }
            if let threshold {
                dashed(Theme.Colors.danger, text: "Umbral \(scale.exact(threshold))")
            }
            ForEach(gapReasons, id: \.self) { reason in
                HStack(spacing: Theme.Spacing.tight) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(HistoryEvents.gapColor(reason))
                        .frame(width: 12, height: 10)
                    Text(HistoryEvents.gapTitle(reason))
                }
            }
            Spacer(minLength: Theme.Spacing.tight)
            eventSummary
        }
        .font(Theme.Fonts.small)
        .foregroundStyle(Theme.Colors.textSecondary)
        .lineLimit(1)
    }

    private var gapReasons: [HistoryStore.Gap.Reason] {
        [.notMonitored, .unreachable, .recorderStopped].filter { reason in data.gaps.contains { $0.reason == reason } }
    }

    private func item(color: Color, text: String) -> some View {
        HStack(spacing: Theme.Spacing.tight) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
    }

    private func dashed(_ color: Color, text: String) -> some View {
        HStack(spacing: Theme.Spacing.tight) {
            Rectangle()
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                .frame(width: 16, height: 1.5)
            Text(text).monospacedDigit()
        }
    }

    @ViewBuilder
    private var eventSummary: some View {
        if events.isEmpty {
            Text("Sin eventos en este período")
        } else {
            let alerts = events.filter { if case .alert = $0.kind { true } else { false } }.count
            let outages = events.filter { if case .outage = $0.kind { true } else { false } }.count
            let restarts = events.count - alerts - outages
            HStack(spacing: Theme.Spacing.inner) {
                if alerts > 0 { item(color: Theme.Colors.warn, text: alerts == 1 ? "1 alerta" : "\(alerts) alertas") }
                if outages > 0 { item(color: Theme.Colors.danger, text: outages == 1 ? "1 corte" : "\(outages) cortes") }
                if restarts > 0 { item(color: Theme.Colors.accent, text: restarts == 1 ? "1 reinicio" : "\(restarts) reinicios") }
            }
            .help("Pasá el cursor sobre el gráfico para ver qué pasó en cada momento")
        }
    }
}
