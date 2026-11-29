import SwiftUI
import OjitoCore

struct ServicesSection: View {
    let services: [ServiceInfo]
    let disks: [DiskUsage]

    private static let columns = [GridItem(.adaptive(minimum: 128), spacing: 8, alignment: .leading)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Servicios systemd", systemImage: "gearshape.2")
            if services.isEmpty {
                Text("Sin servicios para mostrar.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 8) {
                    ForEach(services) { service in
                        ServiceChip(service: service)
                    }
                }
            }
            sectionTitle("Disco", systemImage: "internaldrive")
                .padding(.top, 10)
            VStack(spacing: 12) {
                ForEach(disks, id: \.mountPoint) { disk in
                    DiskRow(disk: disk)
                }
            }
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    private func sectionTitle(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.cardTitle)
            .foregroundStyle(Theme.Colors.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct ServiceChip: View {
    let service: ServiceInfo

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        let color = dotColor
        HStack(spacing: 7) {
            Image(systemName: "circle.fill")
                .resizable()
                .frame(width: 6, height: 6)
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.8), radius: 3)
                .symbolEffect(.pulse, isActive: isFailed && isVisible && !reduceMotion)
                .accessibilityHidden(true)
            Text(service.name)
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            if service.state != .active {
                Text(label)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(isFailed ? Theme.Colors.dangerText : Theme.Colors.textSecondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isFailed ? Theme.Colors.danger.opacity(Theme.badgeFillOpacity) : Theme.Colors.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(isFailed ? Theme.Colors.danger.opacity(Theme.alertStrokeOpacity) : Theme.Colors.hairline, lineWidth: 1) }
        .animation(Theme.Motion.state, value: service.state)
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(service.name)
        .accessibilityValue(label)
    }

    private var isFailed: Bool { service.state == .failed }

    private var label: String {
        switch service.state {
        case .active: "activo"
        case .inactive: "inactivo"
        case .failed: "falló"
        case .activating: "iniciando"
        case .unknown: "desconocido"
        }
    }

    private var dotColor: Color {
        switch service.state {
        case .active: Theme.Colors.ok
        case .failed: Theme.Colors.danger
        case .activating: Theme.Colors.warn
        case .inactive, .unknown: Theme.Colors.textTertiary
        }
    }
}

private struct DiskRow: View {
    let disk: DiskUsage

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(disk.mountPoint)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Text(Format.diskUsage(disk))
                    .font(Theme.Fonts.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text(Format.percent(disk.percent))
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.usageTextColor(disk.percent))
                    .numericTransition(disk.percent)
            }
            UsageTrack(percent: disk.percent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Disco \(disk.mountPoint)")
        .accessibilityValue("\(Format.diskUsage(disk)), \(Format.percent(disk.percent))")
    }
}

#Preview {
    ServicesSection(services: PreviewData.snapshot.services, disks: PreviewData.snapshot.disks)
        .padding(24)
        .frame(width: 360)
        .background(AmbientBackground(mood: .calm))
}
