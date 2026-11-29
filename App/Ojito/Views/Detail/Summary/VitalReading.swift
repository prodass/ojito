import SwiftUI
import OjitoCore

struct VitalReading: Equatable {
    struct Note: Hashable {
        let text: String
        let help: String
        let isWarning: Bool
    }

    let label: String
    let value: String
    let unit: String
    let numeric: Double
    let level: VitalBaseline.Level?
    let comparison: VitalBaseline.Comparison?
    let normalText: String?
    let context: String
    var notes: [Note] = []
    let recent: [Double]
    let normal: Double?
    let domain: ClosedRange<Double>
    let baseColor: Color

    var color: Color {
        switch level {
        case .alLimite: Theme.Colors.danger
        case .exigido: Theme.Colors.warn
        case .holgado, nil: baseColor
        }
    }

    var valueColor: Color {
        switch level {
        case .alLimite: Theme.Colors.dangerText
        case .exigido: Theme.Colors.warnText
        case .holgado, nil: Theme.Colors.textPrimary
        }
    }

    var accessibilityValue: String {
        let parts: [String?] = [
            "\(value) \(unit)",
            level?.title,
            normalText.map { "normal \($0)" },
            comparison?.phrase,
            context,
        ]
        return (parts.compactMap(\.self) + notes.map(\.text)).joined(separator: ", ")
    }
}

extension VitalReading {
    static let stealNotice = 5.0
    static let iowaitNotice = 5.0
    static let swapWarningFraction = 0.1
    static let diskFillWarningDays = 14.0
    static let percentFloor = 5.0
    static let rateFloor = 64.0 * 1024

