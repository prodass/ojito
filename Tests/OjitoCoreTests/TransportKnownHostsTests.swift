import Foundation
import Testing
@testable import OjitoCore

@Suite("Known hosts (TOFU)")
struct TransportKnownHostsTests {
    static let ed25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH+Dt87T0elOFCBf7YYsua060teUJgU2NVg9qF1IzlzP"
    static let rsa = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDVCMCc4XXLasvKBYEphjt90X149SUAF4svNp3sUmVTN2J3sneZdEks6cheWaxZutb9KoSfIVbGpfc3h11oJIoKkgtd2SZNHJVFgw8ZMX7W1HG0Y1nhBFLAtJWKXyfxgvAjfkqqZfZKLB+jM4bL23YIoh791Bo917ns0NuGJB2nPvgzoyOUKqy7COcM4rIz2hf+YveOFuM5XhkxYQ9Eb63SJ5aX5uiUf7sheKuXMzCChZqcDtOLNlKZDKYw9h2tJjNAE1RFNJysQDjDQkDMSBcFU0L5iTfe1iuXxnNMGtwuGRGLxxZFLK47bPD4HQ+BZyvW/Xkjcq8+ms2YjfBsCm2R"

    let directorio = FileManager.default.temporaryDirectory.appending(path: "ojito-known-hosts-\(UUID().uuidString)")
    var archivo: URL { directorio.appending(path: "known_hosts.json") }

    @Test(arguments: [
        (ed25519, "SHA256:vuDcUJ2Te5cipcGEZPT+nKbmKoRDSdkZxl3xbsd/Rwo"),
        (rsa, "SHA256:UnALzyK5tTvwONqfqDyjuZXp7XT1VQ00FOOni6KCLsM"),
    ])
    func fingerprintComoOpenSSH(llave: String, esperado: String) {
        #expect(KnownHostsStore.fingerprint(ofOpenSSHKey: llave) == esperado)
    }

    @Test func fingerprintDeUnaLlaveInvalidaEsNil() {
        #expect(KnownHostsStore.fingerprint(ofOpenSSHKey: "ssh-ed25519 %%%") == nil)
        #expect(KnownHostsStore.fingerprint(ofOpenSSHKey: "") == nil)
    }

    @Test func confiaEnElPrimerUsoYLoGuardaEnDisco() throws {
        defer { try? FileManager.default.removeItem(at: directorio) }
        let store = KnownHostsStore(fileURL: archivo)

        #expect(try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519) == .trustedOnFirstUse)
        #expect(try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519) == .matches)

        let recargado = KnownHostsStore(fileURL: archivo)
        #expect(try recargado.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519) == .matches)
    }

    @Test func fallaSiCambiaLaLlaveDelHost() throws {
        defer { try? FileManager.default.removeItem(at: directorio) }
        let store = KnownHostsStore(fileURL: archivo)
        _ = try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519)

        #expect(throws: HostKeyMismatchError(
            host: "203.0.113.10",
            port: 22,
            expected: "SHA256:vuDcUJ2Te5cipcGEZPT+nKbmKoRDSdkZxl3xbsd/Rwo",
            actual: "SHA256:UnALzyK5tTvwONqfqDyjuZXp7XT1VQ00FOOni6KCLsM"
        )) {
            try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.rsa)
        }
        #expect(try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519) == .matches)
    }

    @Test func elPuertoDistingueHosts() throws {
        defer { try? FileManager.default.removeItem(at: directorio) }
        let store = KnownHostsStore(fileURL: archivo)
        _ = try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519)

        #expect(try store.verify(host: "203.0.113.10", port: 2222, openSSHKey: Self.rsa) == .trustedOnFirstUse)
    }

    @Test func olvidarPermiteConfiarEnLaLlaveNueva() throws {
        defer { try? FileManager.default.removeItem(at: directorio) }
        let store = KnownHostsStore(fileURL: archivo)
        _ = try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519)

        try store.forget(host: "203.0.113.10", port: 22)

        #expect(try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.rsa) == .trustedOnFirstUse)
    }

    @Test func unArchivoCorruptoNoSeSobrescribe() throws {
        defer { try? FileManager.default.removeItem(at: directorio) }
        try FileManager.default.createDirectory(at: directorio, withIntermediateDirectories: true)
        try Data("no es json".utf8).write(to: archivo)
        let store = KnownHostsStore(fileURL: archivo)

        #expect(throws: (any Error).self) {
            try store.verify(host: "203.0.113.10", port: 22, openSSHKey: Self.ed25519)
        }
        #expect(try String(contentsOf: archivo, encoding: .utf8) == "no es json")
    }

    @Test func llaveIlegibleSeRechaza() throws {
        defer { try? FileManager.default.removeItem(at: directorio) }
        let store = KnownHostsStore(fileURL: archivo)

        #expect(throws: ActionError.self) {
            try store.verify(host: "203.0.113.10", port: 22, openSSHKey: "basura")
        }
    }

    @Test func vivePorDefectoEnApplicationSupport() throws {
        let store = try KnownHostsStore.inApplicationSupport()
        #expect(store.fileURL == (try AppIdentity.applicationSupportDirectory()).appending(path: "known_hosts.json"))
    }
}
