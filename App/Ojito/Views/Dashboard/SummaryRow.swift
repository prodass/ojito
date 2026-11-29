import SwiftUI
import OjitoCore

struct SummaryRow: View {
    @Environment(MonitorStore.self) private var store

    private static let spacing: CGFloat = 12
    private static let tileMinimum: CGFloat = 160
    private static let twoColumns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: 2)

    var body: some View {
        let summary = Summary(store: store)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Self.spacing) {
                tiles(summary)
                    .frame(minWidth: Self.tileMinimum)
            }
            LazyVGrid(columns: Self.twoColumns, spacing: Self.spacing) {
                tiles(summary)
            }
        }
    }

    @ViewBuilder
    private func tiles(_ summary: Summary) -> some View {
        let traffic = Format.rateParts(summary.trafficIn)
        SummaryTile(title: "En línea", value: "\(summary.reachable)", numericValue: Double(summary.reachable), suffix: " / \(summary.total)")
        SummaryTile(title: "CPU promedio", value: Format.percent(summary.averageCPU), numericValue: summary.averageCPU ?? 0)
        SummaryTile(title: "Alertas activas", value: "\(summary.alerts)", numericValue: Double(summary.alerts),
                    tint: summary.alerts > 0 ? Theme.Colors.warn : Theme.Colors.textPrimary)
        SummaryTile(title: "Tráfico total", value: "↓ \(traffic.value)", numericValue: summary.trafficIn,
                    suffix: " \(traffic.unit)", suffixFont: .system(size: 14, weight: .medium))
    }
}

private struct Summary {
    var total = 0
    var reachable = 0
    var alerts = 0
    var averageCPU: Double?
    var trafficIn = 0.0

    @MainActor
    init(store: MonitorStore) {
        total = store.servers.count
        var cpuValues: [Double] = []
        for server in store.servers {
            let status = store.status(of: server.id)
            if status.isAlert { alerts += 1 }
            guard status.isReachable, let snapshot = store.snapshots[server.id] else { continue }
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
        .padding(24)
        .frame(width: 900)
        .background(Theme.Colors.bgWindow)
}
