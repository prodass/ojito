import SwiftUI
import OjitoCore

struct EventList: View {
    let events: [ServerEvent]
    var limit: Int?
    var showsDetail = false

    var body: some View {
        let ordered = Array(events.sorted { ($0.start, $0.id) > ($1.start, $1.id) }.prefix(limit ?? .max))
        if ordered.isEmpty {
            Text("Sin eventos desde que abriste Ojito.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, event in
                    EventRow(event: event, showsDetail: showsDetail)
                    if index < ordered.count - 1 {
                        Rectangle()
                            .fill(Theme.Colors.hairline)
                            .frame(height: 1)
                    }
                }
            }
        }
    }
}

private struct EventRow: View {
    let event: ServerEvent
    let showsDetail: Bool

    var body: some View {
        HStack(alignment: showsDetail ? .firstTextBaseline : .center, spacing: Theme.Spacing.inner) {
            Text(event.start, format: DetailTime.clock)
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: EventMetrics.clock, alignment: .leading)
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                if showsDetail {
                    Text(event.detail)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            status
        }
        .padding(.vertical, showsDetail ? Theme.Spacing.inner : Theme.Spacing.tight)
        .frame(minHeight: Theme.Spacing.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private var dotColor: Color {
        if event.isOpen { return Theme.Colors.danger }
        return Theme.Colors.textTertiary
    }

    @ViewBuilder
    private var status: some View {
        if event.isOpen {
            HStack(spacing: Theme.Spacing.tight) {
                LiveDuration(since: event.start, showsIcon: false)
                Text("Abierta")
                    .font(Theme.Fonts.badge)
                    .foregroundStyle(Theme.Colors.dangerText)
                    .padding(.horizontal, Theme.Spacing.tight)
                    .padding(.vertical, 2)
                    .background(Theme.Colors.danger.opacity(Theme.badgeFillOpacity), in: Capsule())
            }
        } else if let end = event.end {
            Text("cerrada · duró \(DetailTime.duration(from: event.start, to: end))")
                .font(Theme.Fonts.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textTertiary)
        } else {
            Text(EventKindLabel.text(event.kind))
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
    }
}

enum EventKindLabel {
    static func text(_ kind: ServerEvent.Kind) -> String {
        switch kind {
        case .alert: "alerta"
        case .restart: "reinicio"
        case .outage: "corte"
        }
    }
}

extension ServerEvent {
    var title: String {
        switch kind {
        case .alert(let reason): reason.summary
        case .outage: "Sin respuesta"
        case .restart(let container, let count): count == 1 ? "\(container) se reinició" : "\(container) se reinició \(count) veces"
        }
    }

    var detail: String {
        switch kind {
        case .alert(let reason): reason.eventDetail
        case .outage: "No respondió a varios polls seguidos"
        case .restart: "Docker lo volvió a arrancar"
        }
    }
}

private extension AttentionReason {
    var eventDetail: String {
        switch self {
        case .cpuHigh: "CPU sostenida sobre el umbral"
        case .memoryHigh: "RAM sobre el umbral"
        case .diskHigh: "Disco sobre el umbral"
        case .serviceFailed: "systemd lo marcó como failed"
        case .containerUnhealthy, .containerRestartLoop: "El contenedor no se mantiene corriendo"
        case .containerHealthCheckFailed: "Falla su chequeo de salud"
        case .serverErrorsHigh: "Respuestas 5xx de nginx en los últimos 5 min"
        case .recorderModified: summary
        case .connectionRejected: "El servidor rechazó la conexión"
        }
    }
}

enum EventMetrics {
    static let clock: CGFloat = 44
}
