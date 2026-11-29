import AppKit
import SwiftUI
import VPSMonitorCore

/// PLACEHOLDER de la fundación. W5 lo reemplaza siguiendo docs/design/mockups/MenuBar.dc.html.
struct MenuBarView: View {
    @Environment(MonitorStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Servidores").font(Theme.Fonts.cardTitle)
            ForEach(store.servers) { server in
                HStack {
                    Circle().fill(Theme.statusColor(store.status(of: server.id))).frame(width: 8, height: 8)
                    Text(server.name).font(Theme.Fonts.body)
                }
            }
            Divider()
            Button("Abrir dashboard") {
                openWindow(id: WindowID.dashboard)
                NSApp.activate(ignoringOtherApps: true)
            }
            Button("Salir") { NSApp.terminate(nil) }
        }
        .padding(14)
        .frame(width: 360)
    }
}
