import Foundation
import Testing
@testable import OjitoCore

@Suite("Credenciales")
struct CredentialsTests {
    @Test func enMemoriaCumpleElContrato() throws {
        try verificarContrato(de: InMemoryCredentialStore())
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["OJITO_KEYCHAIN_TESTS"] != nil))
    func keychainRealCumpleElContrato() throws {
        let store = KeychainCredentialStore(service: AppIdentity.keychainService + ".tests")
        try verificarContrato(de: store)
    }

    @Test func keychainUsaElServicioDeLaApp() {
        #expect(KeychainCredentialStore().service == AppIdentity.keychainService)
    }

    private func verificarContrato(de store: some CredentialStore) throws {
        let servidor = UUID()
        let password = CredentialKey(serverID: servidor, kind: .password)
        let passphrase = CredentialKey(serverID: servidor, kind: .passphrase)
        let otroServidor = CredentialKey(serverID: UUID(), kind: .password)

        #expect(try store.get(password) == nil)

        try store.set("primera", for: password)
        try store.set("frase", for: passphrase)
        #expect(try store.get(password) == "primera")
        #expect(try store.get(otroServidor) == nil)

        try store.set("segunda ñandú 🔑", for: password)
        #expect(try store.get(password) == "segunda ñandú 🔑")
        #expect(try store.get(passphrase) == "frase")

        try store.delete(password)
        #expect(try store.get(password) == nil)
        #expect(try store.get(passphrase) == "frase")

        try store.delete(password)
        try store.delete(passphrase)
        #expect(try store.get(passphrase) == nil)
    }
}
