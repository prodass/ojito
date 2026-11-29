import SwiftUI
import OjitoCore

struct StatusDot: View {
    let status: ServerStatus
    var size: CGFloat = 10
    var showsHalo = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        let color = Theme.statusColor(status)
        Image(systemName: "circle.fill")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.pulse, isActive: status.isDown && isVisible && !reduceMotion)
            .background {
                if showsHalo {
                    Circle()
                        .fill(color.opacity(Theme.badgeFillOpacity))
                        .padding(-Theme.Metrics.haloWidth)
                }
            }
            .animation(Theme.Motion.state, value: status.severity)
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: 24) {
        StatusDot(status: .online)
        StatusDot(status: .attention([]))
        StatusDot(status: .down(since: .now))
        StatusDot(status: .unknown)
        StatusDot(status: .online, size: 7, showsHalo: false)
    }
    .padding(40)
    .background(Theme.Colors.bgCard)
}
