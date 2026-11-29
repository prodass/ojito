import SwiftUI
import OjitoCore

struct ServicesSection: View {
    let services: [ServiceInfo]
    let disks: [DiskUsage]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("Servicios systemd")
                .padding(.bottom, 4)
            if services.isEmpty {
                Text("Sin servicios para mostrar.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(services) { service in
                ServiceRow(service: service)
            }
            sectionTitle("Disco")
                .padding(.top, 16)
                .padding(.bottom, 4)
            ForEach(disks, id: \.mountPoint) { disk in
                DiskRow(disk: disk)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.bgCard, in: RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Theme.Fonts.cardTitle)
            .foregroundStyle(Theme.Colors.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct ServiceRow: View {
    let service: ServiceInfo

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(service.name)
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(label)
                .font(Theme.Fonts.caption)
                .foregroundStyle(service.state == .failed ? Theme.Colors.dangerText : Theme.Colors.textSecondary)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.Colors.bgControl)
                .frame(height: 1)
        }
        .animation(Theme.Motion.state, value: service.state)
        .accessibilityElement(children: .combine)
    }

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
        VStack(spacing: 6) {
            HStack {
                Text(disk.mountPoint)
                    .font(Theme.Fonts.mono)
                Spacer()
                Text(Format.diskUsage(disk))
                    .monospacedDigit()
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            UsageTrack(percent: disk.percent)
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Disco \(disk.mountPoint)")
        .accessibilityValue("\(Format.diskUsage(disk)), \(Format.percent(disk.percent))")
    }
}

#Preview {
    ServicesSection(services: PreviewData.snapshot.services, disks: PreviewData.snapshot.disks)
        .padding(24)
        .frame(width: 340)
        .background(Theme.Colors.bgWindow)
}
