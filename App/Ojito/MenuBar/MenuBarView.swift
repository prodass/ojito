import AppKit
import SwiftUI
import OjitoCore

struct MenuBarView: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuBarHeader()
            if !store.activeAlerts.isEmpty {
                AlertBanner(alerts: store.activeAlerts)
                    .stateTransition()
            }
            ServerRowList(servers: store.servers, onSelect: openDetail, onTerminal: openTerminal)
            Rectangle()
                .fill(Theme.Colors.hairline)
                .frame(height: 1)
                .padding(.vertical, 8)
                .padding(.horizontal, 16)
            MenuBarActions(servers: store.servers, openDashboard: openDashboard)
        }
        .frame(width: MenuBarMetrics.width)
        .background(alignment: .top) { MenuBarMoodGlow() }
        .animation(Theme.Motion.state, value: store.activeAlerts)
        .environment(\.locale, Format.locale)
        .preferredColorScheme(.dark)
    }

    private func openDashboard() {
        openWindow(id: WindowID.dashboard)
        NSApp.activate()
    }

    private func openDetail(_ id: UUID) {
        MenuBarNavigation.shared.showDetail(of: id)
        openDashboard()
    }

    private func openTerminal(_ id: UUID) {
        store.terminals.setWindowed(id, true)
        openWindow(id: WindowID.terminal, value: id)
        NSApp.activate()
    }
}

private struct MenuBarMoodGlow: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let mood = AmbientMood(store.worstStatus)
        LinearGradient(colors: [mood.glow.opacity(reduceTransparency ? 0 : 0.55), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: MenuBarMetrics.glowHeight)
            .animation(Theme.Motion.mood, value: mood)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct MenuBarHeader: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = store.servers.count
        let reachable = store.servers.count { store.status(of: $0.id).isReachable }
        let worst = store.worstStatus
        let isLive = store.latestUpdate != nil
        HStack(spacing: 14) {
            ZStack {
                RingGauge(percent: total == 0 ? 0 : Double(reachable) / Double(total) * 100,
                          color: worst.isAlert ? Theme.statusColor(worst) : Theme.Colors.ok,
                          diameter: MenuBarMetrics.ringDiameter, lineWidth: 4)
                Text("\(reachable)")
                    .font(Theme.Fonts.metricSmall)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .numericTransition(Double(reachable))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Servidores")
                    .font(MenuBarMetrics.titleFont)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(reachable) de \(total) en línea")
                    .font(Theme.Fonts.small)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .contentTransition(.numericText(value: Double(reachable)))
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "circle.fill")
                    .resizable()
                    .frame(width: 6, height: 6)
                    .foregroundStyle(isLive ? Theme.Colors.ok : Theme.Colors.textTertiary)
                    .shadow(color: isLive ? Theme.Colors.ok.opacity(0.8) : .clear, radius: 3)
                    .symbolEffect(.breathe, isActive: isLive && !reduceMotion)
                    .accessibilityHidden(true)
                Text(isLive ? "En vivo" : "Conectando…")
            }
            .font(Theme.Fonts.small)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.Colors.surface, in: Capsule())
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 12, trailing: 14))
        .animation(Theme.Motion.state, value: reachable)
    }
}

private struct AlertBanner: View {
    let alerts: [ActiveAlert]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDown = alerts.contains { $0.kind == .down }
        let tint = isDown ? Theme.Colors.danger : Theme.Colors.warn
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isDown ? "bolt.horizontal.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.wiggle, options: .nonRepeating, value: reduceMotion ? 0 : alerts.count)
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
        .padding(EdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 12))
        .surface(radius: MenuBarMetrics.bannerRadius, tint: tint)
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
    let onTerminal: (UUID) -> Void

    var body: some View {
        if servers.isEmpty {
            Text("Sin servidores. Agregalos en Ajustes.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        } else if servers.count > MenuBarMetrics.maxVisibleRows {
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
                ServerRow(server: server, action: { onSelect(server.id) }, openTerminal: { onTerminal(server.id) })
                    .staggeredAppearance(index: index)
            }
        }
        .padding(.horizontal, 6)
    }
}

private struct ServerRow: View {
    let server: ServerConfig
    let action: () -> Void
    let openTerminal: () -> Void

    @Environment(MonitorStore.self) private var store
    @State private var isHovered = false

