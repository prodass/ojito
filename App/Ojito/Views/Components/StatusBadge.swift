import SwiftUI
import OjitoCore

struct StatusBadge: View {
    let status: ServerStatus

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = Theme.statusColor(status)
        HStack(spacing: 5) {
            Image(systemName: Theme.statusSymbol(status))
                .imageScale(.small)
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            Text(Theme.statusLabel(status))
                .contentTransition(reduceMotion ? .opacity : .interpolate)
        }
        .font(Theme.Fonts.badge)
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(Theme.badgeFillOpacity), in: Capsule())
        .animation(Theme.Motion.state, value: status.severity)
        .accessibilityElement(children: .ignore)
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
    .background(Theme.Colors.canvas)
}
