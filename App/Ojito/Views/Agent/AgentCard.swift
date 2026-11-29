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
                Button(run == nil ? "Analizar" : "Analizar de nuevo", systemImage: "sparkles") { start(agent, mode: .analyst) }
                    .buttonStyle(RowActionButtonStyle())
                    .help("Diagnóstico con los datos que ve Ojito, sin tocar el servidor")
                Button("Investigar", systemImage: "terminal") { start(agent, mode: .operator) }
                    .buttonStyle(RowActionButtonStyle())
                    .help("El agente puede pedir logs y comandos; vos aprobás cada uno")
            } else {
                Button("Habilitar en Ajustes", systemImage: "gearshape") { start(agent, mode: .analyst) }
                    .buttonStyle(RowActionButtonStyle())
            }
        }
    }

    @ViewBuilder
    private func content(agent: AgentStore, run: AgentStore.Run?) -> some View {
        switch run?.phase {
        case nil:
            AgentIdleLine(isEnabled: agent.isEnabled(server.id))
                .transition(.opacity)
        case .preparing?, .running?:
            AgentWorkingLine(mode: run?.mode ?? .analyst, focus: run?.focus)
                .transition(.opacity)
        case .finished(let report)?:
            AgentAnswerView(report: report, focus: run?.focus)
                .transition(.opacity)
        case let .failed(message, steps)?:
            VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                AgentFailureLine(message: message)
                if !steps.isEmpty {
                    AgentStepsView(steps: steps)
                }
            }
            .transition(.opacity)
        }
    }

    private func start(_ agent: AgentStore, mode: AgentMode) {
        agent.request(server, mode: mode, focus: nil, monitor: store) { openSettings() }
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
                agent.request(server, mode: .analyst, focus: focus, monitor: store) { openSettings() }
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
                 ? "Pedile a Claude un diagnóstico con los datos que ves acá, o que investigue con logs y comandos que vos aprobás."
                 : "El agente está apagado para este servidor. Activalo en Ajustes › Agente.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: Theme.Spacing.rowHeight)
    }
}

struct AgentWorkingLine: View {
    let mode: AgentMode
    let focus: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Spacing.tight) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.Colors.accent)
                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(mode == .operator ? "Investigando…" : "Analizando…")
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

struct AgentFailureLine: View {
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
