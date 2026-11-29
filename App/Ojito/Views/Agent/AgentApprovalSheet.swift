import SwiftUI
import OjitoCore

struct AgentApprovalSheet: View {
    let approval: OperatorApproval

    @Environment(AgentStore.self) private var agent: AgentStore?
    @State private var canAllow = false

    static let allowDelay: Duration = .milliseconds(500)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.group) {
            HStack(alignment: .top, spacing: Theme.Spacing.inner) {
                Image(systemName: approval.request.isLogs ? "doc.text.magnifyingglass" : "terminal")
                    .font(.title2)
                    .foregroundStyle(Theme.Colors.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    Text(approval.requestedByUser ? "¿Ejecutar este comando?" : "El agente pide permiso")
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("\(approval.title) en «\(approval.serverName)».")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            if let reason = approval.reason {
                Label(reason.explanation, systemImage: "exclamationmark.shield.fill")
                    .font(Theme.Fonts.bodyMedium)
                    .foregroundStyle(Theme.Colors.warnText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .help(reason.explanation)
            }
            ScrollView {
                Text(approval.detail)
                    .font(Theme.Fonts.mono)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.inner)
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.Colors.hairline, lineWidth: 1)
            }
            Text("\(approval.lineCount) \(approval.lineCount == 1 ? "línea" : "líneas") · \(approval.characterCount) \(approval.characterCount == 1 ? "carácter" : "caracteres")")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .monospacedDigit()
            Text(note)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Denegar", role: .cancel) { agent?.resolve(approval, allowed: false) }
                    .keyboardShortcut(.cancelAction)
                Button("Permitir una vez") { agent?.resolve(approval, allowed: true) }
                    .disabled(!canAllow)
            }
        }
        .padding(Theme.Spacing.column)
        .frame(width: 560)
        .interactiveDismissDisabled()
        .task(id: approval.id) {
            canAllow = false
            try? await Task.sleep(for: Self.allowDelay)
            if !Task.isCancelled { canAllow = true }
        }
    }

    private var note: String {
        if approval.requestedByUser {
            return "Lo propuso el agente. Se ejecuta tal cual por la conexión SSH de Ojito, con \(OperatorToolbox.commandTimeoutText) de límite. La salida queda en Ojito: no se le manda al agente."
        }
        return approval.request.isLogs
            ? "Las líneas viajan a Anthropic con el filtro de host, IP y usuario. Sin respuesta en 5 minutos, se deniega."
            : "Se ejecuta tal cual por la conexión SSH de Ojito, con \(OperatorToolbox.commandTimeoutText) de límite y hasta \(OperatorToolbox.outputLimitText) de salida. La salida viaja a Anthropic con el filtro de host, IP y usuario. Sin respuesta en 5 minutos, se deniega."
    }
}

private struct AgentApprovalPresenter: ViewModifier {
    let server: ServerConfig?

    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(MonitorStore.self) private var store: MonitorStore?

    func body(content: Content) -> some View {
        content.sheet(item: pending) { approval in
            AgentApprovalSheet(approval: approval)
        }
    }

    private var pending: Binding<OperatorApproval?> {
        Binding(get: { agent?.approvals.first(where: belongsHere) }, set: { _ in })
    }

    private func belongsHere(_ approval: OperatorApproval) -> Bool {
        if let server { return approval.serverName == server.name }
        guard let store else { return true }
        return !store.servers.contains { $0.name == approval.serverName && store.terminals.isWindowed($0.id) }
    }
}

extension View {
    func agentApprovals(for server: ServerConfig? = nil) -> some View {
        modifier(AgentApprovalPresenter(server: server))
    }
}
