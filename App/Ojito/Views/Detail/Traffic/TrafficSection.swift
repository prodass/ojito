import Charts
import SwiftUI
import OjitoCore

struct TrafficSection: View {
    let server: ServerConfig
    let traffic: TrafficSummary?
    var now = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Tráfico de nginx", systemImage: "arrow.left.arrow.right")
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
        switch traffic?.access {
        case nil:
            message("No hay un access.log de nginx en /var/log/nginx.", systemImage: "network.slash")
        case .denied:
            TrafficDeniedHelp(username: server.username)
        case .available:
            if let traffic, traffic.statuses.total > 0 {
                TrafficOverview(traffic: traffic, now: now)
            } else {
                message("nginx no registró pedidos todavía.", systemImage: "tray")
            }
        }
    }

    private func message(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.vertical, 8)
    }
}

private struct TrafficDeniedHelp: View {
    let username: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Sin permiso para leer /var/log/nginx/access.log", systemImage: "lock.fill")
                .font(Theme.Fonts.bodyMedium)
                .foregroundStyle(Theme.Colors.warnText)
            Text("nginx guarda sus logs para el grupo adm. Sumá a \(username) a ese grupo en el servidor y volvé a conectar:")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("sudo usermod -aG adm \(username)")
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.Colors.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Metrics.buttonRadius, style: .continuous))
            Text("Ojito no ejecuta este comando: lo corrés vos con un usuario que tenga sudo.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        .padding(.vertical, 4)
    }
}

private struct TrafficOverview: View {
    let traffic: TrafficSummary
    let now: Date

    var body: some View {
        let requests = traffic.requestsPerMinute(at: now)
        VStack(alignment: .leading, spacing: 18) {
            if traffic.isStale(at: now) {
                StaleNotice(lastActivity: traffic.lastActivity, now: now)
            }
            HStack(alignment: .top, spacing: 28) {
                TrafficFigure(title: "Pedidos/min", value: "\(requests)", numeric: Double(requests))
                TrafficFigure(title: "5xx (5 min)", value: Format.percent(serverErrorPercent), numeric: serverErrorPercent ?? 0,
                              tint: (serverErrorPercent ?? 0) >= ServerHealth.serverErrorPercent ? Theme.Colors.dangerText : Theme.Colors.textPrimary)
                TrafficFigure(title: "Servido", value: Format.bytes(traffic.bytesServed), numeric: Double(traffic.bytesServed))
            }
            RequestsChart(minutes: traffic.minutes)
                .frame(height: Theme.Metrics.chartHeight)
            StatusBar(statuses: traffic.statuses)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Metrics.cardGap) { rankings }
                VStack(alignment: .leading, spacing: Theme.Metrics.cardGap) { rankings }
            }
        }
    }

    @ViewBuilder
    private var rankings: some View {
        RankingList(title: "Rutas más pedidas", items: traffic.topPaths, monospaced: true)
        RankingList(title: "IPs más activas", items: traffic.topClients, monospaced: true)
    }

    private var serverErrorPercent: Double? {
        let window = traffic.window(ServerHealth.serverErrorWindow, endingAt: now)
        guard window.requests > 0 else { return nil }
        return Double(window.serverErrors * 100) / Double(window.requests)
    }
}

private struct StaleNotice: View {
    let lastActivity: Date?
    let now: Date

    var body: some View {
        Label {
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(Theme.Colors.warn)
        }
        .font(Theme.Fonts.caption)
        .foregroundStyle(Theme.Colors.textSecondary)
    }

    private var message: String {
        guard let lastActivity else { return "nginx no registró pedidos recientes: los datos de abajo pueden ser viejos." }
        return "Sin pedidos desde hace \(Format.elapsed(since: lastActivity, now: now)): los datos de abajo son de antes."
    }
}

