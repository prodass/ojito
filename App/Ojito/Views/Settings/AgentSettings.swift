import SwiftUI
import OjitoCore

struct AgentSettings: View {
    @Environment(MonitorStore.self) private var store
    @Environment(AgentStore.self) private var agent: AgentStore?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var customPath = ""
    @State private var isChoosing = false

    var body: some View {
        if let agent {
            form(agent)
        }
    }

    private func form(_ agent: AgentStore) -> some View {
        Form {
            Section {
                LabeledContent("Ruta") {
                    if let location = agent.claudeLocation {
                        Label {
                            Text(Self.abbreviated(location.path))
                                .font(Theme.Fonts.mono)
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } icon: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Theme.Colors.ok)
                        }
                    } else {
                        Label(agent.customPathIsInvalid ? "Ruta inválida" : "No encontrado", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.Colors.warnText)
                    }
                }
                if agent.customPathIsInvalid {
                    Text("La ruta elegida no existe o no es un ejecutable, así que el agente no va a correr. Corregila o tocá «Detectar» para buscarlo automáticamente.")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.warnText)
                        .transition(.opacity)
                } else if agent.claudeLocation == nil {
                    Text("Instalá Claude Code desde code.claude.com e iniciá sesión con tu suscripción. Ojito lo busca en ~/.local/bin, /opt/homebrew/bin, /usr/local/bin y ~/.claude/local.")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .transition(.opacity)
                }
                HStack(spacing: Theme.Spacing.tight) {
                    TextField("Otra ruta", text: $customPath, prompt: Text("Detectar automáticamente"))
                        .font(Theme.Fonts.mono)
                        .onSubmit { agent.setClaudePath(customPath) }
                    Button("Elegir…") { isChoosing = true }
                    Button("Detectar") {
                        customPath = ""
                        agent.setClaudePath(nil)
                    }
                    .disabled(agent.customClaudePath == nil)
                }
            } header: {
                Text("Claude Code")
            } footer: {
                Text("Ojito usa el Claude Code instalado en esta Mac con tu suscripción. Nunca toca tus credenciales ni usa API keys.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Section {
                if store.servers.isEmpty {
                    Text("Todavía no hay servidores.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else {
                    ForEach(store.servers) { server in
                        Toggle(server.name, isOn: Binding(
                            get: { agent.isEnabled(server.id) },
                            set: { agent.setEnabled($0, for: server.id) }))
                    }
                }
            } header: {
                Text("Usar el agente en")
            } footer: {
                Text("Apagado por defecto. El agente corre solo cuando tocás «Analizar», «Investigar» o «Preguntar al agente», o cuando le escribís en el panel de la terminal, y recibe un resumen de métricas, alertas y contenedores, nunca host, IP, puerto, usuario ni llaves.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Section {
                Toggle("Permitir que pida logs de contenedores y servicios", isOn: Binding(
                    get: { agent.allowsLogs },
                    set: { agent.setAllowsLogs($0) }))
            } header: {
                Text("Logs y comandos")
            } footer: {
                Text("«Investigar» y el chat del panel de la terminal dejan que el agente pida logs y comandos en el servidor. Cada pedido te muestra el comando exacto y solo corre si tocás «Permitir una vez»; sin respuesta en 5 minutos se deniega. Cada comando tiene \(OperatorToolbox.commandTimeoutText) y hasta \(OperatorToolbox.outputLimitText) de salida. Los logs están apagados por defecto.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Section {
                let enabled = store.servers.filter { agent.isEnabled($0.id) }
                if enabled.isEmpty {
                    Text("Habilitá el agente en un servidor para elegir esto.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else {
                    ForEach(enabled) { server in
                        AgentAutoApproveToggle(server: server, label: server.name)
                    }
                }
            } header: {
                Text("Ejecutar comandos sin preguntar")
            } footer: {
                Text("Apagado por defecto. Con el tilde activo, los comandos y pedidos de logs del agente en ese servidor corren sin la hoja de aprobación, uno por pedido y anotados en la conversación. Los comandos sensibles (borrar, reiniciar, instalar, escribir archivos, leer secretos y similares) igual te preguntan, pero es una red contra accidentes, no un candado: el resguardo real es un usuario SSH con permisos limitados. La limpieza tapa host, IP y usuario, pero no otros secretos como el contenido de un .env. También está como interruptor en el panel del agente.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Section {
                LabeledContent("Aviso de datos") {
                    Text(agent.preferences.acceptedDisclosure ? "Aceptado" : "Se muestra antes del primer envío")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            } header: {
                Text("Privacidad")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .animation(reduceMotion ? nil : Theme.Motion.state, value: agent.claudeLocation)
        .onAppear {
            customPath = agent.customClaudePath ?? ""
            agent.refreshLocation()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            agent.refreshLocation()
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.unixExecutable, .item]) { result in
            guard case let .success(url) = result else { return }
            customPath = url.path(percentEncoded: false)
            agent.setClaudePath(customPath)
        }
        .fileDialogDefaultDirectory(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin"))
        .fileDialogBrowserOptions(.includeHiddenFiles)
    }

    private static func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
