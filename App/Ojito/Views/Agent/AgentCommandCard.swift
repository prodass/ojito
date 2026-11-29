import SwiftUI
import OjitoCore

struct AgentCommandCard: View {
    let command: String
    let run: AgentStore.CommandRun?
    let terminal: TerminalConnection?
    let isDemo: Bool
    let execute: () -> Void

    var body: some View {
        let insertion = TerminalInsertion(command: command)
        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
            Text(insertion.text)
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .textSelection(.enabled)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
            if insertion.wasAltered {
                Label("Le saqué saltos de línea o caracteres invisibles para que no se ejecute solo. Revisalo antes de correrlo.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.warnText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.tight) { actions(insertion) }
                VStack(alignment: .leading, spacing: Theme.Spacing.tight) { actions(insertion) }
            }
            if let reason = insertUnavailableReason {
                Text(reason)
                    .font(Theme.Fonts.small)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let run {
                AgentCommandResult(run: run)
                    .transition(.opacity)
            }
        }
        .padding(Theme.Spacing.inner)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.Colors.hairline, lineWidth: 1)
        }
    }

    @ViewBuilder
    private func actions(_ insertion: TerminalInsertion) -> some View {
        Button("Insertar en la terminal", systemImage: "text.insert") { terminal?.insert(insertion) }
            .buttonStyle(RowActionButtonStyle())
            .disabled(insertUnavailableReason != nil || insertion.isEmpty)
            .help("Lo escribe en la terminal sin Enter: lo revisás y lo corrés vos")
        Button("Ejecutar con aprobación", systemImage: "play", action: execute)
            .buttonStyle(RowActionButtonStyle())
            .disabled(!canExecute || run?.isActive == true)
            .help(canExecute
                  ? "Te muestro el comando exacto y corre por la conexión SSH de Ojito solo si lo permitís"
                  : "Ojito no ejecuta este comando: tiene caracteres invisibles o es demasiado largo")
    }

    private var canExecute: Bool {
        OperatorRequest.command(command) != nil
    }

    private var insertUnavailableReason: String? {
        guard let terminal else {
            return isDemo ? "En demo no hay terminal donde insertarlo." : "Abrí la terminal para insertarlo."
        }
        return terminal.phase == .connected ? nil : "La terminal no está conectada."
    }
}

private struct AgentCommandResult: View {
    let run: AgentStore.CommandRun

    var body: some View {
        switch run {
        case .awaitingApproval:
            status("Esperando tu aprobación…", systemImage: "hand.raised", tint: Theme.Colors.textSecondary)
        case .running:
            HStack(spacing: Theme.Spacing.tight) {
                ProgressView()
                    .controlSize(.mini)
                Text("Ejecutando…")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        case .finished(let step):
            AgentStepRow(step: step)
        case .denied:
            status("No lo ejecutaste.", systemImage: "xmark.circle", tint: Theme.Colors.textTertiary)
        case .failed(let message):
            status(message, systemImage: "exclamationmark.triangle.fill", tint: Theme.Colors.warnText)
        }
    }

    private func status(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(Theme.Fonts.caption)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
    }
}
