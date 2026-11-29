import SwiftUI
import VPSMonitorCore

@main
struct VPSMonitorApp: App {
    @State private var store = MonitorStore.bootstrap()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(store)
        } label: {
            MenuBarLabel(worst: store.worstStatus)
        }
        .menuBarExtraStyle(.window)

        Window("Servidores", id: WindowID.dashboard) {
            DashboardView()
                .environment(store)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1180, height: 820)

        Settings {
            // I1: SettingsView (intervalos, umbrales, servidores, iniciar con la sesión)
            Text("Preferencias — pendiente (tarea I1)")
                .padding(40)
        }
    }
}

enum WindowID {
    static let dashboard = "dashboard"
}

/// Ícono de la barra. W5 lo reemplaza por el símbolo con el punto de estado.
struct MenuBarLabel: View {
    let worst: ServerStatus
    var body: some View {
        Image(systemName: "server.rack")
    }
}
