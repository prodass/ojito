import SwiftUI
import OjitoCore

@main
struct OjitoApp: App {
    @State private var store = MonitorStore.bootstrap()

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
                .environment(store)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1180, height: 820)
        .defaultWindowPlacement { _, _ in WindowPlacement(.center) }
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
                .environment(store)
                .preferredColorScheme(.dark)
        }
        .defaultWindowPlacement { _, _ in WindowPlacement(.center) }
        .restorationBehavior(.disabled)
    }
}

enum WindowID {
    static let dashboard = "dashboard"
}
