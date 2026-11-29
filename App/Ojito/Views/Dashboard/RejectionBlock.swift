import SwiftUI
import OjitoCore

struct RejectionBlock: View {
    let server: ServerConfig
    let rejection: ConnectionRejection

    @Environment(MonitorStore.self) private var store
    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .light))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.Fonts.bodyMedium)
                        .foregroundStyle(tint)
                    Text(detail)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if case let .hostKeyChanged(expected, actual) = rejection {
                Fingerprints(expected: expected, actual: actual)
                ConfirmedActionButton(
                    title: "Volver a confiar…",
                    systemImage: "key.horizontal",
                    confirmation: "¿Confiar en la llave nueva de \(server.name)?",
                    confirmationMessage: Self.trustWarning(host: server.host, expected: expected, actual: actual),
                    confirmLabel: "Confiar en la llave nueva",
                    isDestructive: true,
                    appearance: .glass
                ) {
                    try await store.trustNewHostKey(of: server)
                }
            }
            if case .localCredential = rejection {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            store.retry(server.id)
                        } label: {
                            Label("Reintentar", systemImage: "arrow.clockwise")
                        }
                        Button {
                            isEditing = true
                        } label: {
                            Label("Editar servidor", systemImage: "pencil")
                        }
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $isEditing) {
            ServerFormSheet(target: .edit(server))
        }
    }

    static func trustWarning(host: String, expected: String, actual: String) -> String {
        """
        La llave que presentó \(host) no es la que Ojito guardó. Puede ser una reinstalación del servidor, o alguien interceptando la conexión (ataque de intermediario). Confirmá la huella con tu proveedor o por consola antes de seguir.

        Esperada: \(expected)
        Recibida: \(actual)
        """
    }

    private var symbol: String {
        switch rejection {
        case .hostKeyChanged: "lock.trianglebadge.exclamationmark"
        case .permissionDenied: "person.badge.key"
        case .localCredential: "key.slash"
        case .unsupported: "exclamationmark.lock"
        }
    }

    private var tint: Color {
        if case .hostKeyChanged = rejection { return Theme.Colors.dangerText }
        return Theme.Colors.warnText
    }

    private var title: String {
        switch rejection {
        case .hostKeyChanged: "La llave del servidor cambió"
        case .permissionDenied: "El servidor rechazó las credenciales"
        case .localCredential: "No se pudo usar la credencial guardada en esta Mac"
        case .unsupported: "Método de conexión no soportado"
        }
    }

    private var detail: String {
        switch rejection {
        case .hostKeyChanged: "Ojito dejó de conectarse por seguridad. Verificá la huella antes de volver a confiar."
        case .permissionDenied(let message), .localCredential(let message), .unsupported(let message): message
        }
    }
}

private struct Fingerprints: View {
    let expected: String
    let actual: String

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            row("Esperada", expected)
            row("Recibida", actual)
        }
        .font(Theme.Fonts.small)
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(Theme.Colors.textTertiary)
            Text(value)
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(value)
        }
    }
}

#Preview("Credencial local") {
    RejectionBlock(server: PreviewData.server, rejection: .localCredential("Falta la contraseña en el Llavero."))
        .environment(MonitorStore.bootstrap())
        .environment(\.locale, Format.locale)
        .padding(20)
        .frame(width: 380)
        .surface(tint: Theme.Colors.warn)
        .padding(24)
        .background(AmbientBackground(mood: .attention))
}

#Preview {
    RejectionBlock(server: PreviewData.server, rejection: .hostKeyChanged(expected: "SHA256:AAAAexpected", actual: "SHA256:BBBBreceived"))
        .environment(MonitorStore.bootstrap())
        .environment(\.locale, Format.locale)
        .padding(20)
        .frame(width: 380)
        .surface(tint: Theme.Colors.danger)
        .padding(24)
        .background(AmbientBackground(mood: .attention))
}
