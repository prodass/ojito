import Foundation

/// Configuración persistida de un servidor. Nunca contiene secretos:
/// las credenciales viven en Keychain y se referencian por `id`.
public struct ServerConfig: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var host: String
    public var port: Int
    public var username: String
    public var auth: AuthMethod
    public var provider: ProviderRef?
    /// Unidades systemd a vigilar además de las que figuren como fallidas.
    public var monitoredServices: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        host: String,
        port: Int = 22,
        username: String = "root",
        auth: AuthMethod = .sshAgent,
        provider: ProviderRef? = nil,
        monitoredServices: [String] = ["docker", "ssh", "fail2ban", "ufw"]
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.username = username
        self.auth = auth
        self.provider = provider
        self.monitoredServices = monitoredServices
    }
}

public enum AuthMethod: Hashable, Codable, Sendable {
    /// Usa el agente SSH del sistema (SSH_AUTH_SOCK).
    case sshAgent
    /// Llave privada en disco; la passphrase, si existe, va en Keychain.
    case privateKeyFile(path: String)
    /// Llave privada guardada completa en Keychain.
    case privateKeyInKeychain
    /// Contraseña en Keychain (desaconsejado, pero soportado).
    case password
}

public enum ProviderKind: String, Codable, Sendable, CaseIterable {
    case hetzner, digitalOcean, vultr

    public var displayName: String {
        switch self {
        case .hetzner: "Hetzner"
        case .digitalOcean: "DigitalOcean"
        case .vultr: "Vultr"
        }
    }
}

/// Vínculo opcional con la API del proveedor. El token va en Keychain.
public struct ProviderRef: Hashable, Codable, Sendable {
    public var kind: ProviderKind
    /// ID de la máquina en el proveedor (server id, droplet id, instance id).
    public var machineID: String
    /// Texto libre para mostrar, ej. "CX32 · Nuremberg".
    public var planLabel: String?

    public init(kind: ProviderKind, machineID: String, planLabel: String? = nil) {
        self.kind = kind
        self.machineID = machineID
        self.planLabel = planLabel
    }
}
