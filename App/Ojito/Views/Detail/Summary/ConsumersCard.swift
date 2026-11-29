import SwiftUI
import OjitoCore

struct ConsumersCard: View {
    let snapshot: MetricsSnapshot?
    let open: (DetailTab) -> Void

    var body: some View {
        let processes = Self.processes(in: snapshot)
        let containers = Self.containers(in: snapshot)
        if !processes.isEmpty || !containers.isEmpty {
            DetailCard(title: "Qué está consumiendo ahora") {
                Text("Ordenado por CPU")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } content: {
                DetailColumns(minimum: ConsumerMetrics.columnMinimum) {
                    if !processes.isEmpty {
                        ConsumerList(title: "Procesos", rows: processes, tab: .processes, open: open)
                    }
                    if !containers.isEmpty {
                        ConsumerList(title: "Contenedores", rows: containers, tab: .containers, open: open)
                    }
                }
            }
        }
    }

    static func processes(in snapshot: MetricsSnapshot?) -> [ConsumerRow] {
        guard let snapshot, let received = snapshot.sectionDates[.processes],
              snapshot.timestamp.timeIntervalSince(received) <= ConsumerMetrics.processMaximumAge else { return [] }
        return (snapshot.processes ?? [])
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(ConsumerMetrics.limit)
            .map { process in
                ConsumerRow(id: "pid:\(process.pid)", name: process.name, cpu: process.cpuPercent,
                            cpuOfServer: process.cpuPercent, memory: "RAM \(Format.percent(process.memoryPercent))")
            }
    }

    static func containers(in snapshot: MetricsSnapshot?) -> [ConsumerRow] {
        let cores = Double(max(snapshot?.cpuCores ?? 1, 1))
        return (snapshot?.containers ?? [])
            .filter { $0.state == .running && $0.cpuPercent != nil }
            .sorted { ($0.cpuPercent ?? 0) > ($1.cpuPercent ?? 0) }
            .prefix(ConsumerMetrics.limit)
            .map { container in
                let cpu = container.cpuPercent ?? 0
                return ConsumerRow(id: "container:\(container.id)", name: container.name, cpu: cpu, cpuOfServer: cpu / cores,
                                   memory: container.memoryBytes.map(Format.bytes) ?? "—")
            }
    }
}

struct ConsumerRow: Identifiable, Hashable {
    let id: String
    let name: String
    let cpu: Double
    let cpuOfServer: Double
    let memory: String
}

private struct ConsumerList: View {
    let title: String
    let rows: [ConsumerRow]
    let tab: DetailTab
    let open: (DetailTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            HStack(spacing: Theme.Spacing.tight) {
                Text(title)
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer(minLength: Theme.Spacing.tight)
                SeeAllButton(tab: tab, open: open)
            }
            .frame(minHeight: Theme.Spacing.rowHeight)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { RowSeparator() }
                ConsumerLine(row: row)
            }
        }
    }
}

private struct ConsumerLine: View {
    let row: ConsumerRow

    var body: some View {
        HStack(spacing: Theme.Spacing.inner) {
            Text(row.name)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            CapacityBar(fraction: row.cpuOfServer / 100, color: Theme.usageColor(row.cpuOfServer))
                .frame(width: ConsumerMetrics.barWidth)
            Text(Format.percent(row.cpu))
                .font(Theme.Fonts.metricSmall)
                .foregroundStyle(Theme.usageTextColor(row.cpuOfServer))
                .numericTransition(row.cpu)
                .frame(width: ConsumerMetrics.cpuWidth, alignment: .trailing)
            Text(row.memory)
                .font(Theme.Fonts.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
                .frame(width: ConsumerMetrics.memoryWidth, alignment: .trailing)
        }
        .frame(minHeight: ConsumerMetrics.rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue("CPU \(Format.percent(row.cpu)), memoria \(row.memory)")
    }
}

enum ConsumerMetrics {
    static let limit = 3
    static let processMaximumAge: TimeInterval = 30
    static let columnMinimum: CGFloat = 280
    static let rowHeight: CGFloat = 30
    static let barWidth: CGFloat = 44
    static let cpuWidth: CGFloat = 44
    static let memoryWidth: CGFloat = 72
}
