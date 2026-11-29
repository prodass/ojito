import SwiftUI
import OjitoCore

struct StatusBadge: View {
    let status: ServerStatus

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = Theme.statusColor(status)
        Text(Theme.statusLabel(status))
            .font(Theme.Fonts.badge)
            .foregroundStyle(color)
            .contentTransition(reduceMotion ? .opacity : .interpolate)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(Theme.badgeFillOpacity), in: RoundedRectangle(cornerRadius: Theme.Metrics.badgeRadius))
            .animation(Theme.Motion.state, value: status.severity)
            .accessibilityLabel("Estado: \(Theme.statusLabel(status))")
    }
}

#Preview {
    HStack(spacing: 12) {
        StatusBadge(status: .online)
        StatusBadge(status: .attention([]))
        StatusBadge(status: .down(since: .now))
        StatusBadge(status: .unknown)
    }
    .padding(40)
    .background(Theme.Colors.bgCard)
}
