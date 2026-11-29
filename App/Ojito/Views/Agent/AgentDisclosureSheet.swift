import SwiftUI
import OjitoCore

struct AgentDisclosureSheet: View {
    let disclosure: AgentStore.Disclosure

    @Environment(AgentStore.self) private var agent: AgentStore?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                Text("Esto sale hacia Anthropic")
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("Ojito le manda a Claude Code este resumen de «\(disclosure.server.name)», tal cual. No incluye host, IP, puerto, usuario, llaves ni nada del Llavero, y no manda logs. Solo se envía cuando tocás «Analizar» o «Preguntar al agente».")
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
            Text("Lo aceptás una sola vez. Usa tu suscripción de Claude Code: Ojito nunca toca tus credenciales.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { agent?.declineDisclosure() }
                    .keyboardShortcut(.cancelAction)
                Button("Aceptar y enviar") { agent?.acceptDisclosure(disclosure) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Spacing.column)
        .frame(width: 620, height: 600)
    }
}
