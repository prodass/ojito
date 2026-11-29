import Foundation
import Testing
@testable import OjitoCore

@Suite("SSHConfigFile")
struct SSHConfigFileTests {
    @Test func leeLosCamposDeUnBloqueHost() {
        let text = """
        Host smx-v2
            HostName 203.0.113.20
            User deploy
            Port 2222
            IdentityFile ~/.ssh/smx
        """
        #expect(SSHConfigFile.hosts(parsing: text) == [
            SSHConfigHost(alias: "smx-v2", hostName: "203.0.113.20", user: "deploy", port: 2222, identityFile: "~/.ssh/smx", usesJump: false),
        ])
    }

    @Test func sinHostNameUsaElAliasYDejaLoDemasVacio() {
        #expect(SSHConfigFile.hosts(parsing: "Host web") == [
            SSHConfigHost(alias: "web", hostName: "web", user: nil, port: nil, identityFile: nil, usesJump: false),
        ])
    }

    @Test func noListaComodinesNiNegacionesYElPrimerValorGana() {
        let text = """
        User global
        Host app-1 app-2 *.internal !bastion
            HostName 198.51.100.7
        Host app-1
            User ignored
            Port 2200
        Host *
            User fallback
            Port 22
            IdentityFile ~/.ssh/id_ed25519
        """
        let hosts = SSHConfigFile.hosts(parsing: text)
        #expect(hosts.map(\.alias) == ["app-1", "app-2"])
        #expect(hosts[0] == SSHConfigHost(alias: "app-1", hostName: "198.51.100.7", user: "global", port: 2200, identityFile: "~/.ssh/id_ed25519", usesJump: false))
        #expect(hosts[1].port == 22)
    }

    @Test func unPatronNegadoExcluyeAlHost() {
        let text = """
        Host db
        Host * !db
            User deploy
        """
        #expect(SSHConfigFile.hosts(parsing: text).first?.user == nil)
    }

    @Test func aceptaIgualComillasMayusculasYComentarios() {
        let text = """
        # servidores de trabajo
        host="smx"
          hostname = 203.0.113.30
          IDENTITYFILE "~/.ssh/mi llave"
          port=2022
        """
        #expect(SSHConfigFile.hosts(parsing: text) == [
            SSHConfigHost(alias: "smx", hostName: "203.0.113.30", user: nil, port: 2022, identityFile: "~/.ssh/mi llave", usesJump: false),
        ])
    }

    @Test func marcaLosHostsQueNecesitanUnSalto() {
        let text = """
        Host interno
            ProxyJump bastion
        Host otro
            ProxyCommand ssh -W %h:%p bastion
        Host directo
            ProxyJump none
        """
        #expect(SSHConfigFile.hosts(parsing: text).map(\.usesJump) == [true, true, false])
    }

    @Test func ignoraLosBloquesMatch() {
        let text = """
        Host smx
            HostName 203.0.113.40
        Match exec "touch /tmp/pwned"
            User root
        Host smx
            User deploy
        """
        #expect(SSHConfigFile.hosts(parsing: text) == [
            SSHConfigHost(alias: "smx", hostName: "203.0.113.40", user: "deploy", port: nil, identityFile: nil, usesJump: false),
        ])
    }

    @Test func expandeLosTokensConocidosYDescartaLosDemas() {
        let text = """
        Host smx
            HostName %h.example.com
            User deploy
            IdentityFile %d/.ssh/%r-%n-%h
        Host raro
            IdentityFile ~/.ssh/%C
        """
        let hosts = SSHConfigFile.hosts(parsing: text)
        #expect(hosts[0].hostName == "smx.example.com")
        #expect(hosts[0].identityFile == "~/.ssh/deploy-smx-smx.example.com")
        #expect(hosts[1].identityFile == nil)
    }

    @Test func descartaPuertosInvalidosYAliasRepetidos() {
        let text = """
        Host smx
            Port 70000
        Host smx
            Port abc
        """
        let hosts = SSHConfigFile.hosts(parsing: text)
        #expect(hosts.count == 1)
        #expect(hosts[0].port == nil)
    }

    @Test func incluyeArchivosEnSuLugar() {
        let text = """
        Include config.d/*
        Host smx
            Include extra
            User deploy
        Host *
            User fallback
        """
        let files = [
            "config.d/*": ["Host lab\n    HostName 198.51.100.9\n"],
            "extra": ["Port 2222\nHost aparte\n    Port 2300\n"],
        ]
        let hosts = SSHConfigFile.hosts(parsing: text) { files[$0] ?? [] }
        #expect(hosts.map(\.alias) == ["lab", "smx", "aparte"])
        #expect(hosts[0].hostName == "198.51.100.9")
        #expect(hosts[1].port == 2222)
        #expect(hosts[1].user == "deploy")
        #expect(hosts[2].port == 2300)
        #expect(hosts[2].user == "fallback")
    }

    @Test func cortaLosIncludesCirculares() {
        let hosts = SSHConfigFile.hosts(parsing: "Include self\nHost smx") { _ in ["Include self\nHost lab"] }
        #expect(hosts.map(\.alias) == ["lab", "smx"])
    }

    @Test func cargaElArchivoYSusIncludesRelativos() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ojito-sshconfig-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory.appending(path: "config.d"), withIntermediateDirectories: true)
        try "Include config.d/*.conf\nHost smx\n    HostName 203.0.113.50\n".write(to: directory.appending(path: "config"), atomically: true, encoding: .utf8)
        try "Host lab\n".write(to: directory.appending(path: "config.d/b.conf"), atomically: true, encoding: .utf8)
        try "Host api\n".write(to: directory.appending(path: "config.d/a.conf"), atomically: true, encoding: .utf8)

        let hosts = SSHConfigFile.load(from: directory.appending(path: "config"), sshDirectory: directory)

        #expect(hosts.map(\.alias) == ["api", "lab", "smx"])
        #expect(hosts[2].hostName == "203.0.113.50")
    }

    @Test func sinArchivoDevuelveListaVacia() {
        let missing = FileManager.default.temporaryDirectory.appending(path: "ojito-missing-\(UUID().uuidString)")
        #expect(SSHConfigFile.load(from: missing, sshDirectory: missing).isEmpty)
    }
}
