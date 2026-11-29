import Charts
import SwiftUI
import OjitoCore

struct VitalsCard: View {
    let facts: DetailFacts
    let series: DetailSeries
    @Binding var range: HistoryRange

    var body: some View {
        let snapshot = facts.snapshot
        let end = [series.cpu.last?.date, series.memory.last?.date].compactMap(\.self).max() ?? snapshot?.timestamp ?? .now
        let window = end.addingTimeInterval(-range.duration)...end
        DetailCard(title: "Tendencias") {
            ChartRangePicker(selection: $range)
        } content: {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    cpu(snapshot, window: window)
                    VitalDivider()
                    memory(snapshot, window: window)
                    VitalDivider()
                    disk(snapshot)
                    VitalDivider()
                    network(snapshot, window: window)
                }
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: Theme.Spacing.section) {
                    GridRow {
                        cpu(snapshot, window: window)
                        memory(snapshot, window: window)
                    }
                    GridRow {
                        disk(snapshot)
                        network(snapshot, window: window)
                    }
                }
            }
            .padding(.horizontal, -Theme.Spacing.inner)
        }
    }

    private func cpu(_ snapshot: MetricsSnapshot?, window: ClosedRange<Date>) -> some View {
        let threshold = facts.thresholds.cpuPercent
        let value = snapshot?.cpuPercent
        let cores = facts.cores
        let perCore = snapshot.flatMap { snapshot in cores.map { snapshot.load.one / Double(max($0, 1)) } }
        return VitalCell(
            label: "CPU",
            value: percentText(value), unit: "%", numeric: value ?? 0,
            valueColor: facts.levelText(value, threshold: threshold),
            detail: snapshot.map { Self.loadText($0.load, cores: cores) } ?? "—",
            detailColor: (perCore ?? 0) >= 0.85 ? Theme.Colors.warnText : Theme.Colors.textSecondary,
            footnote: Self.summary(series.cpu),
            values: series.cpu.map(\.value)
        ) {
            VitalChart(points: series.cpu, secondary: series.loadPerCore, color: chartColor(value, threshold: threshold), domain: 0...100,
                       window: window, label: "CPU")
                .help(series.loadPerCore.isEmpty ? "CPU" : "CPU y, en gris, el load por núcleo")
        }
    }

    private func memory(_ snapshot: MetricsSnapshot?, window: ClosedRange<Date>) -> some View {
        let threshold = facts.thresholds.memoryPercent
        let value = snapshot?.memory.percent
        return VitalCell(
            label: "RAM",
            value: percentText(value), unit: "%", numeric: value ?? 0,
            valueColor: facts.levelText(value, threshold: threshold),
            detail: snapshot.map { "\(Format.bytes($0.memory.usedBytes)) de \(Format.bytes($0.memory.totalBytes)) · swap \(Format.bytes($0.swap.usedBytes))" } ?? "—",
            footnote: Self.summary(series.memory),
            values: series.memory.map(\.value)
        ) {
            VitalChart(points: series.memory, color: chartColor(value, threshold: threshold), domain: 0...100, window: window, label: "RAM")
        }
    }

    private func disk(_ snapshot: MetricsSnapshot?) -> some View {
        let threshold = facts.thresholds.diskPercent
        let worst = snapshot?.disks.max { $0.percent < $1.percent }
        let points = worst.flatMap { series.disks[$0.mountPoint] } ?? []
        let now = snapshot?.timestamp ?? .now
        let free = worst.map { Format.bytes($0.totalBytes - min($0.usedBytes, $0.totalBytes)) }
        return VitalCell(
            label: "Disco",
            value: percentText(worst?.percent), unit: "%", numeric: worst?.percent ?? 0,
            valueColor: facts.levelText(worst?.percent, threshold: threshold),
            detail: worst.map { "\($0.mountPoint) · \(free ?? "—") libres" } ?? "—",
            footnote: DiskSeries.footnote(points),
            values: points.map(\.value)
        ) {
            VitalChart(points: points, color: chartColor(worst?.percent, threshold: threshold), domain: 0...100,
                       window: min(points.first?.date ?? now, now - VitalsMetrics.diskMinimumWindow)...max(points.last?.date ?? now, now), label: "Disco")
        }
    }

    private func network(_ snapshot: MetricsSnapshot?, window: ClosedRange<Date>) -> some View {
        let rx = snapshot?.network?.rxBytesPerSecond
        let parts = rx.map(Format.rateParts)
        let peak = max(series.rx.map(\.value).max() ?? 0, series.tx.map(\.value).max() ?? 0, rx ?? 0)
        return VitalCell(
            label: "Red",
            value: parts.map { "↓ \($0.value)" } ?? "—", unit: parts?.unit ?? "", numeric: rx ?? 0,
            valueColor: Theme.Colors.textPrimary,
            detail: snapshot?.network.map { "↑ \(Format.rate($0.txBytesPerSecond)) de salida" } ?? "—",
            footnote: "máximo \(Format.rate(peak))",
            values: series.rx.map(\.value)
        ) {
            VitalChart(points: series.rx, secondary: series.tx, color: Theme.Colors.accent, domain: 0...RateScale.niceCeiling(peak),
                       window: window, label: "Red")
        }
    }

    private func chartColor(_ value: Double?, threshold: Double) -> Color {
        guard let value else { return Theme.Colors.accent }
        if value >= threshold { return Theme.Colors.danger }
        if value >= threshold - DetailFacts.warningMargin { return Theme.Colors.warn }
        return Theme.Colors.accent
    }

    private func percentText(_ value: Double?) -> String {
        value.map { String(Int($0.rounded())) } ?? "—"
    }

    private static func summary(_ points: [ChartPoint]) -> String {
        guard !points.isEmpty else { return "sin historial todavía" }
        let values = points.map(\.value)
        let average = values.reduce(0, +) / Double(values.count)
        return "promedio \(Format.percent(average)) · máximo \(Format.percent(values.max()))"
    }

    private static func loadText(_ load: LoadAverage, cores: Int?) -> String {
        let values = "load \(decimal(load.one)) · \(decimal(load.five)) · \(decimal(load.fifteen))"
        guard let cores else { return values }
        return cores == 1 ? "\(values) de 1 núcleo" : "\(values) de \(cores) núcleos"
    }

    private static func decimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }
}

