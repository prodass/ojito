import SwiftUI
import OjitoCore

struct AgentAutoApproveToggle: View {
    let server: ServerConfig
    var label = "Ejecutar comandos sin preguntar"
    var compact = false

    @Environment(AgentStore.self) private var agent: AgentStore?
    @State private var isConfirming = false

    var body: some View {
        if let agent {
            toggle(agent)
                .alert("¿Ejecutar comandos sin preguntar en «\(server.name)»?", isPresented: $isConfirming) {
                    Button("Cancelar", role: .cancel) {}
                    Button("Ejecutar sin preguntar", role: .destructive) { agent.setRunsWithoutAsking(true, for: server.id) }
                } message: {
                    Text(Self.warning)
                }
        }
    }

    @ViewBuilder
    private func toggle(_ agent: AgentStore) -> some View {
        let isOn = Binding(
            get: { agent.runsWithoutAsking(server.id) },
            set: { enabled in
                if enabled {
                    isConfirming = true
                } else {
                    agent.setRunsWithoutAsking(false, for: server.id)
                }
            }
        )
        if compact {
            Toggle(isOn: isOn) {
                Text(label)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(isOn.wrappedValue ? Theme.Colors.warnText : Theme.Colors.textSecondary)
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Theme.Colors.warn)
            .help(isOn.wrappedValue
                  ? "Los comandos y logs que pida el agente corren sin tu revisión, salvo los sensibles, que igual te preguntan. Tocá para volver a aprobar cada uno."
                  : "Cada comando o pedido de logs del agente te muestra una hoja para aprobarlo.")
        } else {
            Toggle(label, isOn: isOn)
        }
    }

    static let warning = "Los comandos y pedidos de logs que haga el agente van a correr en el servidor sin que los revises, con los mismos límites de siempre y anotados en la conversación. Los comandos sensibles (borrar, reiniciar, instalar, escribir archivos, leer secretos y similares) igual te van a preguntar, pero esa lista es una red contra accidentes, no un candado: el resguardo real es conectarte con un usuario SSH con permisos limitados. La limpieza tapa host, IP y usuario en lo que viaja a Anthropic, pero no otros secretos: por ejemplo, el contenido de un .env que el agente lea viaja tal cual."
}
