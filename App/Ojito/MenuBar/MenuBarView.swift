import AppKit
import SwiftUI
import OjitoCore

struct MenuBarView: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    private var monitor: AlertMonitor { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuBarHeader(isLive: store.latestUpdate != nil)
            if !monitor.activeAlerts.isEmpty {
                AlertBanner(alerts: monitor.activeAlerts)
                    .stateTransition()
            }
            ServerRowList(servers: store.servers, onSelect: openDetail)
            Divider()
                .overlay(Theme.Colors.bgControl)
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
            MenuBarActions(servers: store.servers, openDashboard: openDashboard)
        }
        .frame(width: MenuBarMetrics.width)
        .animation(Theme.Motion.state, value: monitor.activeAlerts)
        .environment(\.locale, Format.locale)
        .task { monitor.start(store: store) }
    }

    private func openDashboard() {
        openWindow(id: WindowID.dashboard)
        NSApp.activate()
    }

    private func openDetail(_ id: UUID) {
        MenuBarNavigation.shared.showDetail(of: id)
        openDashboard()
    }
}

private struct MenuBarHeader: View {
    let isLive: Bool

    var body: some View {
        HStack {
            Text("Servidores")
                .font(MenuBarMetrics.titleFont)
                .foregroundStyle(Theme.Colors.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(isLive ? Theme.Colors.ok : Theme.Colors.textTertiary)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(isLive ? "En vivo" : "Conectando…")
            }
            .font(Theme.Fonts.small)
            .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 10, trailing: 16))
    }
}

private struct AlertBanner: View {
    let alerts: [ActiveAlert]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.Colors.warn)
                .padding(.top, 1)
                .accessibilityHidden(true)
            message
                .font(Theme.Fonts.caption)
                .lineSpacing(2)
                .lineLimit(MenuBarMetrics.bannerMaxLines)
                .foregroundStyle(MenuBarMetrics.bannerText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .background(Theme.Colors.warn.opacity(MenuBarMetrics.bannerOpacity), in: .rect(cornerRadius: Theme.Metrics.buttonRadius))
        .padding(EdgeInsets(top: 0, leading: 12, bottom: 10, trailing: 12))
        .accessibilityElement(children: .combine)
    }

    private var message: Text {
        BannerLine.lines(for: alerts).enumerated().reduce(Text("")) { text, entry in
            let (index, line) = entry
            let name = Text(line.name).bold().foregroundStyle(line.isDown ? Theme.Colors.dangerText : Theme.Colors.warnText)
            let separator = index == 0 ? "" : " "
            return Text("\(text)\(separator)\(name)\(line.detail)")
        }
    }
}

private struct BannerLine {
    let name: String
    let isDown: Bool
    let detail: String

    static func lines(for alerts: [ActiveAlert]) -> [BannerLine] {
        var order: [UUID] = []
        var grouped: [UUID: [ActiveAlert]] = [:]
        for alert in alerts {
            if grouped[alert.server.id] == nil { order.append(alert.server.id) }
            grouped[alert.server.id, default: []].append(alert)
        }
        return order.compactMap { id in
            guard let items = grouped[id], let first = items.first else { return nil }
            if first.kind == .down {
                return BannerLine(name: first.server.name, isDown: true, detail: " no responde.")
            }
            let reasons = items.map(\.summary.lowercasedFirst).joined(separator: ", ")
            return BannerLine(name: first.server.name, isDown: false, detail: " · \(reasons).")
        }
    }
}

private struct ServerRowList: View {
    let servers: [ServerConfig]
    let onSelect: (UUID) -> Void

    var body: some View {
        if servers.count > MenuBarMetrics.maxVisibleRows {
            ScrollView {
                rows
            }
            .frame(height: MenuBarMetrics.rowHeight * CGFloat(MenuBarMetrics.maxVisibleRows))
        } else {
            rows
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(servers.enumerated()), id: \.element.id) { index, server in
                ServerRow(server: server) { onSelect(server.id) }
                    .staggeredAppearance(index: index)
            }
        }
        .padding(.horizontal, 6)
    }
}

private struct ServerRow: View {
    let server: ServerConfig
    let action: () -> Void

    @Environment(MonitorStore.self) private var store
    @State private var isHovered = false

