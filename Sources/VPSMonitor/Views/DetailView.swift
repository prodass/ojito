import SwiftUI
import VPSMonitorCore

/// PLACEHOLDER de la fundación. W4 lo reemplaza siguiendo docs/design/mockups/Detalle.dc.html.
struct DetailView: View {
    @Environment(MonitorStore.self) private var store
    let serverID: UUID

    var body: some View {
        Text("Detalle — pendiente (W4)")
            .onAppear { store.focusedServerID = serverID }
            .onDisappear { if store.focusedServerID == serverID { store.focusedServerID = nil } }
    }
}
