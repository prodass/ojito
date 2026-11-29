import SwiftUI
import OjitoCore

struct AgentDisclosureSheet: View {
    let disclosure: AgentStore.Disclosure

    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(MonitorStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                Text("Esto sale hacia Anthropic")
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(explanation)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                Text(disclosure.context)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textMuted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.inner)
            }
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.Colors.hairline, lineWidth: 1)
            }
            if includesTerminal {
                Label("Incluye las últimas \(TerminalTranscript.lineLimit) líneas de la terminal, filtradas. Revisá que no haya nada que no quieras compartir.",
                      systemImage: "terminal")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.warnText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(includesTerminal
                 ? "Con la salida de la terminal te lo muestro cada vez antes de enviarlo. Usa tu suscripción de Claude Code: Ojito nunca toca tus credenciales."
                 : "Lo aceptás una sola vez. Usa tu suscripción de Claude Code: Ojito nunca toca tus credenciales.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { agent?.declineDisclosure() }
                    .keyboardShortcut(.cancelAction)
                Button("Aceptar y enviar") { agent?.acceptDisclosure(disclosure, monitor: store) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Spacing.column)
        .frame(width: 620, height: 600)
    }

    private var includesTerminal: Bool {
        guard case .chat(_, let includesTerminal) = disclosure.purpose else { return false }
        return includesTerminal
    }

    private var explanation: String {
        let summary = "Ojito le manda a Claude Code este texto sobre «\(disclosure.server.name)», tal cual. No incluye host, IP, puerto, usuario, llaves ni nada del Llavero."
        switch disclosure.purpose {
        case .analysis:
            return summary + " Solo se envía cuando tocás «Analizar», «Investigar» o «Preguntar al agente».\n\nAl investigar, el agente también puede pedir logs (si los permitís en Ajustes) y comandos en el servidor: cada pedido te muestra el comando exacto y no corre hasta que tocás «Permitir una vez». Su salida viaja a Anthropic con el mismo filtro de host, IP y usuario."
        case .chat:
            return summary + " Lleva el estado del servidor, las preguntas y respuestas anteriores de este panel y tu pregunta. Solo se envía cuando mandás una pregunta.\n\nPara responder, el agente puede pedir logs (si los permitís en Ajustes) y comandos en el servidor. Cada pedido te muestra el comando exacto y no corre hasta que tocás «Permitir una vez», salvo que actives «Ejecutar comandos sin preguntar» para este servidor. Su salida viaja a Anthropic con el mismo filtro de host, IP y usuario."
        }
    }
}
