import SwiftUI

struct LiveIndicator: View {
    enum Style {
        case elapsed
        case cadence
    }

    let lastUpdate: Date?
    let interval: Duration
    var style: Style = .elapsed

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let isStale = lastUpdate.map { context.date.timeIntervalSince($0) > interval.timeInterval * 3 } ?? true
            HStack(spacing: 7) {
                Image(systemName: "circle.fill")
                    .resizable()
                    .frame(width: 7, height: 7)
                    .foregroundStyle(isStale ? Theme.Colors.textTertiary : Theme.Colors.ok)
                    .shadow(color: isStale ? .clear : Theme.Colors.ok.opacity(0.8), radius: 4)
                    .symbolEffect(.breathe, isActive: !isStale && !reduceMotion)
                    .animation(Theme.Motion.state, value: isStale)
                    .accessibilityHidden(true)
                Text(text(now: context.date))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.Colors.surface, in: Capsule())
        }
    }

    private func text(now: Date) -> String {
        switch style {
        case .cadence:
            return "Actualizando cada \(Format.seconds(interval))"
        case .elapsed:
            guard let lastUpdate else { return "Conectando…" }
            return "En vivo · hace \(Format.elapsed(since: lastUpdate, now: now))"
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        LiveIndicator(lastUpdate: .now.addingTimeInterval(-2), interval: .seconds(10))
        LiveIndicator(lastUpdate: .now.addingTimeInterval(-60), interval: .seconds(10))
        LiveIndicator(lastUpdate: .now, interval: .seconds(2), style: .cadence)
        LiveIndicator(lastUpdate: nil, interval: .seconds(10))
    }
    .padding(24)
    .background(Theme.Colors.canvas)
}
