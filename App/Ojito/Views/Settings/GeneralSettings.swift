import SwiftUI

struct GeneralSettings: View {
    @Environment(MonitorStore.self) private var store
    @State private var launchAtLogin = LaunchAtLogin()

    var body: some View {
        Form {
            Section {
                Toggle("Iniciar al abrir la sesión", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }))
                if launchAtLogin.requiresApproval {
                    LabeledContent {
                        Button("Abrir Ítems de inicio") { launchAtLogin.openLoginItems() }
                    } label: {
                        Text("Falta aprobarlo en Configuración del Sistema.")
                            .foregroundStyle(Theme.Colors.warnText)
                    }
                }
                if let failure = launchAtLogin.failure {
                    Text(failure)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.dangerText)
                }
            } header: {
                Text("Inicio")
            }

            Section {
                Toggle("Mostrar la demo cuando no hay servidores", isOn: Binding(
                    get: { store.showsDemo },
                    set: { store.setShowsDemo($0) }))
            } header: {
                Text("Modo demo")
            } footer: {
                Text("La demo muestra servidores de ejemplo. Se apaga sola cuando agregás tu primer servidor.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .animation(Theme.Motion.state, value: launchAtLogin.status)
        .animation(Theme.Motion.state, value: launchAtLogin.failure)
        .onAppear { launchAtLogin.refresh() }
    }
}

#Preview {
    GeneralSettings()
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
        .frame(width: 600, height: 400)
}
