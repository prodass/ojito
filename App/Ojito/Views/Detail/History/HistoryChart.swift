import Charts
import SwiftUI
import OjitoCore

struct HistoryChart: View {
    let data: HistoryExplorerData
    let metric: HistoryMetricChoice
    let threshold: Double?
    let events: [ServerEvent]

    @State private var selection: Date?

    private static let clock = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Format.locale)
    private static let dayClock = Date.FormatStyle().weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Format.locale)

    var body: some View {
        let scale = metric.scale
        let domain = scale.domain(peak: data.peak)
        let selected = selection.map { selected(at: $0) }
        Chart {
            ForEach(events) { event in
                eventMark(event, domain: domain)
            }
            ForEach(data.series) { series in
                ForEach(series.points) { point in
                    if series.id == data.series.first?.id {
                        AreaMark(x: .value("Hora", point.date), y: .value(series.name, point.value), series: .value("Serie", "área \(series.id)"))
                            .foregroundStyle(LinearGradient(colors: [series.color.opacity(0.22), series.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                    }
                    LineMark(x: .value("Hora", point.date), y: .value(series.name, point.value), series: .value("Serie", series.id))
                        .foregroundStyle(series.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
            }
            if let normal = data.series.first?.normal {
                RuleMark(y: .value("Normal", normal))
                    .foregroundStyle(Theme.Colors.textTertiary.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            if let threshold {
                RuleMark(y: .value("Umbral", threshold))
                    .foregroundStyle(Theme.Colors.danger.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
            }
            if let selected {
                RuleMark(x: .value("Momento", selected.date), yStart: .value("Mínimo", domain.lowerBound), yEnd: .value("Máximo", domain.upperBound))
                    .foregroundStyle(Theme.Colors.textSecondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .overlay, alignment: calloutAlignment(selected.date), spacing: 10,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        HistoryCallout(date: selected.date, rows: selected.rows, events: nearbyEvents(selected.date), scale: scale)
                    }
                ForEach(selected.rows) { row in
                    PointMark(x: .value("Momento", selected.date), y: .value(row.name, row.value))
                        .foregroundStyle(row.color)
                        .symbolSize(60)
                }
            }
        }
        .chartXScale(domain: data.window)
        .chartYScale(domain: domain)
        .chartXSelection(value: $selection)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { value in
                AxisGridLine().foregroundStyle(Theme.Colors.hairline)
                AxisTick().foregroundStyle(Theme.Colors.hairline)
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: crossesMidnight ? Self.dayClock : Self.clock)
                            .font(Theme.Fonts.small)
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine().foregroundStyle(Theme.Colors.hairline)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(scale.axis(number))
                            .font(Theme.Fonts.small)
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .accessibilityLabel("Gráfico de \(metric.title)")
        .accessibilityValue(data.series.first?.stats.map { "ahora \(scale.exact($0.now)), máximo \(scale.exact($0.maximum))" } ?? "sin datos")
    }

    private var crossesMidnight: Bool {
        !Calendar.current.isDate(data.window.lowerBound, inSameDayAs: data.window.upperBound)
    }

    private struct Selected {
        let date: Date
        let rows: [HistoryCallout.Row]
    }

    private func selected(at date: Date) -> Selected {
        let rows = data.series.compactMap { series -> HistoryCallout.Row? in
            guard let point = series.points.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }) else { return nil }
            return HistoryCallout.Row(name: series.name, color: series.color, value: point.value, date: point.date)
        }
        return Selected(date: rows.first?.date ?? date, rows: rows)
    }

    private func calloutAlignment(_ date: Date) -> Alignment {
        let fraction = date.timeIntervalSince(data.window.lowerBound) / max(1, data.window.upperBound.timeIntervalSince(data.window.lowerBound))
        return fraction > 0.6 ? .topTrailing : .topLeading
    }

    private func nearbyEvents(_ date: Date) -> [ServerEvent] {
        let tolerance = data.window.upperBound.timeIntervalSince(data.window.lowerBound) * 0.02
        return events.filter { event in
            let end = event.end ?? (event.isOpen ? data.window.upperBound : event.start)
            return event.start.addingTimeInterval(-tolerance) <= date && end.addingTimeInterval(tolerance) >= date
        }
    }

    @ChartContentBuilder
    private func eventMark(_ event: ServerEvent, domain: ClosedRange<Double>) -> some ChartContent {
        let lower = max(event.start, data.window.lowerBound)
        if case .outage = event.kind {
            let upper = min(event.end ?? data.window.upperBound, data.window.upperBound)
            RectangleMark(xStart: .value("Inicio", lower), xEnd: .value("Fin", max(upper, lower)),
                          yStart: .value("Mínimo", domain.lowerBound), yEnd: .value("Máximo", domain.upperBound))
                .foregroundStyle(Theme.Colors.danger.opacity(0.1))
        } else {
            RuleMark(x: .value("Evento", lower))
                .foregroundStyle(HistoryEvents.color(event).opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
        PointMark(x: .value("Evento", lower), y: .value("Base", domain.lowerBound + (domain.upperBound - domain.lowerBound) * 0.03))
            .foregroundStyle(HistoryEvents.color(event))
            .symbolSize(36)
    }
}

enum HistoryEvents {
    static func color(_ event: ServerEvent) -> Color {
        switch event.kind {
        case .alert: Theme.Colors.warn
        case .outage: Theme.Colors.danger
        case .restart: Theme.Colors.accent
        }
    }

    static func inPeriod(_ events: [ServerEvent], window: ClosedRange<Date>) -> [ServerEvent] {
        events.filter { event in
            let end = event.end ?? (event.isOpen ? .distantFuture : event.start)
            return end >= window.lowerBound && event.start <= window.upperBound
        }
    }
}

struct HistoryCallout: View {
    struct Row: Identifiable {
        let name: String
        let color: Color
        let value: Double
        let date: Date
        var id: String { name }
    }

    let date: Date
    let rows: [Row]
    let events: [ServerEvent]
    let scale: HistoryScale

    private static let stamp = Date.FormatStyle().day().month(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits).locale(Format.locale)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            Text(date, format: Self.stamp)
                .font(Theme.Fonts.small)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
            ForEach(rows) { row in
                HStack(spacing: Theme.Spacing.tight) {
                    Circle().fill(row.color).frame(width: 6, height: 6)
                    if rows.count > 1 {
                        Text(row.name)
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Text(scale.exact(row.value))
                        .font(Theme.Fonts.metricSmall)
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
            ForEach(events) { event in
                Label(event.title, systemImage: "circle.fill")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(HistoryEvents.color(event))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Theme.Spacing.inner)
        .padding(.vertical, Theme.Spacing.tight)
        .background(Theme.Colors.surfaceSolid, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.Colors.hairline, lineWidth: 1) }
        .fixedSize()
    }
}
