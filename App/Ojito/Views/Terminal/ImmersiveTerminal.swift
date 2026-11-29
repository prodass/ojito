import OjitoCore
import SwiftUI

struct ImmersiveTerminal: View {
    let facts: DetailFacts
    let sessions: TerminalSessions
    let rings: Namespace.ID?
    @Binding var isPanelOpen: Bool
    let exit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.group) {
            TerminalPanel(server: facts.server, sessions: sessions, isPanelOpen: isPanelOpen, togglePanel: togglePanel, exit: exit)
                .equatable()
            if isPanelOpen {
                TerminalSidePanel(facts: facts, sessions: sessions, rings: rings)
                    .frame(width: ImmersiveMetrics.panelWidth)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, Theme.Metrics.windowPadding)
        .padding(.vertical, Theme.Spacing.group)
    }

    private func togglePanel() {
        withAnimation(reduceMotion ? Theme.Motion.state : Theme.Motion.layout) { isPanelOpen.toggle() }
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
