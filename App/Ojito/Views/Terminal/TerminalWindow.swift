import OjitoCore
import SwiftUI

struct TerminalWindow: View {
    let serverID: UUID

    @Environment(MonitorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: DetailModel?
    @State private var isPanelOpen = true

    var body: some View {
        Group {
            if let facts = model?.facts {
                ImmersiveTerminal(facts: facts, sessions: store.terminals, rings: nil, isPanelOpen: $isPanelOpen,
                                  exit: { dismiss() }, placement: .window)
                    .navigationTitle(facts.server.name)
                    .agentApprovals(for: facts.server)
            } else if model != nil {
                EmptyState(title: "Servidor no encontrado", systemImage: "questionmark.circle", message: "Puede que lo hayan quitado de la lista.")
                    .navigationTitle("Terminal")
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 720, minHeight: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StoreAmbientBackground() }
        .environment(\.locale, Format.locale)
        .reportsWindowVisibility { store.setSurface(.terminal(serverID), isVisible: $0) }
        .task(id: serverID) {
            model?.stop()
            let next = DetailModel(store: store, serverID: serverID)
            next.start()
            model = next
        }
        .onAppear { store.terminals.setWindowed(serverID, true) }
        .onDisappear {
            model?.stop()
            store.terminals.setWindowed(serverID, false)
        }
    }
}
