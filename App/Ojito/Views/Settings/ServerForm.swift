import SwiftUI
import UniformTypeIdentifiers
import OjitoCore

struct ServerFormSheet: View {
    let target: ServerFormTarget

    @Environment(MonitorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ServerDraft
    @State private var probe = ConnectionProbe.idle
    @State private var isChoosingKey = false
    @State private var saveFailure: String?
    @State private var isOfferingUnverifiedSave = false
    @State private var storedSecrets: Set<CredentialKey.Kind> = []
    @State private var sshHosts: [SSHConfigHost] = []
    @State private var importedJumpAlias: String?

    init(target: ServerFormTarget) {
        self.target = target
        switch target {
        case .new: _draft = State(initialValue: ServerDraft())
        case let .edit(server): _draft = State(initialValue: ServerDraft(server))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                serverSection
                authSection
                servicesSection
                providerSection
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            footer
        }
        .frame(width: 540, height: 620)
        .environment(\.locale, Format.locale)
        .fileImporter(isPresented: $isChoosingKey, allowedContentTypes: [.item]) { result in
            if case let .success(url) = result {
                draft.keyPath = (url.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
            }
        }
        .fileDialogDefaultDirectory(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ssh"))
        .fileDialogBrowserOptions(.includeHiddenFiles)
        .onChange(of: draft.probeIdentity) { probe = .idle }
        .task {
            loadStoredSecrets()
            if !isEditing { sshHosts = SSHConfigFile.load() }
        }
        .alert("No se pudo guardar", isPresented: isShowingSaveFailure, presenting: saveFailure) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .alert("La prueba de conexión falló", isPresented: $isOfferingUnverifiedSave) {
            Button("Guardar igual", action: persist)
            Button("Revisar", role: .cancel) {}
        } message: {
            Text(probeFailureMessage)
        }
    }

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var serverSection: some View {
        Section {
            TextField("Nombre", text: $draft.name, prompt: Text("web-prod-01"))
            TextField("Host", text: $draft.host, prompt: Text("203.0.113.10 o servidor.ejemplo.com"))
            TextField("Puerto", value: $draft.port, format: .number.grouping(.never))
            TextField("Usuario", text: $draft.username, prompt: Text("root"))
        } header: {
            HStack {
                Text(isEditing ? "Editar servidor" : "Nuevo servidor")
                Spacer(minLength: 8)
                if !sshHosts.isEmpty { sshImportMenu }
            }
        } footer: {
            if let importedJumpAlias {
                Label("«\(importedJumpAlias)» entra por un salto (ProxyJump o ProxyCommand). Ojito todavía no lo soporta: va a intentar conectarse directo.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.warnText)
            }
        }
        .autocorrectionDisabled()
    }

    private var sshImportMenu: some View {
        Menu {
            ForEach(sshHosts) { host in
                Button {
                    draft.importing(host)
                    importedJumpAlias = host.usesJump ? host.alias : nil
                } label: {
                    Text(host.alias)
                    Text(host.hostName)
                }
            }
        } label: {
            Label("Importar de ~/.ssh/config", systemImage: "square.and.arrow.down")
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.small)
        .fixedSize()
    }

    private var authSection: some View {
        Section {
            Picker("Método", selection: $draft.authKind) {
                ForEach(AuthKind.allCases) { kind in
                    Text(kind.label)
                        .tag(kind)
                        .selectionDisabled(!kind.isAvailable)
                        .disabled(!kind.isAvailable)
                }
            }
            .pickerStyle(.radioGroup)
            switch draft.authKind {
            case .keyFile:
                LabeledContent("Llave privada") {
                    HStack(spacing: 8) {
                        Text(draft.keyPath.isEmpty ? "Ninguna elegida" : draft.keyPath)
                            .font(Theme.Fonts.mono)
                            .foregroundStyle(draft.keyPath.isEmpty ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.head)
                        Button("Elegir…") { isChoosingKey = true }
                    }
                }
                passphraseField
            case .keyInKeychain:
                LabeledContent("Llave privada") {
                    TextEditor(text: $draft.privateKey)
                        .font(Theme.Fonts.mono)
                        .frame(height: 72)
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if draft.privateKey.isEmpty {
                                Text(hasStored(.privateKey) ? "Guardada en el Llavero" : "Pegá la llave (-----BEGIN …)")
                                    .font(Theme.Fonts.mono)
                                    .foregroundStyle(Theme.Colors.textTertiary)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                passphraseField
            case .password:
                SecureField("Contraseña", text: $draft.password, prompt: storedPrompt(.password))
            case .agent:
                EmptyView()
            }
        } header: {
            Text("Autenticación")
        } footer: {
            Text("Las contraseñas, llaves y passphrases se guardan en el Llavero, nunca en disco.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var passphraseField: some View {
        SecureField("Passphrase", text: $draft.passphrase, prompt: storedPrompt(.passphrase) ?? Text("Opcional"))
    }

    private var servicesSection: some View {
        Section {
            TextField("Servicios", text: $draft.services, prompt: Text(ServerDraft.defaultServices))
                .font(Theme.Fonts.mono)
                .autocorrectionDisabled()
        } header: {
            Text("Servicios systemd")
        } footer: {
            Text("Separados por espacios o comas. Ojito muestra su estado en el Detalle; los que fallan aparecen siempre.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var providerSection: some View {
        Section {
            Picker("Proveedor", selection: $draft.provider) {
                Text("Ninguno").tag(ProviderKind?.none)
                ForEach(ProviderKind.allCases, id: \.self) { kind in
                    Text(kind.displayName).tag(ProviderKind?.some(kind))
                }
            }
            if draft.provider != nil {
                SecureField("Token de la API", text: $draft.providerToken, prompt: storedPrompt(.providerToken))
                TextField("ID de la máquina", text: $draft.machineID, prompt: Text("Server, droplet o instance ID"))
                    .font(Theme.Fonts.mono)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("Proveedor (opcional)")
        } footer: {
            Text("Con el proveedor, Ojito puede encender la máquina si se apaga y mostrar su plan y región.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            ProbeStatus(probe: probe, validation: validation)
            Spacer(minLength: 8)
            Button("Cancelar", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(action: testConnection) {
                Label("Probar conexión", systemImage: "bolt.horizontal")
            }
            .buttonStyle(.glass)
            .disabled(validation != nil || probe == .running)
            Button("Guardar", action: save)
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(validation != nil || probe == .running || !store.canSave)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .animation(Theme.Motion.state, value: probe)
    }

    private var validation: String? {
        draft.validation(hasStored: hasStored)
    }

    private var isShowingSaveFailure: Binding<Bool> {
        Binding(get: { saveFailure != nil }, set: { if !$0 { saveFailure = nil } })
    }

    private var existingServer: ServerConfig? {
        if case let .edit(server) = target { return server }
        return nil
    }

    private func hasStored(_ kind: CredentialKey.Kind) -> Bool {
        storedSecrets.contains(kind)
    }

    private func loadStoredSecrets() {
        guard let existingServer else { return }
        let kinds: [CredentialKey.Kind] = [.password, .privateKey, .passphrase, .providerToken]
        storedSecrets = Set(kinds.filter { store.secretExists($0, for: existingServer.id) })
    }

    private func storedPrompt(_ kind: CredentialKey.Kind) -> Text? {
        hasStored(kind) ? Text("Guardada en el Llavero") : nil
    }

    private var probeFailureMessage: String {
        guard case let .failed(message) = probe else { return "" }
        return "\(message)\n\nPodés guardarlo igual y Ojito lo va a seguir intentando."
    }

    private func testConnection() {
        Task { await runProbe() }
    }

    private func runProbe() async {
        let server = draft.config(basedOn: existingServer)
        let secrets = draft.secrets(previous: existingServer)
        probe = .running
        do {
            let osName = try await store.testConnection(server, secrets: secrets)
            let machine = try await store.testProvider(server, secrets: secrets)
            if let plan = machine?.planLabel, draft.planLabel != plan { draft.planLabel = plan }
            probe = .succeeded(ConnectionProbe.summary(osName: osName, machine: machine, provider: server.provider?.kind))
        } catch {
            probe = .failed(ActionFailure.message(for: error))
        }
    }

    private func save() {
        if case .succeeded = probe {
            persist()
            return
        }
        Task {
            await runProbe()
            switch probe {
            case .succeeded: persist()
            case .failed: isOfferingUnverifiedSave = true
            case .idle, .running: break
            }
        }
    }

    private func persist() {
        do {
            try store.save(draft.config(basedOn: existingServer), secrets: draft.secrets(previous: existingServer))
            dismiss()
        } catch {
            saveFailure = ActionFailure.message(for: error)
        }
    }
}

enum ConnectionProbe: Equatable {
    case idle
    case running
    case succeeded(String)
    case failed(String)

    static func summary(osName: String, machine: ProviderMachineState?, provider: ProviderKind?) -> String {
        guard let machine, let provider else { return "Conectó: \(osName)" }
        let power = switch machine.power {
        case .running: "encendida"
        case .off: "apagada"
        case .starting: "encendiéndose"
        case .stopping: "apagándose"
        case .unknown: "en estado desconocido"
        }
        return "Conectó: \(osName) · \(provider.displayName): \(power)"
    }
}

private struct ProbeStatus: View {
    let probe: ConnectionProbe
    let validation: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch probe {
            case .idle:
                if let validation {
                    line(validation, systemImage: "info.circle", color: Theme.Colors.textSecondary, textColor: Theme.Colors.textSecondary)
                }
            case .running:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Probando…").foregroundStyle(Theme.Colors.textSecondary)
                }
            case let .succeeded(message):
                line(message, systemImage: "checkmark.circle.fill", color: Theme.Colors.ok, textColor: Theme.Colors.textPrimary)
            case let .failed(message):
                line(message, systemImage: "xmark.octagon.fill", color: Theme.Colors.danger, textColor: Theme.Colors.textPrimary)
            }
        }
        .font(Theme.Fonts.caption)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
    }

    private func line(_ text: String, systemImage: String, color: Color, textColor: Color) -> some View {
        Label {
            Text(text)
                .foregroundStyle(textColor)
                .lineLimit(3)
                .help(text)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .symbolEffect(.bounce, value: text)
        }
    }
}

enum AuthKind: CaseIterable, Identifiable, Hashable {
    case keyFile, keyInKeychain, password, agent

    var id: Self { self }

    var label: String {
        switch self {
        case .keyFile: "Llave privada en un archivo"
        case .keyInKeychain: "Llave privada en el Llavero"
        case .password: "Contraseña"
        case .agent: "Agente SSH · No disponible todavía"
        }
    }

    var isAvailable: Bool { self != .agent }
}

struct ServerDraft: Equatable {
    var id = UUID()
    var name = ""
    var host = ""
    var port = 22
    var username = "root"
    var authKind = AuthKind.keyFile
    var keyPath = ""
    var privateKey = ""
    var passphrase = ""
    var password = ""
    var provider: ProviderKind? {
        didSet { if provider != oldValue { planLabel = nil } }
    }
    var providerToken = ""
    var machineID = "" {
        didSet { if machineID != oldValue { planLabel = nil } }
    }
    var planLabel: String?
    var services = ServerDraft.defaultServices

    static let defaultServices = ServerConfig(id: UUID(), name: "", host: "", auth: .password).monitoredServices.joined(separator: " ")

    var serviceNames: [String] {
        var seen: Set<String> = []
        return services
            .split(whereSeparator: { $0.isWhitespace || $0 == "," })
            .map(String.init)
            .filter { seen.insert($0).inserted }
    }

    var probeIdentity: ServerDraft {
        var copy = self
        copy.planLabel = nil
        return copy
    }

    init() {}

    init(_ server: ServerConfig) {
        id = server.id
        name = server.name
        host = server.host
        port = server.port
        username = server.username
        switch server.auth {
        case let .privateKeyFile(path):
            authKind = .keyFile
            keyPath = path
        case .privateKeyInKeychain: authKind = .keyInKeychain
        case .password: authKind = .password
        case .sshAgent: authKind = .agent
        }
        provider = server.provider?.kind
        machineID = server.provider?.machineID ?? ""
        planLabel = server.provider?.planLabel
        services = server.monitoredServices.joined(separator: " ")
    }

    mutating func importing(_ entry: SSHConfigHost) {
        name = entry.alias
        host = entry.hostName
        port = entry.port ?? 22
        username = entry.user ?? NSUserName()
        if let key = entry.identityFile ?? Self.firstExistingDefaultKey {
            authKind = .keyFile
            keyPath = key
        }
    }

    private static var firstExistingDefaultKey: String? {
        SSHConfigFile.defaultIdentityFiles.first { FileManager.default.fileExists(atPath: ($0 as NSString).expandingTildeInPath) }
    }

    func validation(hasStored: (CredentialKey.Kind) -> Bool) -> String? {
        if trimmed(name).isEmpty { return "Poné un nombre." }
        if trimmed(host).isEmpty { return "Falta el host." }
        if !(1...65_535).contains(port) { return "El puerto va de 1 a 65535." }
        if trimmed(username).isEmpty { return "Falta el usuario." }
        if let invalid = serviceNames.first(where: { !Self.isServiceName($0) }) { return "«\(invalid)» no es un nombre de servicio válido." }
        switch authKind {
        case .keyFile where trimmed(keyPath).isEmpty: return "Elegí el archivo de la llave privada."
        case .keyInKeychain where privateKey.isEmpty && !hasStored(.privateKey): return "Pegá la llave privada."
        case .password where password.isEmpty && !hasStored(.password): return "Falta la contraseña."
        case .agent: return "El agente SSH no está disponible todavía."
        default: break
        }
        if provider != nil {
            if providerToken.isEmpty && !hasStored(.providerToken) { return "Falta el token del proveedor." }
            if trimmed(machineID).isEmpty { return "Falta el ID de la máquina." }
        }
        return nil
    }

    func config(basedOn existing: ServerConfig?) -> ServerConfig {
        let auth: AuthMethod = switch authKind {
        case .keyFile: .privateKeyFile(path: trimmed(keyPath))
        case .keyInKeychain: .privateKeyInKeychain
        case .password: .password
        case .agent: .sshAgent
        }
        var server = existing ?? ServerConfig(id: id, name: "", host: "", auth: auth)
        server.name = trimmed(name)
        server.host = trimmed(host)
        server.port = port
        server.username = trimmed(username)
        server.auth = auth
        server.provider = provider.map { ProviderRef(kind: $0, machineID: trimmed(machineID), planLabel: planLabel) }
        server.monitoredServices = serviceNames
        return server
    }

    private static let serviceCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:_.@-\\")

    static func isServiceName(_ name: String) -> Bool {
        !name.hasPrefix("-") && name.unicodeScalars.allSatisfy(serviceCharacters.contains)
    }

    func secrets(previous: ServerConfig?) -> [CredentialKey.Kind: String] {
        var secrets: [CredentialKey.Kind: String] = [:]
        switch authKind {
        case .password:
            if !password.isEmpty { secrets[.password] = password }
            secrets[.privateKey] = ""
            secrets[.passphrase] = ""
        case .keyInKeychain:
            if !privateKey.isEmpty { secrets[.privateKey] = privateKey }
            if !passphrase.isEmpty { secrets[.passphrase] = passphrase }
            secrets[.password] = ""
        case .keyFile:
            if !passphrase.isEmpty { secrets[.passphrase] = passphrase }
            secrets[.password] = ""
            secrets[.privateKey] = ""
        case .agent:
            break
        }
        if provider == nil {
            if previous?.provider != nil { secrets[.providerToken] = "" }
        } else if !providerToken.isEmpty {
            secrets[.providerToken] = providerToken
        }
        if previous == nil { secrets = secrets.filter { !$0.value.isEmpty } }
        return secrets
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

#Preview {
    ServerFormSheet(target: .new)
        .environment(MonitorStore.bootstrap())
        .preferredColorScheme(.dark)
}
