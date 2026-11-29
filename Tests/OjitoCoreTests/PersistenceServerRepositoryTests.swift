import Foundation
import Testing
@testable import OjitoCore

@Suite("ServerRepository")
struct ServerRepositoryTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ojito-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    var fileURL: URL { directory.appending(path: "Ojito/servers.json") }

    let servers = [
        ServerConfig(name: "web-prod-01", host: "203.0.113.14", port: 2222, username: "deploy", auth: .privateKeyFile(path: "~/.ssh/id_ed25519"),
                     provider: ProviderRef(kind: .hetzner, machineID: "42", planLabel: "CX32"), monitoredServices: ["docker", "nginx"]),
        ServerConfig(name: "db-01", host: "198.51.100.8", auth: .password),
        ServerConfig(name: "staging-01", host: "198.51.100.52", auth: .privateKeyInKeychain),
    ]

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func sinArchivoDevuelveListaVacia() throws {
        defer { cleanUp() }
        #expect(try ServerRepository(fileURL: fileURL).load().isEmpty)
    }

    @Test func idaYVueltaConservaTodosLosCampos() throws {
        defer { cleanUp() }
        let repository = ServerRepository(fileURL: fileURL)
        try repository.save(servers)
        #expect(try repository.load() == servers)
    }

    @Test func guardarCreaLaCarpetaYReemplazaElContenido() throws {
        defer { cleanUp() }
        let repository = ServerRepository(fileURL: fileURL)
        try repository.save(servers)
        try repository.save([servers[1]])
        #expect(try repository.load() == [servers[1]])
    }

    @Test func elArchivoNoContieneSecretos() throws {
        defer { cleanUp() }
        let credentials = InMemoryCredentialStore()
        let password = "s3cr3t-pass-\(UUID().uuidString)"
        let token = "hcloud-token-\(UUID().uuidString)"
        try credentials.set(password, for: CredentialKey(serverID: servers[1].id, kind: .password))
        try credentials.set(token, for: CredentialKey(serverID: servers[0].id, kind: .providerToken))

        let repository = ServerRepository(fileURL: fileURL)
        try repository.save(servers)

        let raw = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(!raw.contains(password))
        #expect(!raw.contains(token))
        #expect(raw.contains("203.0.113.14"))
    }

    @Test func archivoCorruptoFallaEnVezDeDevolverVacio() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ no es json".utf8).write(to: fileURL)
        #expect(throws: (any Error).self) { try ServerRepository(fileURL: fileURL).load() }
    }

    @Test func versionMasNuevaQueLaSoportadaFalla() throws {
        defer { cleanUp() }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version": 99, "servers": []}"#.utf8).write(to: fileURL)
        #expect(throws: ServerRepository.LoadError.unsupportedVersion(99)) { try ServerRepository(fileURL: fileURL).load() }
    }

    @Test func borrarSecretosQuitaTodosLosDelServidorYNoLosDeOtros() throws {
        let credentials = InMemoryCredentialStore()
        let id = UUID()
        let other = UUID()
        for kind in [CredentialKey.Kind.password, .privateKey, .passphrase, .providerToken] {
            try credentials.set("x", for: CredentialKey(serverID: id, kind: kind))
        }
        try credentials.set("y", for: CredentialKey(serverID: other, kind: .password))

        try credentials.deleteSecrets(of: id)

        for kind in [CredentialKey.Kind.password, .privateKey, .passphrase, .providerToken] {
            #expect(try credentials.get(CredentialKey(serverID: id, kind: kind)) == nil)
        }
        #expect(try credentials.get(CredentialKey(serverID: other, kind: .password)) == "y")
    }
}
