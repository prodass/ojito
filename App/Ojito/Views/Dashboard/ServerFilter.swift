import OjitoCore

enum ServerFilter: Hashable {
    case all
    case provider(ProviderKind)
    case alerts
    case containers
    case sshKeys

    var title: String {
        switch self {
        case .all: "Todos los servidores"
        case let .provider(kind): kind.displayName
        case .alerts: "Alertas"
        case .containers: "Contenedores"
        case .sshKeys: "Llaves SSH"
        }
    }

    func includes(_ server: ServerConfig, status: ServerStatus) -> Bool {
        switch self {
        case .all: true
        case let .provider(kind): server.provider?.kind == kind
        case .alerts: status.isAlert
        case .containers, .sshKeys: false
        }
    }

    static func matches(_ server: ServerConfig, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        return server.name.localizedStandardContains(trimmed) || server.host.localizedStandardContains(trimmed)
    }
}