private struct TrafficFigure: View {
    let title: String
    let value: String
    let numeric: Double
    var tint = Theme.Colors.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).overlineStyle()
            Text(value)
                .font(Theme.Fonts.metricBig)
                .foregroundStyle(tint)
                .numericTransition(numeric)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RequestsChart: View {
    let minutes: [TrafficSummary.Minute]

    var body: some View {
        Chart(minutes, id: \.date) { minute in
            BarMark(x: .value("Minuto", minute.date, unit: .minute), y: .value("Pedidos", minute.requests - minute.serverErrors))
                .foregroundStyle(Theme.Colors.accent.gradient)
                .cornerRadius(2)
            BarMark(x: .value("Minuto", minute.date, unit: .minute), y: .value("Pedidos", minute.serverErrors))
                .foregroundStyle(Theme.Colors.danger.gradient)
                .cornerRadius(2)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                AxisGridLine().foregroundStyle(Theme.Colors.hairline)
                AxisValueLabel().foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .accessibilityLabel("Pedidos por minuto")
        .accessibilityValue("\(minutes.last?.requests ?? 0) en el último minuto, \(minutes.last?.serverErrors ?? 0) con error 5xx")
    }
}

private struct StatusBar: View {
    let statuses: TrafficSummary.StatusCounts

    private var segments: [(label: String, count: Int, color: Color)] {
        [("2xx", statuses.success, Theme.Colors.ok), ("3xx", statuses.redirect, Theme.Colors.accent),
         ("4xx", statuses.clientError, Theme.Colors.warn), ("5xx", statuses.serverError, Theme.Colors.danger)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(segments.filter { $0.count > 0 }, id: \.label) { segment in
                        segment.color
                            .frame(width: max(2, geometry.size.width * Double(segment.count) / Double(max(statuses.total, 1)) - 2))
                    }
                }
                .clipShape(Capsule())
                .animation(Theme.Motion.state, value: statuses)
            }
            .frame(height: Theme.Metrics.barHeight)
            HStack(spacing: 16) {
                ForEach(segments, id: \.label) { segment in
                    HStack(spacing: 6) {
                        Circle().fill(segment.color).frame(width: 6, height: 6)
                        Text(segment.label).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                        Text(percent(segment.count)).font(Theme.Fonts.metricSmall).foregroundStyle(Theme.Colors.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func percent(_ count: Int) -> String {
        Format.percent(statuses.total == 0 ? nil : Double(count * 100) / Double(statuses.total))
    }
}

private struct RankingList: View {
    let title: String
    let items: [TrafficSummary.Ranked]
    var monospaced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).overlineStyle()
            if items.isEmpty {
                Text("Sin datos").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textTertiary)
            }
            ForEach(items, id: \.value) { item in
                HStack(spacing: 10) {
                    Text(item.value)
                        .font(monospaced ? Theme.Fonts.mono : Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    Text(item.count, format: .number)
                        .font(Theme.Fonts.metricSmall)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Con tráfico") {
    TrafficSection(server: PreviewData.server, traffic: TrafficSummary(
        access: .available,
        minutes: (0..<30).map { .init(date: .now - Double(29 - $0) * 60, requests: 300 + $0 * 7, serverErrors: $0 > 26 ? 9 : 1) },
        statuses: .init(success: 8_400, redirect: 600, clientError: 700, serverError: 120),
        topPaths: [.init(value: "/api/orders", count: 4_100), .init(value: "/health", count: 1_200)],
        topClients: [.init(value: "203.0.113.10", count: 2_200), .init(value: "198.51.100.7", count: 1_100)],
        bytesServed: 142_000_000))
        .environment(\.locale, Format.locale)
        .padding(24)
        .frame(width: 760)
        .background(AmbientBackground(mood: .calm))
}

#Preview("Sin permiso") {
    TrafficSection(server: PreviewData.server, traffic: .denied)
        .padding(24)
        .frame(width: 760)
        .background(AmbientBackground(mood: .calm))
}
