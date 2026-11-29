import SwiftUI
import OjitoCore

struct DetailHeader: View {
    let facts: DetailFacts
    let lastUpdate: Date?
    let interval: Duration
    let rings: Namespace.ID?
    let openSummary: () -> Void

    var body: some View {
        let status = facts.status
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Theme.Spacing.inner) {
                identity
                meta
                    .layoutPriority(-1)
                Spacer(minLength: 16)
                vitals
                freshness
            }
            HStack(alignment: .center, spacing: Theme.Spacing.inner) {
                VStack(alignment: .leading, spacing: 4) {
                    identity
                    meta
                }
                Spacer(minLength: 16)
                vitals
                freshness
            }
        }
        .padding(.horizontal, Theme.Spacing.card)
        .padding(.vertical, Theme.Spacing.group)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SurfaceBackground(tint: facts.problemCount > 0 ? Theme.statusColor(status) : nil)
                .heroSource(facts.server.id)
        }
        .animation(Theme.Motion.state, value: facts.problemCount)
    }

    private var identity: some View {
        HStack(spacing: Theme.Spacing.inner) {
            StatusDot(status: facts.status, size: 10)
            Text(facts.server.name)
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            ProblemChip(count: facts.problemCount, severity: facts.issues.first?.severity ?? .critical,
                        isAllClear: facts.snapshot != nil, action: openSummary)
        }
        .fixedSize()
    }

    private var meta: some View {
        Text(metaLine)
            .font(Theme.Fonts.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.Colors.textSecondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private var vitals: some View {
        if facts.snapshot != nil {
            HeaderRings(serverID: facts.server.id, rings: VitalRing.all(facts), namespace: rings)
                .fixedSize()
        }
    }

    private var freshness: some View {
        LiveIndicator(lastUpdate: lastUpdate, interval: interval)
            .fixedSize()
    }

    private var metaLine: String {
        guard let snapshot = facts.snapshot else { return facts.server.host }
        let parts = [
            snapshot.osName,
            facts.cores.map { $0 == 1 ? "1 núcleo" : "\($0) núcleos" },
            "\(Format.bytes(snapshot.memory.totalBytes)) RAM",
            "uptime \(Format.uptime(snapshot.uptime))",
        ]
        return parts.compactMap(\.self).joined(separator: " · ")
    }
}

private struct ProblemChip: View {
    let count: Int
    let severity: IssueSeverity
    let isAllClear: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if count > 0 {
                Button(action: action) {
                    HStack(spacing: 5) {
                        Image(systemName: severity.symbol)
                            .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? 0 : count)
                        Text(count == 1 ? "1 problema" : "\(count) problemas")
                            .contentTransition(.numericText(value: Double(count)))
                    }
                    .font(Theme.Fonts.badge)
                    .foregroundStyle(severity.textColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(severity.color.opacity(Theme.badgeFillOpacity), in: Capsule())
                    .overlay { Capsule().strokeBorder(severity.color.opacity(Theme.alertStrokeOpacity), lineWidth: 1) }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Ver los problemas en el Resumen (⌘1)")
                .transition(.scale.combined(with: .opacity))
            } else if isAllClear {
                Label("Todo en orden", systemImage: "checkmark.circle.fill")
                    .labelStyle(AllClearLabelStyle())
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.state, value: count)
    }
}

struct DetailToolbar: ToolbarContent {
    let server: ServerConfig
    let actions: any ServerActions
    let isRefreshing: Bool
    let refresh: () -> Void
    let isImmersive: Bool
    let toggleImmersive: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            RefreshButton(isRefreshing: isRefreshing, help: "Actualizar \(server.name) ahora", action: refresh)
        }

        ToolbarSpacer(.fixed, placement: .primaryAction)

        ToolbarItem(placement: .primaryAction) {
            TerminalToggleButton(isImmersive: isImmersive, toggle: toggleImmersive)
                .labelStyle(.titleAndIcon)
        }

        ToolbarSpacer(.fixed, placement: .primaryAction)

        ToolbarItem(placement: .primaryAction) {
            ConfirmedActionButton(
                title: "Reboot",
                systemImage: "power",
                confirmation: "¿Reiniciar \(server.name)?",
                confirmLabel: "Reboot",
                isDestructive: true,
                appearance: .toolbar
            ) {
                try await actions.reboot(server)
            }
            .help("Reiniciar el servidor")
        }
    }
}

extension DetailFacts {
    func level(_ value: Double?, threshold: Double) -> Color {
        guard let value else { return Theme.Colors.textTertiary }
        if value >= threshold { return Theme.Colors.danger }
        if value >= threshold - DetailFacts.warningMargin { return Theme.Colors.warn }
        return Theme.Colors.ok
    }

    func levelText(_ value: Double?, threshold: Double) -> Color {
        guard let value else { return Theme.Colors.textPrimary }
        if value >= threshold { return Theme.Colors.dangerText }
        if value >= threshold - DetailFacts.warningMargin { return Theme.Colors.warnText }
        return Theme.Colors.textPrimary
    }
}

private struct AllClearLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
                .foregroundStyle(Theme.Colors.ok)
            configuration.title
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .font(Theme.Fonts.caption)
    }
}