    var body: some View {
        let state = store.live(server.id)
        let status = state.status
        let snapshot = state.snapshot
        let showsMetrics = status.isReachable && status.connectionRejection == nil
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 11) {
                StatusDot(status: status, size: 8)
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
                StaleDimming(freshness: showsMetrics ? store.freshness(of: .core, for: server.id) : nil, captionAlignment: .center) {
                    MetricColumns(snapshot: showsMetrics ? snapshot : nil)
                }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Ver el detalle de \(server.name)")
            Button(action: openTerminal) {
                Label("Terminal", systemImage: "terminal")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(RowActionButtonStyle())
            .help("Abrir la terminal de \(server.name)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: MenuBarMetrics.rowHeight)
        .background(isHovered ? Theme.Colors.surfaceHover : .clear, in: .rect(cornerRadius: Theme.Metrics.buttonRadius, style: .continuous))
        .onHover { hovering in
            withAnimation(Theme.Motion.tap) { isHovered = hovering }
        }
    }

    private func subtitle(status: ServerStatus, snapshot: MetricsSnapshot?) -> String {
        if let rejection = status.connectionRejection {
            return [server.provider?.kind.displayName, Self.rejectionSummary(rejection)].compactMap(\.self).joined(separator: " · ")
        }
        let detail: String? = switch status {
        case .down(let since): "caído hace \(Format.elapsed(since: since, now: .now))"
        case .unknown: "Conectando…"
        case .online, .attention: snapshot.map { Format.uptime($0.uptime) }
        }
        return [server.provider?.kind.displayName, detail].compactMap(\.self).joined(separator: " · ")
    }

    private static func rejectionSummary(_ rejection: ConnectionRejection) -> String {
        switch rejection {
        case .hostKeyChanged: "la llave del servidor cambió"
        case .permissionDenied: "credenciales rechazadas"
        case .localCredential: "credencial de esta Mac ilegible"
        case .unsupported: "conexión no soportada"
        }
    }
}

private struct MetricColumns: View {
    let snapshot: MetricsSnapshot?

    var body: some View {
        HStack(spacing: 10) {
            MetricColumn(label: "CPU", percent: snapshot?.cpuPercent)
            MetricColumn(label: "RAM", percent: snapshot?.memory.percent)
            MetricColumn(label: "Disco", percent: snapshot?.rootDisk?.percent)
        }
        .font(Theme.Fonts.small)
    }
}

private struct MetricColumn: View {
    let label: String
    let percent: Double?

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(label)
                .font(Theme.Fonts.overline)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text(Format.percent(percent))
                .font(Theme.Fonts.metricSmall)
                .foregroundStyle(percent == nil ? Theme.Colors.textTertiary : Theme.usageTextColor(percent))
                .numericTransition(percent?.rounded() ?? 0)
            UsageTrack(percent: percent ?? 0)
                .frame(width: MenuBarMetrics.microBarWidth)
                .opacity(percent == nil ? 0 : 1)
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
            MenuRow(title: "Abrir dashboard", systemImage: "macwindow", shortcut: "⌘D", action: openDashboard)
                .keyboardShortcut("d")
            MenuRow(title: "Conectar por SSH…", systemImage: "terminal", shortcut: "⌘T", isExpanded: showsSSHList) {
                withAnimation(Theme.Motion.layout) { showsSSHList.toggle() }
            }
            .keyboardShortcut("t")
            if showsSSHList {
                sshList
                    .stateTransition()
            }
            MenuRow(title: "Preferencias…", systemImage: "gearshape", shortcut: "⌘,") {
                openSettings()
                NSApp.activate()
            }
            .keyboardShortcut(",")
            MenuRow(title: "Salir", systemImage: "power", shortcut: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(EdgeInsets(top: 0, leading: 6, bottom: 8, trailing: 6))
    }

    private var sshList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(servers) { server in
                MenuRow(title: server.name, systemImage: "chevron.right", shortcut: nil, indent: true) { connect(to: server) }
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
    let systemImage: String
    let shortcut: String?
    var indent = false
    var isExpanded: Bool?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .imageScale(indent ? .small : .medium)
                    .foregroundStyle(isHovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                    .frame(width: MenuBarMetrics.menuIconWidth)
                Text(title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                if let isExpanded {
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
                if let shortcut {
                    Text(shortcut)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .font(Theme.Fonts.bodyMedium)
            .padding(.leading, indent ? 26 : 10)
            .padding(.trailing, 10)
            .frame(height: MenuBarMetrics.menuRowHeight)
            .background(isHovered ? Theme.Colors.surfaceHover : .clear, in: .rect(cornerRadius: Theme.Metrics.badgeRadius + 2, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Theme.Motion.tap) { isHovered = hovering }
        }
    }
}

enum MenuBarMetrics {
    static let width: CGFloat = 368
    static let rowHeight: CGFloat = 56
    static let menuRowHeight: CGFloat = 32
    static let menuIconWidth: CGFloat = 18
    static let microBarWidth: CGFloat = 30
    static let ringDiameter: CGFloat = 36
    static let glowHeight: CGFloat = 140
    static let maxVisibleRows = 8
    static let bannerMaxLines = 4
    static let bannerRadius: CGFloat = 14
    static let bannerText = Color(hex: 0xFFD9A0)
    static let titleFont = Font.system(size: 15, weight: .semibold)
    static let rowTitleFont = Font.system(size: 13, weight: .semibold)
}

#Preview {
    MenuBarView()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
}
