import Foundation
import Testing
@testable import OjitoCore

@Suite("Rechazo de conexión: credencial local vs servidor")
struct ConnectionRejectionTests {
    let id = UUID()

    private func servidor(_ auth: AuthMethod) -> ServerConfig {
        ServerConfig(id: id, name: "prueba", host: "203.0.113.10", auth: auth)
    }

    private func store(_ secretos: [CredentialKey.Kind: String]) -> InMemoryCredentialStore {
        InMemoryCredentialStore(Dictionary(uniqueKeysWithValues: secretos.map { (CredentialKey(serverID: id, kind: $0), $1) }))
    }

    private func rechazo(_ resolver: () throws -> Void) -> ConnectionRejection? {
        do {
            try resolver()
            return nil
        } catch {
            return ConnectionRejection(error)
        }
    }

    @Test func llaveroIlegibleEsCredencialLocal() {
        let resultado = rechazo { _ = try SSHCredentialResolver.resolve(servidor(.password), store: LlaveroRoto()) }
        #expect(resultado == .localCredential("No se pudo leer el Llavero."))
    }

    @Test func contrasenaFaltanteEsCredencialLocal() {
        let resultado = rechazo { _ = try SSHCredentialResolver.resolve(servidor(.password), store: store([:])) }
        #expect(resultado == .localCredential("Falta la contraseña en el Llavero."))
    }

    @Test func llaveFaltanteEsCredencialLocal() {
        let resultado = rechazo { _ = try SSHCredentialResolver.resolve(servidor(.privateKeyInKeychain), store: store([:])) }
        #expect(resultado == .localCredential("Falta la llave privada en el Llavero."))
    }

    @Test func llaveEnDiscoIlegibleEsCredencialLocalSinRutaDelUsuario() {
        let resultado = rechazo {
            _ = try SSHCredentialResolver.resolve(
                servidor(.privateKeyFile(path: "~/.ssh/id_ed25519")),
                store: store([:]),
                readFile: { _ in throw CocoaError(.fileReadNoPermission) }
            )
        }
        guard case .localCredential(let detalle) = resultado else {
            Issue.record("esperaba credencial local, llegó \(String(describing: resultado))")
            return
        }
        #expect(!detalle.contains(NSHomeDirectory()))
        #expect(!detalle.contains(NSUserName()))
        #expect(!detalle.contains("~"))
    }

    @Test func llaveConFormatoDesconocidoEsCredencialLocal() {
        let resultado = rechazo {
            _ = try SSHKeyParser.authenticationMethod(username: "root", privateKey: "no es una llave", passphrase: nil)
        }
        guard case .localCredential = resultado else {
            Issue.record("esperaba credencial local, llegó \(String(describing: resultado))")
            return
        }
    }

    @Test func elRechazoRealDelServidorSigueSiendoPermisoDenegado() {
        let resultado = ConnectionRejection(ActionError.permissionDenied("El servidor rechazó la autenticación."))
        #expect(resultado == .permissionDenied("El servidor rechazó la autenticación."))
    }

    @Test func elMensajeDeLaCredencialLocalEsSuDetalle() {
        #expect(ConnectionRejection.localCredential("Falta la contraseña en el Llavero.").message == "Falta la contraseña en el Llavero.")
    }

    @Test func elDetalleNoIncluyeElSecreto() {
        let resultado = rechazo {
            _ = try SSHKeyParser.authenticationMethod(username: "root", privateKey: "s3creta-no-es-llave", passphrase: "frase-secreta")
        }
        guard case .localCredential(let detalle) = resultado else {
            Issue.record("esperaba credencial local, llegó \(String(describing: resultado))")
            return
        }
        #expect(!detalle.contains("s3creta"))
        #expect(!detalle.contains("frase-secreta"))
    }
}

private struct LlaveroRoto: CredentialStore {
    struct Falla: Error {}
    func get(_ key: CredentialKey) throws -> String? { throw Falla() }
    func set(_ secret: String, for key: CredentialKey) throws { throw Falla() }
    func delete(_ key: CredentialKey) throws { throw Falla() }
}
