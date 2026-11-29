import SwiftUI
import OjitoCore

struct ProcessesSection: View {
    let processes: [ProcessUsage]?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Procesos", systemImage: "cpu")
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(Theme.Metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    @ViewBuilder
    private var content: some View {
        switch processes {
        case nil:
            emptyMessage("Cargando procesos…", systemImage: "hourglass")
        case let list? where list.isEmpty:
            emptyMessage("El servidor no informa procesos: su ps no admite las opciones necesarias.", systemImage: "questionmark.circle")
        case let list?:
            VStack(spacing: 2) {
                ProcessColumnsHeader()
                ForEach(Array(list.enumerated()), id: \.element.id) { index, process in
                    ProcessRow(process: process)
                        .staggeredAppearance(index: index)
                }
            }
        }
    }

    private func emptyMessage(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.vertical, 8)
    }
}

private enum ProcessColumns {
    static let pid: CGFloat = 64
    static let usage: CGFloat = 104
    static let spacing: CGFloat = 14
}

private struct ProcessColumnsHeader: View {
    var body: some View {
        HStack(spacing: ProcessColumns.spacing) {
            Text("PID").frame(width: ProcessColumns.pid, alignment: .leading)
            Text("Nombre").frame(maxWidth: .infinity, alignment: .leading)
            Text("CPU").frame(width: ProcessColumns.usage, alignment: .leading)
            Text("RAM").frame(width: ProcessColumns.usage, alignment: .leading)
        }
        .overlineStyle()
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .accessibilityHidden(true)
    }
}

private struct ProcessRow: View {
    let process: ProcessUsage

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: ProcessColumns.spacing) {
            Text(process.pid, format: .number.grouping(.never))
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textTertiary)
                .frame(width: ProcessColumns.pid, alignment: .leading)
            Text(process.name)
                .font(Theme.Fonts.bodyMedium)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            UsageCell(percent: process.cpuPercent)
            UsageCell(percent: process.memoryPercent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(isHovered ? Theme.Colors.surfaceHover : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { isHovered = $0 }
        .animation(Theme.Motion.tap, value: isHovered)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(process.name), PID \(process.pid)")
        .accessibilityValue("CPU \(Format.percent(process.cpuPercent)), RAM \(Format.percent(process.memoryPercent))")
    }
}

private struct UsageCell: View {
    let percent: Double

    var body: some View {
        HStack(spacing: 8) {
            UsageTrack(percent: percent)
                .frame(width: 44)
            Text(Format.percent(percent))
                .font(Theme.Fonts.metricSmall)
                .foregroundStyle(Theme.usageTextColor(percent))
                .numericTransition(percent)
        }
        .frame(width: ProcessColumns.usage, alignment: .leading)
    }
}

#Preview {
    ProcessesSection(processes: [
        ProcessUsage(pid: 812, name: "node", cpuPercent: 42.5, memoryPercent: 18.2),
        ProcessUsage(pid: 1204, name: "postgres", cpuPercent: 12.1, memoryPercent: 24.7),
        ProcessUsage(pid: 77, name: "nginx: worker process", cpuPercent: 2.3, memoryPercent: 0.8),
        ProcessUsage(pid: 1, name: "systemd", cpuPercent: 0, memoryPercent: 0.3),
    ])
    .environment(\.locale, Format.locale)
    .padding(24)
    .frame(width: 640)
    .background(AmbientBackground(mood: .calm))
}
