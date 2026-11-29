import SwiftUI
import OjitoCore

struct AgentCard: View {
    let server: ServerConfig

    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(MonitorStore.self) private var store
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let agent {
            let run = agent.run(for: server.id)
            DetailCard(title: "Agente") {
                accessory(agent: agent, run: run)
            } content: {
                content(agent: agent, run: run)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(reduceMotion ? nil : Theme.Motion.layout, value: run)
        }
    }

    @ViewBuilder
    private func accessory(agent: AgentStore, run: AgentStore.Run?) -> some View {
        HStack(spacing: Theme.Spacing.tight) {
            if run?.isActive == true {
                Button("Cancelar", systemImage: "xmark") { agent.cancel(server.id) }
                    .buttonStyle(RowActionButtonStyle())
            } else if agent.isEnabled(server.id) {
                if run != nil {
                    Button("Cerrar", systemImage: "xmark") { agent.dismiss(server.id) }
                        .buttonStyle(RowActionButtonStyle())
                }
                Button(run == nil ? "Analizar" : "Analizar de nuevo", systemImage: "sparkles") { analyze(agent) }
                    .buttonStyle(RowActionButtonStyle())
            } else {
                Button("Habilitar en Ajustes", systemImage: "gearshape") { analyze(agent) }
                    .buttonStyle(RowActionButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func content(agent: AgentStore, run: AgentStore.Run?) -> some View {
        switch run {
        case nil:
            AgentIdleLine(isEnabled: agent.isEnabled(server.id))
                .transition(.opacity)
        case let .preparing(focus)?, let .running(focus)?:
            AgentWorkingLine(focus: focus)
                .transition(.opacity)
        case let .finished(answer, focus)?:
            AgentAnswerView(answer: answer, focus: focus)
                .transition(.opacity)
        case let .failed(message, _)?:
            AgentFailureLine(message: message)
                .transition(.opacity)
        }
    }

    private func analyze(_ agent: AgentStore) {
        agent.request(server, focus: nil, monitor: store) { openSettings() }
    }
}

struct AskAgentButton: View {
    let server: ServerConfig
    let focus: String

    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(MonitorStore.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if let agent {
            Button("Preguntar al agente", systemImage: "sparkles") {
                agent.request(server, focus: focus, monitor: store) { openSettings() }
            }
            .buttonStyle(RowActionButtonStyle())
            .disabled(agent.run(for: server.id)?.isActive == true)
            .help(agent.isEnabled(server.id) ? "Le pregunta a Claude por este problema" : "Habilitá el agente para este servidor en Ajustes")
        }
    }
}

private struct AgentIdleLine: View {
    let isEnabled: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.tight) {
            Image(systemName: isEnabled ? "sparkles" : "lock")
                .foregroundStyle(isEnabled ? Theme.Colors.accent : Theme.Colors.textTertiary)
                .accessibilityHidden(true)
            Text(isEnabled
                 ? "Pedile a Claude un diagnóstico de este servidor con los datos que ves acá."
                 : "El agente está apagado para este servidor. Activalo en Ajustes › Agente.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: Theme.Spacing.rowHeight)
    }
}

private struct AgentWorkingLine: View {
    let focus: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Spacing.tight) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.Colors.accent)
                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Analizando…")
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.textPrimary)
                if let focus {
                    Text(focus)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(minHeight: Theme.Spacing.rowHeight)
        .accessibilityElement(children: .combine)
    }
}

private struct AgentFailureLine: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.tight) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.Colors.warn)
                .accessibilityHidden(true)
            Text(message)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.warnText)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: Theme.Spacing.rowHeight)
    }
}
