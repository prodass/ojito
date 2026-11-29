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

struct VerdictFacts: View {
    let facts: DetailFacts

    @Environment(MonitorStore.self) private var store

    var body: some View {
        let lastUpdate = store.live(facts.server.id).lastUpdate
        let items = Self.items(snapshot: facts.snapshot, isDown: facts.isDown)
        if !items.isEmpty || lastUpdate != nil {
            HStack(spacing: Theme.Spacing.tight) {
                if !items.isEmpty {
                    Text(items.joined(separator: " · "))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let lastUpdate {
                    if !items.isEmpty {
                        Text("·")
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                    LiveDuration(since: lastUpdate, tint: Theme.Colors.textTertiary, prefix: "actualizado hace", showsIcon: false)
                }
            }
            .font(Theme.Fonts.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.leading, VerdictMetrics.factsIndent)
        }
    }

    static func items(snapshot: MetricsSnapshot?, isDown: Bool) -> [String] {
        guard let snapshot else { return [] }
        var items: [String] = []
        if !isDown, snapshot.uptime > 0 { items.append(uptimeText(snapshot.uptime)) }
        if let os = snapshot.osName { items.append(os) }
        if let cores = snapshot.cpuCores { items.append(cores == 1 ? "1 núcleo" : "\(cores) núcleos") }
        if snapshot.memory.totalBytes > 0 { items.append("\(Format.bytes(snapshot.memory.totalBytes)) de RAM") }
        return items
    }

    static func uptimeText(_ seconds: TimeInterval) -> String {
        let days = Int(seconds / 86_400)
        if days >= 1 { return days == 1 ? "Encendido hace 1 día" : "Encendido hace \(days) días" }
        let hours = Int(seconds / 3_600)
        if hours >= 1 { return hours == 1 ? "Encendido hace 1 hora" : "Encendido hace \(hours) horas" }
        return "Encendido hace \(max(1, Int(seconds / 60))) min"
    }
}

extension DetailFacts {
    var worstSeverity: IssueSeverity? {
        guard problemCount > 0 else { return nil }
        return isDown || status.connectionRejection != nil ? .critical : issues.first?.severity ?? .warning
    }
}

enum VerdictMetrics {
    static let factsIndent: CGFloat = 26
}