private struct VitalDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.Colors.hairline)
            .frame(width: 1)
            .padding(.vertical, Theme.Spacing.hairline)
    }
}

private struct VitalCell<Chart: View>: View {
    let label: String
    let value: String
    let unit: String
    let numeric: Double
    let valueColor: Color
    let detail: String
    var detailColor = Theme.Colors.textSecondary
    let footnote: String
    let values: [Double]
    @ViewBuilder let chart: Chart

    var body: some View {
        let trend = Trend(values)
        VStack(alignment: .leading, spacing: Theme.Spacing.inner) {
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                HStack(spacing: Theme.Spacing.tight) {
                    Text(label)
                        .overlineStyle()
                    Spacer(minLength: Theme.Spacing.tight)
                    Label(trend.label, systemImage: trend.symbol)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .help("Tendencia: \(trend.label)")
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                    Text(value)
                        .font(Theme.Fonts.metricHero)
                        .foregroundStyle(valueColor)
                        .numericTransition(numeric)
                    Text(unit)
                        .font(Theme.Fonts.metricUnit)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Text(detail)
                    .font(Theme.Fonts.caption)
                    .monospacedDigit()
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            chart
                .frame(height: VitalsMetrics.chartHeight)
            Text(footnote)
                .font(Theme.Fonts.small)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, Theme.Spacing.inner)
        .frame(minWidth: VitalsMetrics.cellMinimum, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(value) \(unit), \(detail), tendencia \(trend.label)")
    }
}

private struct VitalChart: View {
    let points: [ChartPoint]
    var secondary: [ChartPoint] = []
    let color: Color
    let domain: ClosedRange<Double>
    let window: ClosedRange<Date>
    let label: String

    var body: some View {
        Chart {
            ForEach([0.5], id: \.self) { fraction in
                RuleMark(y: .value("Guía", domain.lowerBound + (domain.upperBound - domain.lowerBound) * fraction))
                    .foregroundStyle(Theme.Colors.hairline)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
            ForEach(points) { point in
                AreaMark(x: .value("Hora", point.date), y: .value(label, point.value), series: .value("Serie", "principal"))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.24), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Hora", point.date), y: .value(label, point.value), series: .value("Serie", "principal"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(secondary) { point in
                LineMark(x: .value("Hora", point.date), y: .value(label, point.value), series: .value("Serie", "secundaria"))
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: window)
        .chartYScale(domain: domain)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .accessibilityHidden(true)
    }
}

enum RateScale {
    static func niceCeiling(_ bytesPerSecond: Double) -> Double {
        var ceiling = 1_048_576.0
        while ceiling < bytesPerSecond * 1.25 { ceiling *= 2 }
        return ceiling
    }
}

enum VitalsMetrics {
    static let diskMinimumWindow: TimeInterval = 60 * 60
    static let chartHeight: CGFloat = 96
    static let cellMinimum: CGFloat = 200
}
