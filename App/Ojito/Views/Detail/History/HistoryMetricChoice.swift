import SwiftUI
import OjitoCore

enum HistoryMetricChoice: CaseIterable, Identifiable, Hashable {
    case cpu, memory, load, network, disk, dockerCPU, dockerMemory

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memoria"
        case .load: "Carga"
        case .network: "Red"
        case .disk: "Disco"
        case .dockerCPU: "Docker CPU"
        case .dockerMemory: "Docker RAM"
        }
    }

    var scale: HistoryScale {
        switch self {
        case .cpu, .memory, .disk, .dockerCPU: .percent
        case .load: .load
        case .network: .rate
        case .dockerMemory: .bytes
        }
    }

    var needsDocker: Bool { self == .dockerCPU || self == .dockerMemory }

    func threshold(_ thresholds: Thresholds) -> Double? {
        switch self {
        case .cpu: thresholds.cpuPercent
        case .memory: thresholds.memoryPercent
        case .disk: thresholds.diskPercent
        case .load, .network, .dockerCPU, .dockerMemory: nil
        }
    }

    var coreMetrics: [(metric: HistoryMetric, name: String, color: Color)] {
        switch self {
        case .cpu: [(.cpu, "CPU", Theme.Colors.accent)]
        case .memory: [(.memory, "Memoria", Theme.Colors.memory)]
        case .load: [(.load, "Load 1 min", Theme.Colors.accent)]
        case .network: [(.networkRx, "↓ Entrada", Theme.Colors.netIn), (.networkTx, "↑ Salida", Theme.Colors.netOut)]
        case .disk: []
        case .dockerCPU: [(.dockerCPU, "Docker CPU", Theme.Colors.accent)]
        case .dockerMemory: [(.dockerMemory, "Docker RAM", Theme.Colors.memory)]
        }
    }

    static func available(for snapshot: MetricsSnapshot?) -> [HistoryMetricChoice] {
        allCases.filter { choice in
            if choice == .disk { return !(snapshot?.disks.isEmpty ?? true) }
            if choice.needsDocker { return !(snapshot?.containers?.isEmpty ?? true) }
            return true
        }
    }
}

enum HistoryScale {
    case percent, load, rate, bytes

    private static let oneDecimal = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(Format.locale)
    private static let twoDecimals = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2)).locale(Format.locale)

    func axis(_ value: Double) -> String {
        switch self {
        case .percent: Format.percent(value)
        case .load: value.formatted(Self.oneDecimal)
        case .rate: Format.rate(value)
        case .bytes: Format.bytes(UInt64(max(0, value)))
        }
    }

    func exact(_ value: Double) -> String {
        switch self {
        case .percent: "\(value.formatted(Self.oneDecimal))%"
        case .load: value.formatted(Self.twoDecimals)
        case .rate: Format.rate(value)
        case .bytes: Format.bytes(UInt64(max(0, value)))
        }
    }

    func domain(peak: Double) -> ClosedRange<Double> {
        switch self {
        case .percent: 0...100
        case .load: 0...max(1, (peak * 1.2 * 10).rounded(.up) / 10)
        case .rate: 0...RateScale.niceCeiling(peak)
        case .bytes: 0...max(1_048_576, peak * 1.15)
        }
    }
}

enum RateScale {
    static func niceCeiling(_ bytesPerSecond: Double) -> Double {
        var ceiling = 1_048_576.0
        while ceiling < bytesPerSecond * 1.25 { ceiling *= 2 }
        return ceiling
    }
}

enum HistoryPeriod: CaseIterable, Identifiable, Hashable {
    case minutes15, hour1, hours6, hours24

    var id: Self { self }

    var label: String {
        switch self {
        case .minutes15: "15 min"
        case .hour1: "1 h"
        case .hours6: "6 h"
        case .hours24: "24 h"
        }
    }

    var coreRange: OjitoCore.HistoryRange {
        switch self {
        case .minutes15: .minutes15
        case .hour1: .hour1
        case .hours6: .hours6
        case .hours24: .hours24
        }
    }

    var duration: TimeInterval { coreRange.duration }
}