    var body: some View {
        let status = store.status(of: server.id)
        let snapshot = store.snapshots[server.id]
        Button(action: action) {
            HStack(spacing: 10) {
                StatusDot(status: status, size: 9, showsHalo: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.name)
                        .font(MenuBarMetrics.rowTitleFont)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(subtitle(status: status, snapshot: snapshot))
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                MetricColumns(snapshot: status.isReachable ? snapshot : nil)
            }
            .padding(10)
            .frame(height: MenuBarMetrics.rowHeight)
            .background(isHovered ? MenuBarMetrics.hoverFill : .clear, in: .rect(cornerRadius: Theme.Metrics.buttonRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Theme.Motion.tap) { isHovered = hovering }
        }
        .help("Ver el detalle de \(server.name)")
    }

    private func subtitle(status: ServerStatus, snapshot: MetricsSnapshot?) -> String {
        let detail: String? = switch status {
        case .down(let since): "caído hace \(Format.elapsed(since: since, now: .now))"
        case .unknown: "Conectando…"
        case .online, .attention: snapshot.map { Format.uptime($0.uptime) }
        }
        return [server.provider?.kind.displayName, detail].compactMap(\.self).joined(separator: " · ")
    }
}

private struct MetricColumns: View {
    let snapshot: MetricsSnapshot?

    var body: some View {
        HStack(spacing: 10) {
            MetricColumn(label: "CPU", percent: snapshot?.cpuPercent)
            MetricColumn(label: "RAM", percent: snapshot?.memory.percent)
            MetricColumn(label: "Disco", percent: snapshot?.rootDisk?.percent)
                .frame(width: MenuBarMetrics.diskColumnWidth, alignment: .trailing)
        }
        .font(Theme.Fonts.small)
    }
}

private struct MetricColumn: View {
    let label: String
    let percent: Double?

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(label)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text(Format.percent(percent))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(percent == nil ? Theme.Colors.textTertiary : Theme.usageTextColor(percent))
                .numericTransition(percent?.rounded() ?? 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Format.percent(percent))
    }
}

private struct MenuBarActions: View {
    let servers: [ServerConfig]
    let openDashboard: () -> Void

    @Environment(\.openSettings) private var openSettings
    @State private var showsSSHList = false
    @State private var sshError: String?

    var body: some View {
        VStack(spacing: 0) {
            MenuRow(title: "Abrir dashboard", shortcut: "⌘D", action: openDashboard)
                .keyboardShortcut("d")
            MenuRow(title: "Conectar por SSH…", shortcut: "⌘T") {
                withAnimation(Theme.Motion.layout) { showsSSHList.toggle() }
            }
            .keyboardShortcut("t")
            if showsSSHList {
                sshList
                    .stateTransition()
            }
            MenuRow(title: "Preferencias…", shortcut: "⌘,") {
                openSettings()
                NSApp.activate()
            }
            .keyboardShortcut(",")
            MenuRow(title: "Salir", shortcut: nil) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(EdgeInsets(top: 0, leading: 6, bottom: 8, trailing: 6))
    }

    private var sshList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(servers) { server in
                MenuRow(title: server.name, shortcut: nil, indent: true) { connect(to: server) }
            }
            if let sshError {
                Text(sshError)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.dangerText)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 4)
            }
        }
    }

    private func connect(to server: ServerConfig) {
        Task {
            do {
                try await TerminalLauncher.openSSH(to: server)
                sshError = nil
                showsSSHList = false
            } catch {
                sshError = error.localizedDescription
            }
        }
    }
}

private struct MenuRow: View {
    let title: String
    let shortcut: String?
    var indent = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .font(Theme.Fonts.bodyMedium)
            .padding(.leading, indent ? 22 : 10)
            .padding(.trailing, 10)
            .frame(height: MenuBarMetrics.menuRowHeight)
            .background(isHovered ? MenuBarMetrics.hoverFill : .clear, in: .rect(cornerRadius: Theme.Metrics.badgeRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

enum MenuBarMetrics {
    static let width: CGFloat = 360
    static let rowHeight: CGFloat = 52
    static let menuRowHeight: CGFloat = 32
    static let diskColumnWidth: CGFloat = 34
    static let maxVisibleRows = 8
    static let bannerMaxLines = 4
    static let bannerOpacity = 0.14
    static let bannerText = Color(hex: 0xFFD9A0)
    static let hoverFill = Color.white.opacity(0.06)
    static let titleFont = Font.system(size: 14, weight: .semibold)
    static let rowTitleFont = Font.system(size: 13, weight: .semibold)
}

#Preview {
    MenuBarView()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
}
