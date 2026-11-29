import SwiftUI
import OjitoCore

struct AgentAnswerView: View {
    let report: AgentReport
    let focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            if let focus {
                Text(focus)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(2)
            }
            switch report.answer {
            case .findings(let findings):
                ForEach(Array(findings.enumerated()), id: \.offset) { index, finding in
                    AgentFindingRow(finding: finding)
                        .staggeredAppearance(index: index)
                }
            case .text(let text):
                Text(text)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !report.steps.isEmpty {
                AgentStepsView(steps: report.steps)
            }
            Text("Lo generó Claude con tu suscripción. Revisalo antes de actuar.")
                .font(Theme.Fonts.small)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
    }
}

struct AgentStepsView: View {
    let steps: [OperatorStep]

    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                ForEach(steps) { step in
                    AgentStepRow(step: step)
                }
            }
            .padding(.top, Theme.Spacing.tight)
        } label: {
            Label(steps.count == 1 ? "1 pedido ejecutado" : "\(steps.count) pedidos ejecutados", systemImage: "terminal")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

struct AgentStepRow: View {
    let step: OperatorStep

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            HStack(spacing: Theme.Spacing.tight) {
                Image(systemName: step.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(step.failed ? Theme.Colors.warn : Theme.Colors.ok)
                    .accessibilityHidden(true)
                Text(step.request.detail)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                if step.autoApproved {
                    Spacer(minLength: Theme.Spacing.tight)
                    Label("Sin preguntar", systemImage: "hand.raised.slash")
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.warnText)
                        .fixedSize()
                        .help("Corrió sin tu aprobación porque está activo «Ejecutar comandos sin preguntar»")
                }
            }
            if !step.output.isEmpty {
                Text(step.output)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textMuted)
                    .lineLimit(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.tight)
                    .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}

struct AgentFindingRow: View {
    let finding: AgentFinding

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.inner) {
            RiskBadge(risk: finding.risk)
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline + 2) {
                Text(finding.finding)
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !finding.evidence.isEmpty {
                    Text(finding.evidence)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !finding.action.isEmpty {
                    Label {
                        Text(finding.action)
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "wrench.and.screwdriver")
                            .foregroundStyle(Theme.Colors.accent)
                    }
                    .labelStyle(.titleAndIcon)
                    .padding(.top, 2)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Spacing.inner)
        .background(finding.risk.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(finding.risk.color.opacity(0.18), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RiskBadge: View {
    let risk: AgentRisk

    var body: some View {
        Text(risk.label)
            .font(Theme.Fonts.badge)
            .foregroundStyle(risk.textColor)
            .padding(.horizontal, Theme.Spacing.tight)
            .padding(.vertical, 3)
            .background(risk.color.opacity(Theme.badgeFillOpacity), in: Capsule())
            .fixedSize()
    }
}

extension AgentRisk {
    var label: String {
        switch self {
        case .low: "Riesgo bajo"
        case .medium: "Riesgo medio"
        case .high: "Riesgo alto"
        }
    }

    var color: Color {
        switch self {
        case .low: Theme.Colors.ok
        case .medium: Theme.Colors.warn
        case .high: Theme.Colors.danger
        }
    }

    var textColor: Color {
        switch self {
        case .low: Theme.Colors.ok
        case .medium: Theme.Colors.warnText
        case .high: Theme.Colors.dangerText
        }
    }
}
