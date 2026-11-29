import SwiftUI
import OjitoCore

struct VerdictHeadline: View {
    let facts: DetailFacts

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.tight) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(color)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            headline
                .font(Theme.Fonts.headline)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .animation(Theme.Motion.state, value: symbol)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var headline: some View {
        if case let .down(since) = facts.status {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text("Sin conexión desde hace \(DetailTime.duration(from: since, to: context.date))")
                    .monospacedDigit()
            }
        } else if facts.problemCount > 0 {
            Text(facts.problemCount == 1 ? "Necesita atención: 1 cosa" : "Necesita atención: \(facts.problemCount) cosas")
        } else if facts.snapshot == nil {
            Text("Esperando los primeros datos")
        } else {
            Text("Todo en orden")
        }
    }

    private var isWaiting: Bool { facts.problemCount == 0 && facts.snapshot == nil }

    private var symbol: String {
        if facts.isDown { return "bolt.horizontal.circle.fill" }
        if facts.problemCount > 0 { return "exclamationmark.triangle.fill" }
        return isWaiting ? "circle.dotted" : "checkmark.circle.fill"
    }

    private var color: Color {
        if let severity = facts.worstSeverity { return severity.color }
        return isWaiting ? Theme.Colors.textTertiary : Theme.Colors.ok
    }

    private var textColor: Color {
        if let severity = facts.worstSeverity { return severity.textColor }
        return isWaiting ? Theme.Colors.textSecondary : Theme.Colors.textPrimary
    }
}

extension DetailFacts {
    var worstSeverity: IssueSeverity? {
        guard problemCount > 0 else { return nil }
        return isDown || status.connectionRejection != nil ? .critical : issues.first?.severity ?? .warning
    }
}
