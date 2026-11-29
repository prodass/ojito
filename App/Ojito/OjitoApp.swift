import SwiftUI
import OjitoCore

@main
struct OjitoApp: App {
    @State private var store = MonitorStore.bootstrap()
    @State private var agent = AgentStore.bootstrap()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .reportsWindowVisibility { store.setSurface(.menuBar, isVisible: $0) }
                .environment(store)
        } label: {
            MenuBarIcon(worst: store.worstStatus, newAlertCount: store.newAlertCount)
        }
        .menuBarExtraStyle(.window)

        Window("Servidores", id: WindowID.dashboard) {
            DashboardView()
                .safeAreaInset(edge: .top, spacing: 0) {
                    if store.isDemo {
                        DemoBanner()
                    }
                }
                .animation(Theme.Motion.state, value: store.isDemo)
                .reportsWindowVisibility { store.setSurface(.dashboard, isVisible: $0) }
                .showsAppInDock()
                .environment(store)
                .environment(agent)
                .preferredColorScheme(.dark)
        }
        .windowToolbarStyle(.unifiedCompact)
        .defaultSize(width: 1180, height: 820)
        .defaultWindowPlacement { _, _ in WindowPlacement(.center) }
        .restorationBehavior(.disabled)

        WindowGroup("Terminal", id: WindowID.terminal, for: UUID.self) { $serverID in
            if let serverID {
                TerminalWindow(serverID: serverID)
                    .showsAppInDock()
                    .environment(store)
                    .environment(agent)
                    .preferredColorScheme(.dark)
            }
        }
        .defaultSize(width: 1100, height: 700)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
                .showsAppInDock()
                .environment(store)
                .environment(agent)
                .preferredColorScheme(.dark)
        }
        .defaultWindowPlacement { _, _ in WindowPlacement(.center) }
        .restorationBehavior(.disabled)
    }
}

enum WindowID {
    static let dashboard = "dashboard"
    static let terminal = "terminal"
}
