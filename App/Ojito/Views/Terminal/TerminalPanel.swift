import OjitoCore
import SwiftUI

struct TerminalPanel: View {
    let server: ServerConfig
    let pool: SSHConnectionPool?
    let onClose: () -> Void

    @State private var connection = TerminalConnection()
    @State private var attempt = 0
    @State private var launchFailure: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.Colors.hairline)
            content
        }
        .surface(radius: Theme.Metrics.cardRadius)
        .clipShape(.rect(cornerRadius: Theme.Metrics.cardRadius, style: .continuous))
        .task(id: attempt) {
            guard let pool else { return }
            await connection.run(server: server, pool: pool)
        }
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
            TerminalPhaseBadge(phase: pool == nil ? nil : connection.phase)
            Spacer(minLength: 8)
            if canReconnect {
                Button("Reconectar", systemImage: "arrow.clockwise") { attempt += 1 }
                    .help("Abrir una sesión nueva")
            }
            Button("Abrir en la app de terminal", systemImage: "arrow.up.forward.app") { openExternal() }
                .help("Abrir en la app de terminal por defecto")
            Button("Cerrar", systemImage: "xmark", action: onClose)
                .help("Cerrar la terminal (⌘T)")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(Theme.Fonts.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var content: some View {
        if pool == nil {
            EmptyState(title: "Terminal no disponible", systemImage: "terminal",
                       message: "En modo demo no hay servidores reales. Agregá uno en Preferencias para abrir una terminal.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            SSHTerminalView(connection: connection)
                .id(attempt)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.Colors.canvas)
                .overlay { TerminalPhaseOverlay(phase: connection.phase) }
        }
    }

    private var canReconnect: Bool {
        switch connection.phase {
        case .ended, .failed: pool != nil
        case .connecting, .connected: false
        }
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
