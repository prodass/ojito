import Foundation

// Contratos entre tareas paralelas. No cambiar en una tarea de feature:
// proponer el cambio en el PR (ver CLAUDE.md).

/// Origen de métricas. v1: `SSHMetricsSource`. Futuro: `AgentMetricsSource`.
/// Devuelve solo las secciones pedidas; `sectionDates` dice cuáles trae.
/// `userInitiated` saltea el backoff de reconexión.
public protocol MetricsSource: Sendable {
    func fetch(_ server: ServerConfig, sections: Set<MetricSection>, userInitiated: Bool) async throws -> MetricsSnapshot
    /// Libera recursos del servidor (conexiones, deltas) al borrarlo o pausarlo.
    func forget(_ serverID: UUID) async
}

/// Acciones sobre un servidor. Todas pueden fallar con `ActionError`.
public protocol ServerActions: Sendable {
    func restartContainer(_ name: String, on server: ServerConfig) async throws
    func stopContainer(_ name: String, on server: ServerConfig) async throws
    func startContainer(_ name: String, on server: ServerConfig) async throws
    func containerLogs(_ name: String, lines: Int, on server: ServerConfig) async throws -> String
    func restartService(_ name: String, on server: ServerConfig) async throws
    func reboot(_ server: ServerConfig) async throws
    /// Prueba conexión y credenciales. Devuelve el nombre del SO si responde.
    func testConnection(_ server: ServerConfig) async throws -> String
}

public enum ActionError: Error, Sendable, Equatable {
    case notConnected
    case unreachable(String)
    case timeout
    case commandFailed(exitCode: Int, stderr: String)
    case permissionDenied(String)
    case localCredentialUnavailable(String)
    case unsupported(String)
    case hostKeyChanged(host: String, expected: String, actual: String)
}

/// API del proveedor de cloud.
public protocol ProviderClient: Sendable {
    var kind: ProviderKind { get }
    func machineState(_ ref: ProviderRef) async throws -> ProviderMachineState
    func powerOn(_ ref: ProviderRef) async throws
    func powerOff(_ ref: ProviderRef) async throws
    func reboot(_ ref: ProviderRef) async throws
}

public struct ProviderMachineState: Hashable, Sendable {
    public enum Power: String, Sendable { case running, off, starting, stopping, unknown }
    public var power: Power
    public var planLabel: String?
    public var region: String?
    public var publicIPv4: String?

    public init(power: Power, planLabel: String? = nil, region: String? = nil, publicIPv4: String? = nil) {
        self.power = power; self.planLabel = planLabel; self.region = region; self.publicIPv4 = publicIPv4
    }
}

public enum ProviderError: Error, Sendable, Equatable {
    case unauthorized
    case notFound
    case rateLimited(retryAfter: TimeInterval?)
    case http(status: Int, body: String)
    case decoding(String)
}

/// Secretos por servidor. Implementación real: `KeychainCredentialStore` (W2).
public protocol CredentialStore: Sendable {
    func set(_ secret: String, for key: CredentialKey) throws
    func get(_ key: CredentialKey) throws -> String?
    func delete(_ key: CredentialKey) throws
}

public struct CredentialKey: Hashable, Sendable {
    public enum Kind: String, Sendable { case password, privateKey, passphrase, providerToken }
    public var serverID: UUID
    public var kind: Kind
    public init(serverID: UUID, kind: Kind) { self.serverID = serverID; self.kind = kind }
    /// Valor de `kSecAttrAccount`.
    public var account: String { "\(serverID.uuidString).\(kind.rawValue)" }
}

extension ActionError {
    public var isUnreachable: Bool {
        switch self {
        case .notConnected, .unreachable, .timeout: true
        default: false
        }
    }
}
