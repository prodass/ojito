import OjitoCore
import SwiftUI

struct VitalRing: Identifiable, Equatable {
    enum Kind: String {
        case cpu, memory, disk
    }

    let kind: Kind
    let percent: Double?
    let color: Color
    let textColor: Color

    var id: Kind { kind }

    var label: String {
        switch kind {
        case .cpu: "CPU"
        case .memory: "RAM"
        case .disk: "Disco"
        }
    }

    static func all(_ facts: DetailFacts) -> [VitalRing] {
        let snapshot = facts.snapshot
        let cpu = snapshot?.cpuPercent
        let memory = snapshot?.memory.percent
        let disk = snapshot?.disks.map(\.percent).max()
        return [
            VitalRing(kind: .cpu, percent: cpu, color: facts.level(cpu, threshold: facts.thresholds.cpuPercent),
                      textColor: facts.levelText(cpu, threshold: facts.thresholds.cpuPercent)),
            VitalRing(kind: .memory, percent: memory, color: facts.level(memory, threshold: facts.thresholds.memoryPercent),
                      textColor: facts.levelText(memory, threshold: facts.thresholds.memoryPercent)),
            VitalRing(kind: .disk, percent: disk, color: facts.level(disk, threshold: facts.thresholds.diskPercent),
                      textColor: facts.levelText(disk, threshold: facts.thresholds.diskPercent)),
        ]
    }
}

struct HeaderRings: View {
    let serverID: UUID
    let rings: [VitalRing]
    let namespace: Namespace.ID?

    var body: some View {
        HStack(spacing: Theme.Spacing.tight) {
            ForEach(rings) { ring in
                RingGauge(percent: ring.percent, color: ring.color,
                          diameter: ImmersiveMetrics.headerRing, lineWidth: ImmersiveMetrics.headerRingLine)
                    .ringTravel(ring.kind, serverID: serverID, in: namespace)
                    .help("\(ring.label) \(Format.percent(ring.percent))")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rings.map { "\($0.label) \(Format.percent($0.percent))" }.joined(separator: ", "))
    }
}

struct PanelRing: View {
    let serverID: UUID
    let ring: VitalRing
    let namespace: Namespace.ID?

    var body: some View {
        VStack(spacing: Theme.Spacing.tight) {
            RingGauge(percent: ring.percent, color: ring.color,
                      diameter: ImmersiveMetrics.panelRing, lineWidth: ImmersiveMetrics.panelRingLine)
                .overlay {
                    Text(Format.percent(ring.percent))
                        .font(Theme.Fonts.metricSmall)
                        .foregroundStyle(ring.textColor)
                        .numericTransition(ring.percent?.rounded() ?? 0)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                        .padding(ImmersiveMetrics.panelRingLine * 2)
                }
                .ringTravel(ring.kind, serverID: serverID, in: namespace)
            Text(ring.label)
                .overlineStyle()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ring.label)
        .accessibilityValue(Format.percent(ring.percent))
    }
}

extension View {
    @ViewBuilder
    func ringTravel(_ kind: VitalRing.Kind, serverID: UUID, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedGeometryEffect(id: "\(serverID.uuidString)-\(kind.rawValue)", in: namespace)
        } else {
            self
        }
    }
}

enum ImmersiveMetrics {
    static let panelWidth: CGFloat = 280
    static let panelRing: CGFloat = 54
    static let panelRingLine: CGFloat = 6
    static let headerRing: CGFloat = 16
    static let headerRingLine: CGFloat = 3.5
}
