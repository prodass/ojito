import SwiftUI
import OjitoCore

struct AgentChatPanel: View {
    let server: ServerConfig
    let sessions: TerminalSessions

    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(MonitorStore.self) private var store
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""
    @State private var includesTerminal = false

    var body: some View {
        if let agent {
            Group {
                if agent.isEnabled(server.id) {
                    chat(agent)
                } else {
                    AgentChatLocked {
                        agent.showsAgentSettings = true
                        openSettings()
                    }
                }
            }
            .sheet(item: disclosure(agent)) { disclosure in
                AgentDisclosureSheet(disclosure: disclosure)
            }
        }
    }

    private func chat(_ agent: AgentStore) -> some View {
        let conversation = agent.conversation(for: server.id)
        let entries = conversation?.entries ?? []
        let isBusy = conversation?.isRunning == true || agent.isPreparingChat(server.id)
        return VStack(alignment: .leading, spacing: Theme.Spacing.inner) {
            HStack(spacing: Theme.Spacing.tight) {
                Text("Conversación")
                    .overlineStyle()
                Spacer(minLength: Theme.Spacing.tight)
                if !entries.isEmpty {
                    Button("Nueva conversación", systemImage: "square.and.pencil") { agent.endConversation(server.id) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .disabled(isBusy)
                        .help("Empezar una conversación nueva")
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.group) {
                    if entries.isEmpty {
                        AgentChatIntro()
                    }
                    ForEach(entries) { entry in
                        AgentChatEntry(entry: entry, commands: conversation?.commands ?? [:], terminal: terminal,
                                       isDemo: store.isDemo) { command, key in
                            agent.runCommand(command, key: key, server: server, monitor: store)
                        }
                        .transition(.opacity)
                    }
                    if !entries.isEmpty {
                        Text("Lo generó Claude con tu suscripción. Revisalo antes de actuar.")
                            .font(Theme.Fonts.small)
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(reduceMotion ? nil : Theme.Motion.layout, value: conversation)
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            AgentChatComposer(draft: $draft, includesTerminal: $includesTerminal, isBusy: isBusy,
                              terminalUnavailable: terminalUnavailableReason, send: { send(agent) }, cancel: { agent.cancelChat(server.id) })
        }
    }

    private var terminal: TerminalConnection? {
        sessions.connection(for: server.id)
    }

    private var terminalUnavailableReason: String? {
        if !sessions.isAvailable { return "En demo no hay terminal: la pregunta va sin su salida." }
        if terminal == nil { return "La terminal no está abierta." }
        return nil
    }

    private func send(_ agent: AgentStore) {
        let scrollback = includesTerminal && terminalUnavailableReason == nil ? terminal?.recentOutput : nil
        agent.send(draft, server: server, scrollback: scrollback, monitor: store) { openSettings() }
        draft = ""
    }

    private func disclosure(_ agent: AgentStore) -> Binding<AgentStore.Disclosure?> {
        Binding(
            get: {
                guard let pending = agent.pendingDisclosure, pending.server.id == server.id, case .chat = pending.purpose else { return nil }
                return pending
            },
            set: { if $0 == nil { agent.declineDisclosure() } }
        )
    }
}

extension AgentChatPanel: @MainActor Equatable {
    static func == (lhs: AgentChatPanel, rhs: AgentChatPanel) -> Bool {
        lhs.server == rhs.server && lhs.sessions === rhs.sessions
    }
}

private struct AgentChatIntro: View {
    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.tight) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            Text("Preguntale a Claude por este servidor. Ve las métricas, alertas y eventos que ve Ojito; la salida de la terminal solo si la incluís. Si propone comandos, los insertás sin Enter o los ejecutás con tu aprobación.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AgentChatLocked: View {
    let enable: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.inner) {
            HStack(alignment: .top, spacing: Theme.Spacing.tight) {
                Image(systemName: "lock")
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .accessibilityHidden(true)
                Text("El agente está apagado para este servidor. Activalo en Ajustes › Agente.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Habilitar en Ajustes", systemImage: "gearshape", action: enable)
                .buttonStyle(RowActionButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AgentChatEntry: View {
    let entry: AgentStore.Conversation.Entry
    let commands: [AgentStore.CommandKey: AgentStore.CommandRun]
    let terminal: TerminalConnection?
    let isDemo: Bool
    let execute: (String, AgentStore.CommandKey) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            VStack(alignment: .trailing, spacing: Theme.Spacing.hairline) {
                Text(entry.question)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Spacing.inner)
                    .padding(.vertical, Theme.Spacing.tight)
                    .background(Theme.Colors.accent.opacity(Theme.badgeFillOpacity), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                if entry.includesTerminal {
                    Label("Con la salida de la terminal", systemImage: "terminal")
                        .font(Theme.Fonts.small)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, Theme.Spacing.column)
            answer
        }
    }

    @ViewBuilder
    private var answer: some View {
        switch entry.phase {
        case .running:
            AgentWorkingLine(mode: .analyst, focus: nil)
        case .failed(let message):
            AgentFailureLine(message: message)
        case .answered(.text(let text)):
            Text(text)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .answered(.findings(let findings)):
            ForEach(Array(findings.enumerated()), id: \.offset) { index, finding in
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                    AgentFindingRow(finding: finding)
                    if let command = finding.command {
                        let key = AgentStore.CommandKey(entry: entry.id, finding: index)
                        AgentCommandCard(command: command, run: commands[key], terminal: terminal, isDemo: isDemo) {
                            execute(command, key)
                        }
                    }
                }
                .staggeredAppearance(index: index)
            }
        }
    }
}

private struct AgentChatComposer: View {
    @Binding var draft: String
    @Binding var includesTerminal: Bool
    let isBusy: Bool
    let terminalUnavailable: String?
    let send: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            Toggle(isOn: $includesTerminal) {
                Text("Incluir la salida reciente de la terminal")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(terminalUnavailable != nil)
            .help(terminalUnavailable ?? "Suma las últimas \(TerminalTranscript.lineLimit) líneas, filtradas. Antes de enviarlas te muestro el texto.")
            HStack(alignment: .bottom, spacing: Theme.Spacing.tight) {
                TextField("Preguntá por este servidor…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.body)
                    .lineLimit(1...4)
                    .onSubmit(submit)
                Group {
                    if isBusy {
                        Button("Cancelar", systemImage: "stop.circle.fill", action: cancel)
                            .help("Cancelar la respuesta")
                    } else {
                        Button("Enviar", systemImage: "arrow.up.circle.fill", action: submit)
                            .disabled(isEmpty)
                            .help("Enviar la pregunta a Claude")
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
                .foregroundStyle(Theme.Colors.accent)
                .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, Theme.Spacing.inner)
            .padding(.vertical, Theme.Spacing.tight)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.Colors.hairline, lineWidth: 1)
            }
        }
    }

    private var isEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        guard !isBusy, !isEmpty else { return }
        send()
    }
}
