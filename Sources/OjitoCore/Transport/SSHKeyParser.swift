import Citadel
import Crypto
import Foundation

enum SSHKeyParser {
    static func authenticationMethod(username: String, credential: SSHCredential) throws -> SSHAuthenticationMethod {
        switch credential {
        case .password(let password):
            .passwordBased(username: username, password: password)
        case .privateKey(let pem, let passphrase):
            try authenticationMethod(username: username, privateKey: pem, passphrase: passphrase)
        }
    }

    static func rejectionMessage(for credential: SSHCredential) -> String {
        let rejected = "El servidor rechazó la autenticación."
        guard case .privateKey(let pem, _) = credential, (try? SSHKeyDetection.detectPrivateKeyType(from: pem)) == .rsa else {
            return rejected
        }
        return rejected + " Las llaves RSA firman con ssh-rsa (SHA-1), que OpenSSH 8.8+ rechaza: usá una llave Ed25519."
    }

    static func authenticationMethod(username: String, privateKey pem: String, passphrase: String?) throws -> SSHAuthenticationMethod {
        let type: SSHKeyType
        do {
            type = try SSHKeyDetection.detectPrivateKeyType(from: pem)
        } catch {
            throw ActionError.localCredentialUnavailable(
                "La llave privada no está en formato OpenSSH. Generá una nueva con `ssh-keygen -t ed25519`."
            )
        }
        let decryptionKey = passphrase.map { Data($0.utf8) }
        do {
            switch type {
            case .ed25519:
                return .ed25519(username: username, privateKey: try Curve25519.Signing.PrivateKey(sshEd25519: pem, decryptionKey: decryptionKey))
            case .rsa:
                return .rsa(username: username, privateKey: try Insecure.RSA.PrivateKey(sshRsa: pem, decryptionKey: decryptionKey))
            default:
                throw ActionError.unsupported("Las llaves \(type) todavía no están soportadas. Usá una llave Ed25519.")
            }
        } catch let error as ActionError {
            throw error
        } catch {
            throw ActionError.localCredentialUnavailable("No se pudo abrir la llave privada. Revisá la passphrase.")
        }
    }
}
