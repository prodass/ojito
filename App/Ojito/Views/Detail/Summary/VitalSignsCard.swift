import Charts
import SwiftUI
import OjitoCore

struct VitalSignsCard: View {
    let facts: DetailFacts
    let history: VitalHistory

    @State private var explorer: HistoryMetricChoice?

    var body: some View {
        let snapshot = facts.snapshot
        let thresholds = facts.thresholds
        let cpu = VitalReading.cpu(snapshot, threshold: thresholds.cpuPercent, track: history.cpu)
        let memory = VitalReading.memory(snapshot, threshold: thresholds.memoryPercent, track: history.memory)
        let disk = VitalReading.disk(snapshot?.worstDisk, threshold: thresholds.diskPercent, track: history.disk,
                                     daysUntilFull: history.diskDaysUntilFull)
        let network = VitalReading.network(snapshot?.network, track: history.rx)
        DetailCard(title: "Signos vitales") {
            HStack(spacing: Theme.Spacing.inner) {
                Text("Comparado con su normal de las últimas 24 h")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .help("La normal es la mediana del historial disponible, hasta 24 h. Aparece con al menos media hora de datos.")
                ExpandButton { explorer = .cpu }
            }
        } content: {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Spacing.inner) {
                    VitalTile(reading: cpu) { explorer = .cpu }
                    VitalTile(reading: memory) { explorer = .memory }
                    VitalTile(reading: disk) { explorer = .disk }
                    VitalTile(reading: network) { explorer = .network }
                }
                .fixedSize(horizontal: false, vertical: true)
                Grid(alignment: .topLeading, horizontalSpacing: Theme.Spacing.inner, verticalSpacing: Theme.Spacing.inner) {
                    GridRow {
                        VitalTile(reading: cpu) { explorer = .cpu }
                        VitalTile(reading: memory) { explorer = .memory }
                    }
                    GridRow {
                        VitalTile(reading: disk) { explorer = .disk }
                        VitalTile(reading: network) { explorer = .network }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(item: $explorer) { metric in
            HistoryExplorerSheet(facts: facts, metric: metric)
        }
    }
}

extension MetricsSnapshot {
    var worstDisk: DiskUsage? {
        disks.max { $0.percent < $1.percent }
    }
}

private struct ExpandButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help("Ampliar: historial con marcas de tiempo, período y eventos")
        .accessibilityLabel("Ampliar historial")
    }
}

private struct VitalTile: View {
    let reading: VitalReading
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            tile
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isHovered = $0 }
        .help("Ver el historial de \(reading.label)")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: VitalSignsMetrics.tileRadius, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            HStack(alignment: .center, spacing: Theme.Spacing.tight) {
                Text(reading.label)
                    .overlineStyle()
                Spacer(minLength: Theme.Spacing.tight)
                VerdictBadge(reading: reading)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                Text(reading.value)
                    .font(Theme.Fonts.display)
                    .foregroundStyle(reading.valueColor)
                    .numericTransition(reading.numeric)
                Text(reading.unit)
                    .font(Theme.Fonts.metricUnit)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            NormalLine(reading: reading)
            VitalSpark(values: reading.recent, normal: reading.normal, domain: reading.domain, color: reading.color, label: reading.label)
                .frame(height: VitalSignsMetrics.sparkHeight)
                .help(reading.normal == nil ? "Últimos 15 min" : "Últimos 15 min; la línea punteada es la normal")
            Text(reading.context)
                .font(Theme.Fonts.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if !reading.notes.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    ForEach(reading.notes, id: \.self) { note in
                        NoteChip(note: note)
                    }
                }
            }
        }
        .padding(Theme.Spacing.group)
        .frame(minWidth: VitalSignsMetrics.tileMinimum, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tint, in: shape)
        .overlay {
            shape.strokeBorder(isHovered ? Theme.Colors.accent.opacity(0.55) : stroke, lineWidth: 1)
        }
        .contentShape(shape)
        .animation(Theme.Motion.tap, value: isHovered)
        .animation(Theme.Motion.state, value: reading.level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.label)
        .accessibilityValue(reading.accessibilityValue)
    }

    private var tint: Color {
        switch reading.level {
        case .alLimite: Theme.Colors.danger.opacity(VitalSignsMetrics.alertTint)
        case .exigido: Theme.Colors.warn.opacity(VitalSignsMetrics.alertTint)
        case .holgado, nil: Theme.Colors.surface
        }
    }

    private var stroke: Color {
        switch reading.level {
        case .alLimite: Theme.Colors.danger.opacity(Theme.alertStrokeOpacity)
        case .exigido: Theme.Colors.warn.opacity(Theme.alertStrokeOpacity)
        case .holgado, nil: Theme.Colors.hairline
        }
    }
}

