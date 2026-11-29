import Foundation
import Testing
@testable import OjitoCore

@Suite("Autenticación SSH")
struct TransportAuthTests {
    let id = UUID()

    private func servidor(_ auth: AuthMethod) -> ServerConfig {
        ServerConfig(id: id, name: "prueba", host: "203.0.113.10", auth: auth)
    }

    private func store(_ secretos: [CredentialKey.Kind: String]) -> InMemoryCredentialStore {
        InMemoryCredentialStore(Dictionary(uniqueKeysWithValues: secretos.map { (CredentialKey(serverID: id, kind: $0), $1) }))
    }

    @Test func agenteSSHNoEstaSoportado() {
        #expect {
            try SSHCredentialResolver.resolve(servidor(.sshAgent), store: store([:]))
        } throws: { error in
            guard case ActionError.unsupported(let mensaje) = error else { return false }
            return mensaje.contains("agente SSH")
        }
    }

    @Test func contrasenaDesdeElStore() throws {
        let credencial = try SSHCredentialResolver.resolve(servidor(.password), store: store([.password: "s3creta"]))
        #expect(credencial == .password("s3creta"))
    }

    @Test func contrasenaFaltanteEsCredencialLocal() {
        #expect(throws: ActionError.localCredentialUnavailable("Falta la contraseña en el Llavero.")) {
            try SSHCredentialResolver.resolve(servidor(.password), store: store([:]))
        }
    }

    @Test func llaveEnKeychainConPassphraseOpcional() throws {
        let sinFrase = try SSHCredentialResolver.resolve(servidor(.privateKeyInKeychain), store: store([.privateKey: "PEM"]))
        let conFrase = try SSHCredentialResolver.resolve(
            servidor(.privateKeyInKeychain),
            store: store([.privateKey: "PEM", .passphrase: "frase"])
        )

        #expect(sinFrase == .privateKey("PEM", passphrase: nil))
        #expect(conFrase == .privateKey("PEM", passphrase: "frase"))
    }

    @Test func llaveEnKeychainFaltante() {
        #expect(throws: ActionError.localCredentialUnavailable("Falta la llave privada en el Llavero.")) {
            try SSHCredentialResolver.resolve(servidor(.privateKeyInKeychain), store: store([:]))
        }
    }

    @Test func llaveEnArchivoExpandeLaVirgulillaYLeePassphrase() throws {
        let leidos = LecturasDeArchivo()
        let credencial = try SSHCredentialResolver.resolve(
            servidor(.privateKeyFile(path: "~/.ssh/id_ed25519")),
            store: store([.passphrase: "frase"]),
            readFile: leidos.leer
        )

        #expect(credencial == .privateKey("PEM:\(NSHomeDirectory())/.ssh/id_ed25519", passphrase: "frase"))
    }

    @Test func llaveEnArchivoIlegibleNombraSoloElArchivo() {
        #expect(throws: ActionError.localCredentialUnavailable("No se pudo leer la llave privada id_ed25519.")) {
            try SSHCredentialResolver.resolve(
                servidor(.privateKeyFile(path: "\(NSHomeDirectory())/.ssh/id_ed25519")),
                store: store([:]),
                readFile: { _ in throw CocoaError(.fileNoSuchFile) }
            )
        }
    }

    @Test func unErrorDelLlaveroEsCredencialLocal() {
        #expect(throws: ActionError.localCredentialUnavailable("No se pudo leer el Llavero.")) {
            try SSHCredentialResolver.resolve(servidor(.password), store: StoreRoto())
        }
    }
}

@Suite("Llaves privadas", .enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/ssh-keygen")))
struct TransportPrivateKeyTests {
    @Test(arguments: ["ed25519", "rsa"])
    func aceptaLlavesOpenSSHSinPassphrase(tipo: String) throws {
        let llave = try LlaveTemporal(tipo: tipo)
        _ = try SSHKeyParser.authenticationMethod(username: "root", privateKey: llave.pem, passphrase: nil)
    }

    @Test(arguments: ["ed25519", "rsa"])
    func aceptaLlavesCifradasConSuPassphrase(tipo: String) throws {
        let llave = try LlaveTemporal(tipo: tipo, passphrase: "frase de prueba")
        _ = try SSHKeyParser.authenticationMethod(username: "root", privateKey: llave.pem, passphrase: "frase de prueba")
    }

    @Test func passphraseIncorrectaEsCredencialLocal() throws {
        let llave = try LlaveTemporal(tipo: "ed25519", passphrase: "correcta")
        #expect(throws: ActionError.localCredentialUnavailable("No se pudo abrir la llave privada. Revisá la passphrase.")) {
            try SSHKeyParser.authenticationMethod(username: "root", privateKey: llave.pem, passphrase: "otra")
        }
    }

    @Test func ecdsaNoEstaSoportada() throws {
        let llave = try LlaveTemporal(tipo: "ecdsa")
        #expect {
            try SSHKeyParser.authenticationMethod(username: "root", privateKey: llave.pem, passphrase: nil)
        } throws: { error in
            guard case ActionError.unsupported(let mensaje) = error else { return false }
            return mensaje.contains("Ed25519") && !mensaje.contains("RSA")
        }
    }

    @Test func unRechazoConLlaveRSASugiereEd25519() throws {
        let rsa = try LlaveTemporal(tipo: "rsa")
        let ed25519 = try LlaveTemporal(tipo: "ed25519")

        let conRSA = SSHKeyParser.rejectionMessage(for: .privateKey(rsa.pem, passphrase: nil))
        let conEd25519 = SSHKeyParser.rejectionMessage(for: .privateKey(ed25519.pem, passphrase: nil))
        let conContrasena = SSHKeyParser.rejectionMessage(for: .password("x"))

        #expect(conRSA.contains("Ed25519") && conRSA.contains("ssh-rsa"))
        #expect(conEd25519 == "El servidor rechazó la autenticación.")
        #expect(conContrasena == "El servidor rechazó la autenticación.")
    }

    @Test func formatoDesconocidoEsCredencialLocal() {
        #expect {
            try SSHKeyParser.authenticationMethod(username: "root", privateKey: "-----BEGIN RSA PRIVATE KEY-----\nxx", passphrase: nil)
        } throws: { error in
            guard case ActionError.localCredentialUnavailable(let mensaje) = error else { return false }
            return mensaje.contains("OpenSSH") && mensaje.contains("ed25519") && !mensaje.contains("RSA")
        }
    }
}

private final class LecturasDeArchivo: Sendable {
    func leer(_ ruta: String) throws -> String { "PEM:" + ruta }
}

private struct StoreRoto: CredentialStore {
    func set(_ secret: String, for key: CredentialKey) throws { throw KeychainError.unexpectedStatus(-25300) }
    func get(_ key: CredentialKey) throws -> String? { throw KeychainError.unexpectedStatus(-25308) }
    func delete(_ key: CredentialKey) throws { throw KeychainError.unexpectedStatus(-25300) }
}

private struct LlaveTemporal {
    let pem: String

    init(tipo: String, passphrase: String = "") throws {
        let directorio = FileManager.default.temporaryDirectory.appending(path: "ojito-key-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directorio, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directorio) }
        let archivo = directorio.appending(path: "id")
        let proceso = Process()
        proceso.executableURL = URL(filePath: "/usr/bin/ssh-keygen")
        proceso.arguments = ["-q", "-t", tipo, "-N", passphrase, "-C", "", "-f", archivo.path(percentEncoded: false)]
        try proceso.run()
        proceso.waitUntilExit()
        pem = try String(contentsOf: archivo, encoding: .utf8)
    }
}
