import SwiftUI

struct SettingsView: View {
    @State private var selection = SettingsTab.servers

    var body: some View {
        TabView(selection: $selection) {
            Tab("Servidores", systemImage: "server.rack", value: SettingsTab.servers) {
                ServersSettings()
            }
            Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
                GeneralSettings()
            }
            Tab("Alertas", systemImage: "bell.badge", value: SettingsTab.alerts) {
                AlertsSettings()
            }
        }
        .frame(width: 600, height: 520)
        .environment(\.locale, Format.locale)
    }
}

enum SettingsTab: Hashable {
    case servers, general, alerts
}

#Preview {
    SettingsView()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
}
