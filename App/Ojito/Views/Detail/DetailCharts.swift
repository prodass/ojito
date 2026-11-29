import SwiftUI
import OjitoCore

struct DetailCharts: View {
    let serverID: UUID
    let range: HistoryRange

    @Environment(MonitorStore.self) private var store

    private static let maxPoints = 300
    private static let columns = [GridItem(.adaptive(minimum: 280), spacing: Theme.Metrics.cardGap, alignment: .top)]

    var body: some View {
        let state = store.live(serverID)
        let snapshot = state.snapshot
        let cpu = state.cpuSeries(range: range, maxPoints: Self.maxPoints)
        let end = cpu.last?.date ?? snapshot?.timestamp ?? .now
        let window = end.addingTimeInterval(-range.duration)...end
        LazyVGrid(columns: Self.columns, spacing: Theme.Metrics.cardGap) {
            cpuCard(cpu, snapshot: snapshot, window: window)
            memoryCard(snapshot, window: window)
            networkCard(snapshot, window: window)
        }
    }

    private func cpuCard(_ points: [ChartPoint], snapshot: MetricsSnapshot?, window: ClosedRange<Date>) -> some View {
        let current = snapshot?.cpuPercent
        return MetricChartCard(
            title: "CPU",
            value: Format.percent(current),
            numericValue: current ?? 0,
            footnote: snapshot.map { "Load average \(Format.loadAverage($0.load))" } ?? "Load average —",
            points: points,
            color: Theme.Colors.accent,
            domain: 0...100,
            window: window)
    }

    private func memoryCard(_ snapshot: MetricsSnapshot?, window: ClosedRange<Date>) -> some View {
        let memory = snapshot?.memory
        let percent = memory?.percent ?? 0
        let footnote = snapshot.map {
            "\(Format.percent($0.memory.percent)) de \(Format.bytes($0.memory.totalBytes)) · swap \(Format.bytes($0.swap.usedBytes))"
        } ?? "—"
        return MetricChartCard(
            title: "Memoria",
            value: memory.map { Format.bytes($0.usedBytes) } ?? "—",
            numericValue: Double(memory?.usedBytes ?? 0),
            footnote: footnote,
            points: snapshot == nil ? [] : ChartPoint.flat(percent, endingAt: window.upperBound, window: range.duration),
            color: Theme.Colors.memory,
            domain: 0...100,
            window: window)
    }

    private func networkCard(_ snapshot: MetricsSnapshot?, window: ClosedRange<Date>) -> some View {
        let network = snapshot?.network
        let rx = network?.rxBytesPerSecond ?? 0
        let tx = network?.txBytesPerSecond ?? 0
        let ceiling = Self.niceCeiling(max(rx, tx))
        return MetricChartCard(
            title: "Red",
            value: network.map { "↓ \(Format.rate($0.rxBytesPerSecond))" } ?? "—",
            numericValue: rx,
            footnote: "Entrada en azul · salida en naranja",
            points: network == nil ? [] : ChartPoint.flat(rx, endingAt: window.upperBound, window: range.duration),
            color: Theme.Colors.netIn,
            fillOpacity: 0.12,
            secondaryPoints: network == nil ? [] : ChartPoint.flat(tx, endingAt: window.upperBound, window: range.duration),
            domain: 0...ceiling,
            window: window)
    }

    private static func niceCeiling(_ bytesPerSecond: Double) -> Double {
        var ceiling = 1_048_576.0
        while ceiling < bytesPerSecond * 1.25 { ceiling *= 2 }
        return ceiling
    }
}

#Preview {
    DetailCharts(serverID: PreviewData.server.id, range: .fifteenMinutes)
        .environment(MonitorStore.bootstrap())
        .environment(\.locale, Format.locale)
        .padding(24)
        .frame(width: 1100)
        .background(AmbientBackground(mood: .calm))
}
