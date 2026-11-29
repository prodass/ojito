import SwiftUI

struct StaleDimming<Content: View>: View {
    let freshness: SectionFreshness?
    var captionAlignment: Alignment = .topTrailing
    @ViewBuilder let content: Content

    private static var dimmedOpacity: Double { 0.4 }

    var body: some View {
        TimelineView(StalenessSchedule(freshness: freshness)) { context in
            let isStale = freshness?.isStale(at: context.date) ?? false
            content
                .opacity(isStale ? Self.dimmedOpacity : 1)
                .overlay(alignment: captionAlignment) {
                    if isStale, let freshness {
                        StaleCaption(receivedAt: freshness.receivedAt, now: context.date)
                            .transition(.opacity)
                    }
                }
                .animation(Theme.Motion.state, value: isStale)
        }
    }
}

private struct StaleCaption: View {
    let receivedAt: Date
    let now: Date

    var body: some View {
        let text = "hace \(Format.elapsed(since: receivedAt, now: now))"
        Label(text, systemImage: "clock.badge.exclamationmark")
            .font(Theme.Fonts.small)
            .monospacedDigit()
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.Colors.surface, in: Capsule())
            .contentTransition(.numericText())
            .accessibilityLabel("Dato de \(text)")
    }
}

private struct StalenessSchedule: TimelineSchedule {
    let freshness: SectionFreshness?

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        guard let freshness, let staleAt = freshness.staleAt else {
            return AnyIterator([startDate].makeIterator())
        }
        let first = max(startDate, staleAt)
        var pending = first > startDate ? [startDate, first] : [first]
        var last = first
        return AnyIterator {
            if !pending.isEmpty { return pending.removeFirst() }
            let step: TimeInterval = mode == .lowFrequency || freshness.age(at: last) >= 60 ? 60 : 1
            last += step
            return last
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        StaleDimming(freshness: SectionFreshness(receivedAt: .now, cadence: .seconds(5))) {
            Text("Dato vivo")
        }
        StaleDimming(freshness: SectionFreshness(receivedAt: .now.addingTimeInterval(-40), cadence: .seconds(5))) {
            Text("Dato vencido")
                .frame(width: 220, height: 60)
        }
    }
    .padding(24)
    .background(Theme.Colors.canvas)
}
