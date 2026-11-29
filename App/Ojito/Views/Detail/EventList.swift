import SwiftUI

struct EventList: View {
    let events: [PrototypeEvent]
    var limit: Int?
    var showsDetail = false

    var body: some View {
        let ordered = Array(events.sorted { $0.start > $1.start }.prefix(limit ?? .max))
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
    let event: PrototypeEvent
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
                Text("hace \(DetailTime.duration(from: event.start, to: .now))")
                    .font(Theme.Fonts.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textSecondary)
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
    static func text(_ kind: PrototypeEvent.Kind) -> String {
        switch kind {
        case .alert: "alerta"
        case .restart: "reinicio"
        case .outage: "corte"
        }
    }
}

enum EventMetrics {
    static let clock: CGFloat = 44
}
