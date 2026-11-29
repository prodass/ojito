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
            Text("Preferencias — pendiente (tarea I1c)")
                .padding(40)
        }
    }
}

enum WindowID {
    static let dashboard = "dashboard"
}

struct DemoBanner: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SettingsLink {
            Label("Modo demo · Agregá tu primer servidor", systemImage: "sparkles")
                .font(Theme.Fonts.bodyMedium)
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .glassEffect(.regular.tint(Theme.Colors.accent.opacity(0.35)).interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
        .accessibilityHint("Abre las preferencias para agregar un servidor")
    }
}
