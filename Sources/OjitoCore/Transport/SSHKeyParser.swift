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

    static func authenticationMethod(username: String, privateKey pem: String, passphrase: String?) throws -> SSHAuthenticationMethod {
        let type: SSHKeyType
        do {
            type = try SSHKeyDetection.detectPrivateKeyType(from: pem)
        } catch {
            throw ActionError.permissionDenied(
                "La llave privada no está en formato OpenSSH. Convertila con `ssh-keygen -p -o -f <llave>`."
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
                throw ActionError.unsupported("Las llaves \(type) todavía no están soportadas. Usá una llave Ed25519 o RSA.")
            }
        } catch let error as ActionError {
            throw error
        } catch {
            throw ActionError.permissionDenied("No se pudo abrir la llave privada. Revisá la passphrase.")
        }
    }
}
