import SwiftUI
import VPSMonitorCore

/// PLACEHOLDER de la fundación. W4 lo reemplaza siguiendo docs/design/mockups/Main.dc.html.
struct DashboardView: View {
    @Environment(MonitorStore.self) private var store

    var body: some View {
        List(store.servers) { server in
            let status = store.status(of: server.id)
            HStack {
                Circle().fill(Theme.statusColor(status)).frame(width: 10, height: 10)
                Text(server.name).font(Theme.Fonts.cardTitle)
                Spacer()
                if let cpu = store.snapshots[server.id]?.cpuPercent {
                    Text("CPU \(Int(cpu))%").font(Theme.Fonts.caption).monospacedDigit()
                }
                Text(Theme.statusLabel(status)).foregroundStyle(Theme.statusColor(status))
            }
        }
        .frame(minWidth: 720, minHeight: 480)
    }
}
