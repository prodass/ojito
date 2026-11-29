import OjitoCore
import SwiftUI

struct TerminalPanel: View {
    let server: ServerConfig
    let sessions: TerminalSessions
    let isPanelOpen: Bool
    let togglePanel: () -> Void
    let exit: () -> Void
    let detach: (() -> Void)?

    @Environment(AgentStore.self) private var agent: AgentStore?
    @State private var launchFailure: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.Colors.hairline)
            content
        }
        .surface(radius: Theme.Metrics.cardRadius)
        .clipShape(.rect(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        .alert("No se pudo abrir la app de terminal", isPresented: isShowingLaunchFailure, presenting: launchFailure) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "terminal")
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(verbatim: "\(server.username)@\(server.host)")
                .font(Theme.Fonts.mono)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            TerminalPhaseBadge(phase: connection?.phase ?? (sessions.isAvailable ? .connecting : nil))
            Spacer(minLength: 8)
            if let connection, canReconnect(connection) {
                Button("Reconectar", systemImage: "arrow.clockwise") { connection.start(server) }
                    .help("Abrir una sesión nueva")
            }
            if let detach {
                Button("Abrir en ventana", systemImage: "macwindow.badge.plus", action: detach)
                    .help("Abrir esta sesión en una ventana propia")
            }
            Button("Abrir en la app de terminal", systemImage: "arrow.up.forward.app") { openExternal() }
                .help("Abrir en la app de terminal por defecto")
            Button("Cerrar", systemImage: "xmark", action: close)
                .help("Cerrar la sesión de terminal")
            Button(isPanelOpen ? "Ocultar panel" : "Mostrar panel", systemImage: "sidebar.trailing", action: togglePanel)
                .help(isPanelOpen ? "Ocultar el panel lateral" : "Mostrar el panel de estadísticas y el agente")
            if detach == nil {
                Button("Volver al Detalle", systemImage: "arrow.down.right.and.arrow.up.left", action: exit)
                    .labelStyle(.titleAndIcon)
                    .help("Cerrar la ventana y seguir la sesión en el Detalle")
            } else {
                Button("Estadísticas", systemImage: "arrow.down.right.and.arrow.up.left", action: exit)
                    .labelStyle(.titleAndIcon)
                    .help("Volver a las estadísticas (⌘T)")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(Theme.Fonts.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var content: some View {
        if !sessions.isAvailable {
            EmptyState(title: "Terminal no disponible", systemImage: "terminal",
                       message: "En modo demo no hay servidores reales. Agregá uno en Preferencias para abrir una terminal.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let connection {
            SSHTerminalView(connection: connection)
                .id(connection.attempt)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.Colors.canvas)
                .overlay { TerminalPhaseOverlay(phase: connection.phase) }
        } else {
            Theme.Colors.canvas
                .overlay { TerminalPhaseOverlay(phase: .connecting) }
                .onAppear { sessions.open(server) }
        }
    }

    private var connection: TerminalConnection? {
        sessions.connection(for: server.id)
    }

    private func canReconnect(_ connection: TerminalConnection) -> Bool {
        switch connection.phase {
        case .ended, .failed: true
        case .connecting, .connected: false
        }
    }

    private func close() {
        exit()
        sessions.close(server.id)
        agent?.endConversation(server.id)
    }

    private var isShowingLaunchFailure: Binding<Bool> {
        Binding(get: { launchFailure != nil }, set: { if !$0 { launchFailure = nil } })
    }

    private func openExternal() {
        Task {
            do {
                try await TerminalLauncher.openSSH(to: server)
            } catch {
                launchFailure = error.localizedDescription
            }
        }
    }
}

extension TerminalPanel: @MainActor Equatable {
    static func == (lhs: TerminalPanel, rhs: TerminalPanel) -> Bool {
        lhs.server == rhs.server && lhs.sessions === rhs.sessions && lhs.isPanelOpen == rhs.isPanelOpen
            && (lhs.detach == nil) == (rhs.detach == nil)
    }
}

private struct TerminalPhaseBadge: View {
    let phase: TerminalConnection.Phase?

    var body: some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(Theme.Fonts.badge)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(Theme.badgeFillOpacity), in: .capsule)
            .contentTransition(.symbolEffect(.replace))
            .animation(Theme.Motion.state, value: phase)
    }

    private var title: String {
        switch phase {
        case nil: "Demo"
        case .connecting: "Conectando…"
        case .connected: "Conectada"
        case .ended: "Sesión terminada"
        case .failed: "Sin conexión"
        }
    }

    private var symbol: String {
        switch phase {
        case nil: "sparkles"
        case .connecting: "circle.dotted"
        case .connected: "checkmark.circle.fill"
        case .ended: "stop.circle"
        case .failed: "bolt.horizontal.circle.fill"
        }
    }

    private var tint: Color {
        switch phase {
        case nil, .ended: Theme.Colors.textTertiary
        case .connecting: Theme.Colors.textSecondary
        case .connected: Theme.Colors.ok
        case .failed: Theme.Colors.danger
        }
    }
}

private struct TerminalPhaseOverlay: View {
    let phase: TerminalConnection.Phase

    var body: some View {
        switch phase {
        case .connecting:
            ProgressView()
                .controlSize(.small)
                .allowsHitTesting(false)
        case .failed(let message):
            Text(message)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.dangerText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .padding(20)
        case .connected, .ended:
            EmptyView()
        }
    }
}
