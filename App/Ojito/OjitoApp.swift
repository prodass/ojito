import SwiftUI
import OjitoCore

@main
struct OjitoApp: App {
    @State private var store = MonitorStore.bootstrap()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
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
                .environment(store)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1180, height: 820)

        Settings {
            SettingsView()
                .environment(store)
                .preferredColorScheme(.dark)
        }
    }
}

enum WindowID {
    static let dashboard = "dashboard"
}
