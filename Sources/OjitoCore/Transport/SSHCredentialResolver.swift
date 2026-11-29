import Foundation

enum SSHCredential: Hashable, Sendable {
    case password(String)
    case privateKey(String, passphrase: String?)
}

enum SSHCredentialResolver {
    static func resolve(
        _ server: ServerConfig,
        store: any CredentialStore,
        readFile: (String) throws -> String = { try String(contentsOfFile: $0, encoding: .utf8) }
    ) throws -> SSHCredential {
        func secret(_ kind: CredentialKey.Kind) throws -> String? {
            do {
                return try store.get(CredentialKey(serverID: server.id, kind: kind))
            } catch {
                throw ActionError.localCredentialUnavailable("No se pudo leer el Llavero.")
            }
        }

        switch server.auth {
        case .sshAgent:
            throw ActionError.unsupported("El agente SSH todavía no está soportado. Usá una llave privada o una contraseña.")
        case .password:
            guard let password = try secret(.password) else {
                throw ActionError.localCredentialUnavailable("Falta la contraseña en el Llavero.")
            }
            return .password(password)
        case .privateKeyInKeychain:
            guard let key = try secret(.privateKey) else {
                throw ActionError.localCredentialUnavailable("Falta la llave privada en el Llavero.")
            }
            return .privateKey(key, passphrase: try secret(.passphrase))
        case .privateKeyFile(let path):
            let expanded = (path as NSString).expandingTildeInPath
            let key: String
            do {
                key = try readFile(expanded)
            } catch {
                throw ActionError.localCredentialUnavailable("No se pudo leer la llave privada \((expanded as NSString).lastPathComponent).")
            }
            return .privateKey(key, passphrase: try secret(.passphrase))
        }
    }
}
