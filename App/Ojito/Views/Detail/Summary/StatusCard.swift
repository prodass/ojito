import SwiftUI
import OjitoCore

struct StatusCard: View {
    let facts: DetailFacts
    let open: (DetailTab) -> Void

    @Environment(MonitorStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inspectedContainer: String?
    @State private var serviceLogs: ServiceInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                VerdictHeadline(facts: facts)
                VerdictFacts(facts: facts)
            }
            if facts.problemCount > 0 {
                problems
                    .transition(.opacity)
            }
        }
        .padding(Theme.Spacing.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(tint: facts.worstSeverity?.color)
        .animation(reduceMotion ? nil : Theme.Motion.layout, value: facts.problemCount == 0)
        .animation(Theme.Motion.state, value: facts.worstSeverity)
        .sheet(item: Binding(get: { inspectedContainer.map(InspectedID.init) }, set: { inspectedContainer = $0?.id })) { item in
            ContainerInsightsSheet(server: facts.server, containerID: item.id, logs: store.logs)
        }
        .sheet(item: $serviceLogs) { service in
            ServiceLogsSheet(service: service, server: facts.server, logs: store.logs)
        }
    }

    private var problems: some View {
        let impacts = Self.impacts(of: facts.status)
        return VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            if let rejection = facts.status.connectionRejection {
                RejectionBlock(server: facts.server, rejection: rejection)
                AskAgentRow(server: facts.server, focus: "La conexión SSH a este servidor fue rechazada. ¿Qué puede estar pasando y qué hago?")
            }
            if case let .down(since) = facts.status {
                DownBlock(server: facts.server, since: since)
                AskAgentRow(server: facts.server, focus: "Este servidor no responde. ¿Qué puede estar pasando y qué hago?")
            }
            ForEach(facts.issues) { issue in
                IssueRow(issue: issue, impact: impacts[issue.id], actions: actions(for: issue))
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.layout, value: facts.issues.map(\.id))
    }

    @ViewBuilder
    private func actions(for issue: DetailIssue) -> some View {
        AskAgentButton(server: facts.server, focus: Self.question(for: issue))
        switch issue.subject {
        case let .container(name):
            if let container = facts.snapshot?.containers?.first(where: { $0.name == name }) {
                Button("Ver logs", systemImage: "text.alignleft") { inspectedContainer = container.id }
                    .buttonStyle(RowActionButtonStyle())
            }
            ConfirmedActionButton(
                title: "Reiniciar", systemImage: "arrow.clockwise",
                confirmation: "¿Reiniciar \(name) en \(facts.server.name)?", confirmLabel: "Reiniciar"
            ) {
                try await store.actions.restartContainer(name, on: facts.server)
            }
        case let .service(name):
            Button("Ver logs", systemImage: "text.alignleft") { serviceLogs = ServiceInfo(name: name, state: .failed) }
                .buttonStyle(RowActionButtonStyle())
            ConfirmedActionButton(
                title: "Reiniciar", systemImage: "arrow.clockwise",
                confirmation: "¿Reiniciar \(name) en \(facts.server.name)?", confirmLabel: "Reiniciar"
            ) {
                try await store.actions.restartService(name, on: facts.server)
            }
        case .tab:
            Button {
                open(issue.tab)
            } label: {
                Label("Ir a \(issue.tab.title)", systemImage: "arrow.right")
            }
            .buttonStyle(RowActionButtonStyle())
        }
    }
}

extension StatusCard {
    static func question(for issue: DetailIssue) -> String {
        let detail = issue.detail.map { " (\($0))" } ?? ""
        return "¿Qué pasa con «\(issue.title)»\(detail) y qué hago?"
    }

    static func impacts(of status: ServerStatus) -> [String: String] {
        guard case let .attention(reasons) = status else { return [:] }
        return reasons.reduce(into: [:]) { result, reason in
            let key = DetailFacts.key(for: reason)
            if result[key] == nil { result[key] = impact(of: reason) }
        }
    }

    static func impact(of reason: AttentionReason) -> String? {
        switch reason {
        case .cpuHigh: "El procesador está saturado: el sitio o las aplicaciones pueden responder lento."
        case .memoryHigh: "Queda poca memoria libre: el sistema puede cerrar procesos para liberar espacio."
        case .diskHigh: "El disco está casi lleno: si se llena, las aplicaciones dejan de poder guardar datos."
        case .serviceFailed: "Un servicio del sistema se detuvo: lo que dependa de él no está funcionando."
        case .containerUnhealthy: "Una aplicación no está corriendo: quienes la usan pueden ver errores."
        case .containerRestartLoop: "Una aplicación se reinicia una y otra vez sin quedar estable."
        case .containerHealthCheckFailed: "Una aplicación no pasa su control de salud: puede estar respondiendo mal."
        case .serverErrorsHigh: "Muchos pedidos al sitio terminan en error del servidor."
        case .connectionRejected: nil
        }
    }
}

private struct AskAgentRow: View {
    let server: ServerConfig
    let focus: String

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            AskAgentButton(server: server, focus: focus)
        }
        .padding(.bottom, 4)
    }
}

private struct InspectedID: Identifiable {
    let id: String
}

private struct IssueRow<Actions: View>: View {
    let issue: DetailIssue
    let impact: String?
    let actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.inner) {
            Image(systemName: issue.severity.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(issue.severity.color)
                .frame(width: 20)
                .accessibilityLabel(issue.severity.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let impact {
                    Text(impact)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textMuted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let detail = issue.detail {
                    Text(detail)
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LiveDuration(since: issue.since, tint: issue.severity.textColor)
            HStack(spacing: Theme.Spacing.tight) {
                actions
            }
            .fixedSize()
        }
        .padding(.horizontal, Theme.Spacing.inner)
        .padding(.vertical, Theme.Spacing.inner)
        .background(issue.severity.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(issue.severity.color.opacity(0.18), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

struct LiveDuration: View {
    let since: Date
    var tint = Theme.Colors.textSecondary
    var prefix = "hace"
    var isPrecise = true
    var showsIcon = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: Theme.Spacing.hairline) {
                if showsIcon {
                    Image(systemName: "clock")
                        .imageScale(.small)
                }
                Text("\(prefix) \(DetailTime.duration(from: since, to: context.date, isPrecise: isPrecise))")
                    .monospacedDigit()
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(tint)
            .fixedSize()
        }
    }
}

enum DetailTime {
    static func duration(from start: Date, to end: Date, isPrecise: Bool = true) -> String {
        let minutes = max(0, Int(end.timeIntervalSince(start) / 60))
        if minutes < 1 { return "menos de 1 min" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if !isPrecise, hours < 24 { return "\(Int((Double(minutes) / 60).rounded())) h" }
        if hours < 24 { return minutes % 60 == 0 ? "\(hours) h" : "\(hours) h \(minutes % 60) min" }
        return "\(hours / 24) d"
    }

    static let clock = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
}
