import SwiftUI

struct LiveIndicator: View {
    enum Style {
        case elapsed
        case cadence
    }

    let lastUpdate: Date?
    let interval: Duration
    var style: Style = .elapsed

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let isStale = lastUpdate.map { context.date.timeIntervalSince($0) > interval.timeInterval * 3 } ?? true
            HStack(spacing: 6) {
                Circle()
                    .fill(isStale ? Theme.Colors.textTertiary : Theme.Colors.ok)
                    .frame(width: 8, height: 8)
                    .animation(Theme.Motion.state, value: isStale)
                    .accessibilityHidden(true)
                Text(text(now: context.date))
                    .monospacedDigit()
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private func text(now: Date) -> String {
        switch style {
        case .cadence:
            return "Actualizando cada \(Format.seconds(interval))"
        case .elapsed:
            guard let lastUpdate else { return "Conectando…" }
            return "En vivo · actualizado hace \(Format.elapsed(since: lastUpdate, now: now))"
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
    .background(Theme.Colors.bgWindow)
}
