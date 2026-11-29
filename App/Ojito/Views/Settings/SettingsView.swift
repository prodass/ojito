import SwiftUI

struct SettingsView: View {
    @State private var selection = SettingsTab.servers
    @Environment(AgentStore.self) private var agent: AgentStore?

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
            Tab("Agente", systemImage: "sparkles", value: SettingsTab.agent) {
                AgentSettings()
            }
        }
        .frame(width: 600, height: 520)
        .environment(\.locale, Format.locale)
        .onAppear(perform: showAgentIfRequested)
        .onChange(of: agent?.showsAgentSettings) { showAgentIfRequested() }
    }

    private func showAgentIfRequested() {
        guard let agent, agent.showsAgentSettings else { return }
        selection = .agent
        agent.showsAgentSettings = false
    }
}

enum SettingsTab: Hashable {
    case servers, general, alerts, agent
}

#Preview {
    SettingsView()
        .environment(MonitorStore.bootstrap())
        .environment(AgentStore.bootstrap())
        .preferredColorScheme(.dark)
}
