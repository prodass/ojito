import SwiftUI

struct GeneralSettings: View {
    @Environment(MonitorStore.self) private var store
    @State private var launchAtLogin = LaunchAtLogin()

    private static let fastOptions = [1, 2, 3, 5]
    private static let slowOptions = [5, 10, 15, 30, 60]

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

            Section {
                Picker("Servidor abierto en el detalle", selection: Binding(get: { store.preferences.fastSeconds }, set: { store.fastInterval = .seconds($0) })) {
                    ForEach(Self.fastOptions, id: \.self) { Text(Format.interval(seconds: $0)).tag($0) }
                }
                Picker("El resto de los servidores", selection: Binding(get: { store.preferences.slowSeconds }, set: { store.slowInterval = .seconds($0) })) {
                    ForEach(Self.slowOptions, id: \.self) { Text(Format.interval(seconds: $0)).tag($0) }
                }
            } header: {
                Text("Frecuencia de actualización")
            } footer: {
                Text("Un intervalo más corto muestra cambios antes y hace más consultas por SSH.")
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
