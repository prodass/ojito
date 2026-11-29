import SwiftUI

struct GeneralSettings: View {
    @Environment(MonitorStore.self) private var store
    @State private var launchAtLogin = LaunchAtLogin()

    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "Versión \(short) (\(build))"
    }()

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
                VStack(spacing: 8) {
                    Wordmark(size: 40)
                    Text("Te avisa antes que tus clientes.")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Text(Self.version)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } header: {
                Text("Acerca de")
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