    private static let oneDecimal = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).locale(Format.locale)

    static func cpu(_ snapshot: MetricsSnapshot?, threshold: Double, track: VitalTrack) -> VitalReading {
        let value = snapshot?.cpuPercent
        var notes: [Note] = []
        if let breakdown = snapshot?.cpuBreakdown {
            if breakdown.stealPercent >= stealNotice {
                notes.append(Note(
                    text: "Robo del proveedor \(Format.percent(breakdown.stealPercent))",
                    help: "El proveedor del VPS le está dando parte de este procesador a otros clientes. Si se sostiene, el servidor responde más lento aunque no parezca exigido.",
                    isWarning: true))
            }
            if breakdown.iowaitPercent >= iowaitNotice {
                notes.append(Note(
                    text: "Esperando al disco \(Format.percent(breakdown.iowaitPercent))",
                    help: "El procesador pasa tiempo parado esperando lecturas o escrituras. Suele indicar un disco lento o muy exigido.",
                    isWarning: true))
            }
        }
        return VitalReading(
            label: "CPU", value: percentText(value), unit: "%", numeric: value ?? 0,
            level: value.map { VitalBaseline.level(of: $0, threshold: threshold) },
            comparison: compare(value, track.normal, floor: percentFloor),
            normalText: track.normal.map(Format.percent),
            context: snapshot.map(loadText) ?? "—",
            notes: notes, recent: track.recent, normal: track.normal, domain: 0...100, baseColor: Theme.Colors.accent)
    }

    static func memory(_ snapshot: MetricsSnapshot?, threshold: Double, track: VitalTrack) -> VitalReading {
        let value = snapshot?.memory.percent
        var notes: [Note] = []
        if let snapshot, snapshot.swap.usedBytes > 0 {
            let heavy = Double(snapshot.swap.usedBytes) > Double(snapshot.memory.totalBytes) * swapWarningFraction
            notes.append(Note(
                text: "Usando swap \(Format.bytes(snapshot.swap.usedBytes))",
                help: "Cuando falta memoria, el sistema usa el disco como reserva (swap), que es mucho más lento que la RAM.",
                isWarning: heavy))
        }
        let context = snapshot.map { memory in
            let free = memory.memory.totalBytes - min(memory.memory.usedBytes, memory.memory.totalBytes)
            return "Libre \(Format.bytes(free)) de \(Format.bytes(memory.memory.totalBytes))"
        }
        return VitalReading(
            label: "Memoria", value: percentText(value), unit: "%", numeric: value ?? 0,
            level: value.map { VitalBaseline.level(of: $0, threshold: threshold) },
            comparison: compare(value, track.normal, floor: percentFloor),
            normalText: track.normal.map(Format.percent),
            context: context ?? "—",
            notes: notes, recent: track.recent, normal: track.normal, domain: 0...100, baseColor: Theme.Colors.memory)
    }

    static func disk(_ worst: DiskUsage?, threshold: Double, track: VitalTrack, daysUntilFull: Double?) -> VitalReading {
        let value = worst?.percent
        var notes: [Note] = []
        if let daysUntilFull {
            notes.append(Note(
                text: DiskSeries.fillText(daysUntilFull).capitalizedFirst,
                help: "Proyección según cómo creció el disco en las últimas horas.",
                isWarning: daysUntilFull < diskFillWarningDays))
        }
        let context = worst.map { disk in
            "\(disk.mountPoint) · \(Format.bytes(disk.totalBytes - min(disk.usedBytes, disk.totalBytes))) libres"
        }
        return VitalReading(
            label: "Disco", value: percentText(value), unit: "%", numeric: value ?? 0,
            level: value.map { VitalBaseline.level(of: $0, threshold: threshold) },
            comparison: compare(value, track.normal, floor: percentFloor),
            normalText: track.normal.map(Format.percent),
            context: context ?? "—",
            notes: notes, recent: track.recent, normal: track.normal, domain: 0...100, baseColor: Theme.Colors.disk)
    }

    static func network(_ rate: NetworkRate?, track: VitalTrack) -> VitalReading {
        let rx = rate?.rxBytesPerSecond
        let parts = rx.map(Format.rateParts)
        let peak = max(track.recent.max() ?? 0, track.normal ?? 0, rx ?? 0)
        return VitalReading(
            label: "Red", value: parts.map { "↓ \($0.value)" } ?? "—", unit: parts?.unit ?? "", numeric: rx ?? 0,
            level: nil,
            comparison: compare(rx, track.normal, floor: rateFloor),
            normalText: track.normal.map(Format.rate),
            context: rate.map { "↑ \(Format.rate($0.txBytesPerSecond)) de salida" } ?? "—",
            recent: track.recent, normal: track.normal, domain: 0...RateScale.niceCeiling(peak), baseColor: Theme.Colors.netIn)
    }

    private static func compare(_ value: Double?, _ normal: Double?, floor: Double) -> VitalBaseline.Comparison? {
        guard let value, let normal else { return nil }
        return VitalBaseline.comparison(of: value, normal: normal, floor: floor)
    }

    private static func percentText(_ value: Double?) -> String {
        value.map { String(Int($0.rounded())) } ?? "—"
    }

    private static func loadText(_ snapshot: MetricsSnapshot) -> String {
        guard let cores = snapshot.cpuCores, cores > 0 else { return "Carga \(snapshot.load.one.formatted(oneDecimal))" }
        return "Carga \((snapshot.load.one / Double(cores)).formatted(oneDecimal)) por núcleo"
    }
}

extension VitalBaseline.Level {
    var title: String {
        switch self {
        case .holgado: "Holgado"
        case .exigido: "Exigido"
        case .alLimite: "Al límite"
        }
    }

    var color: Color {
        switch self {
        case .holgado: Theme.Colors.ok
        case .exigido: Theme.Colors.warn
        case .alLimite: Theme.Colors.danger
        }
    }

    var textColor: Color {
        switch self {
        case .holgado: Theme.Colors.ok
        case .exigido: Theme.Colors.warnText
        case .alLimite: Theme.Colors.dangerText
        }
    }
}

extension VitalBaseline.Comparison {
    var symbol: String {
        switch self {
        case .above: "arrow.up.right"
        case .usual: "equal"
        case .below: "arrow.down.right"
        }
    }

    var phrase: String {
        switch self {
        case .above: "por encima de lo normal"
        case .usual: "como siempre"
        case .below: "por debajo de lo normal"
        }
    }

    var badge: String {
        switch self {
        case .above: "Más que lo normal"
        case .usual: "Como siempre"
        case .below: "Menos que lo normal"
        }
    }
}

private extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
