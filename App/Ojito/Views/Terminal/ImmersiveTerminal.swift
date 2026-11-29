import OjitoCore
import SwiftUI

struct ImmersiveTerminal: View {
    enum Placement {
        case detail
        case window
    }

    let facts: DetailFacts
    let sessions: TerminalSessions
    let rings: Namespace.ID?
    @Binding var isPanelOpen: Bool
    let exit: () -> Void
    var placement = Placement.detail

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if isShownElsewhere {
                DetachedTerminalState(show: showWindow)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            } else {
                terminal
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.Metrics.windowPadding)
        .padding(.vertical, Theme.Spacing.group)
        .animation(reduceMotion ? nil : Theme.Motion.state, value: isShownElsewhere)
        .onChange(of: isShownElsewhere) { wasElsewhere, isElsewhere in
            guard wasElsewhere, !isElsewhere, sessions.isAvailable, sessions.connection(for: facts.server.id) == nil else { return }
            exit()
        }
    }

    private var terminal: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.group) {
            TerminalPanel(server: facts.server, sessions: sessions, isPanelOpen: isPanelOpen, togglePanel: togglePanel,
                          exit: exit, detach: detach)
                .equatable()
            if isPanelOpen {
                TerminalSidePanel(facts: facts, sessions: sessions, rings: rings)
                    .frame(width: ImmersiveMetrics.panelWidth)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    private var detach: (() -> Void)? {
        guard placement == .detail else { return nil }
        return showWindow
    }

    private var isShownElsewhere: Bool {
        placement == .detail && sessions.isWindowed(facts.server.id)
    }

    private func showWindow() {
        sessions.setWindowed(facts.server.id, true)
        openWindow(id: WindowID.terminal, value: facts.server.id)
    }

    private func togglePanel() {
        withAnimation(reduceMotion ? Theme.Motion.state : Theme.Motion.layout) { isPanelOpen.toggle() }
    }
}

private struct DetachedTerminalState: View {
    let show: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            EmptyState(title: "La terminal está abierta en otra ventana", systemImage: "macwindow",
                       message: "La sesión sigue viva. Al cerrar esa ventana vuelve a verse acá.")
            Button(action: show) {
                Label("Mostrar ventana", systemImage: "macwindow.on.rectangle")
            }
            .buttonStyle(.glassProminent)
        }
    }
}

struct TerminalToggleButton: View {
    let isImmersive: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Label(isImmersive ? "Estadísticas" : "Terminal", systemImage: isImmersive ? "square.grid.2x2" : "terminal")
        }
        .help(isImmersive ? "Volver a las estadísticas (⌘T)" : "Abrir la terminal a pantalla completa (⌘T)")
    }
}

struct TerminalShortcut: View {
    let toggle: () -> Void

    var body: some View {
        Button("Terminal", action: toggle)
            .keyboardShortcut("t", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