private struct VerdictBadge: View {
    let reading: VitalReading

    var body: some View {
        if let level = reading.level {
            badge(level.title, foreground: level.textColor, fill: level.color.opacity(Theme.badgeFillOpacity))
                .help("Según el umbral de alerta configurado en Ajustes")
        } else if let comparison = reading.comparison {
            badge(comparison.badge, foreground: Theme.Colors.textSecondary, fill: Theme.Colors.surfaceHover)
        }
    }

    private func badge(_ text: String, foreground: Color, fill: Color) -> some View {
        Text(text)
            .font(Theme.Fonts.badge)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, Theme.Spacing.tight)
            .padding(.vertical, 3)
            .background(fill, in: Capsule())
            .contentTransition(.opacity)
    }
}

private struct NormalLine: View {
    let reading: VitalReading

    var body: some View {
        Group {
            if let normalText = reading.normalText {
                HStack(spacing: Theme.Spacing.hairline) {
                    if let comparison = reading.comparison {
                        Image(systemName: comparison.symbol)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(comparison == .above && reading.level != .holgado && reading.level != nil
                                ? reading.valueColor : Theme.Colors.textSecondary)
                            .contentTransition(.symbolEffect(.replace))
                            .accessibilityLabel(comparison.phrase)
                    }
                    Text("Normal: \(normalText)")
                        .monospacedDigit()
                }
                .help(reading.comparison.map { "Ahora está \($0.phrase)" } ?? "Normal de las últimas 24 h")
            } else {
                Text("Sin normal todavía")
                    .help("Hace falta al menos media hora de historial para calcularla")
            }
        }
        .font(Theme.Fonts.caption)
        .foregroundStyle(Theme.Colors.textTertiary)
        .lineLimit(1)
    }
}

private struct NoteChip: View {
    let note: VitalReading.Note

    var body: some View {
        Label(note.text, systemImage: note.isWarning ? "exclamationmark.triangle.fill" : "info.circle")
            .font(Theme.Fonts.small)
            .monospacedDigit()
            .foregroundStyle(note.isWarning ? Theme.Colors.warnText : Theme.Colors.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, Theme.Spacing.tight)
            .padding(.vertical, 3)
            .background(note.isWarning ? Theme.Colors.warn.opacity(Theme.badgeFillOpacity) : Theme.Colors.surfaceHover, in: Capsule())
            .help(note.help)
    }
}

private struct VitalSpark: View {
    let values: [Double]
    let normal: Double?
    let domain: ClosedRange<Double>
    let color: Color
    let label: String

    var body: some View {
        if values.count > 1 {
            Chart {
                if let normal {
                    RuleMark(y: .value("Normal", min(max(normal, domain.lowerBound), domain.upperBound)))
                        .foregroundStyle(Theme.Colors.textTertiary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                ForEach(values.indices, id: \.self) { index in
                    AreaMark(x: .value("Momento", index), y: .value(label, values[index]))
                        .foregroundStyle(LinearGradient(colors: [color.opacity(0.26), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Momento", index), y: .value(label, values[index]))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
            }
            .chartXScale(domain: 0...(values.count - 1))
            .chartYScale(domain: domain)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .accessibilityHidden(true)
        } else {
            Text("Juntando datos…")
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

enum VitalSignsMetrics {
    static let tileMinimum: CGFloat = 200
    static let tileRadius: CGFloat = 16
    static let sparkHeight: CGFloat = 36
    static let alertTint = 0.08
}
