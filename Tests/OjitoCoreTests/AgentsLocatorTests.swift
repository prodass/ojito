import Foundation
import Testing
@testable import OjitoCore

@Suite("ClaudeLocator")
struct AgentsLocatorTests {
    @Test func lasCandidatasSiguenElOrdenDelSpike() {
        let home = URL(filePath: "/Users/demo", directoryHint: .isDirectory)
        let paths = ClaudeLocator(home: home).candidates(custom: nil).map(\.path)

        #expect(paths == [
            "/Users/demo/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "/Users/demo/.claude/local/claude",
        ])
    }

    @Test func laRutaElegidaEnAjustesVaPrimero() {
        let home = URL(filePath: "/Users/demo", directoryHint: .isDirectory)
        let paths = ClaudeLocator(home: home).candidates(custom: "/Applications/Tools/claude").map(\.path)

        #expect(paths.first == "/Applications/Tools/claude")
        #expect(paths.count == 5)
    }

    @Test func laRutaElegidaExpandeLaVirgulilla() {
        let home = URL(filePath: "/Users/demo", directoryHint: .isDirectory)
        let first = ClaudeLocator(home: home).candidates(custom: "~/bin/claude").first

        #expect(first?.path == "/Users/demo/bin/claude")
    }

    @Test func unaRutaElegidaVaciaSeIgnora() {
        let home = URL(filePath: "/Users/demo", directoryHint: .isDirectory)

        #expect(ClaudeLocator(home: home).candidates(custom: "  ").count == 4)
    }

    @Test func ganaLaPrimeraEjecutableYResuelveElSymlink() throws {
        let dir = try TemporaryDirectory()
        let version = try dir.executable("home/.local/share/claude/versions/2.1.332")
        try dir.symlink("home/.local/bin/claude", to: version)
        try dir.executable("brew/claude")
        let locator = ClaudeLocator(home: dir.url.appending(path: "home"), systemCandidates: [dir.url.appending(path: "brew/claude").path])

        #expect(locator.locate(custom: nil)?.path == version.resolvingSymlinksInPath().path)
    }

    @Test func resuelveElSymlinkEnCadaLlamada() throws {
        let dir = try TemporaryDirectory()
        let first = try dir.executable("versions/1")
        let second = try dir.executable("versions/2")
        try dir.symlink("home/.local/bin/claude", to: first)
        let locator = ClaudeLocator(home: dir.url.appending(path: "home"), systemCandidates: [])
        let before = locator.locate(custom: nil)

        try FileManager.default.removeItem(at: dir.url.appending(path: "home/.local/bin/claude"))
        try dir.symlink("home/.local/bin/claude", to: second)

        #expect(before?.lastPathComponent == "1")
        #expect(locator.locate(custom: nil)?.lastPathComponent == "2")
    }

    @Test func saltaLasQueNoSonEjecutables() throws {
        let dir = try TemporaryDirectory()
        let plain = dir.url.appending(path: "home/.local/bin/claude")
        try FileManager.default.createDirectory(at: plain.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: plain)
        let fallback = try dir.executable("home/.claude/local/claude")
        let locator = ClaudeLocator(home: dir.url.appending(path: "home"), systemCandidates: [])

        #expect(locator.locate(custom: nil)?.path == fallback.resolvingSymlinksInPath().path)
    }

    @Test func laRutaElegidaGanaSobreLasDetectadas() throws {
        let dir = try TemporaryDirectory()
        try dir.executable("home/.local/bin/claude")
        let custom = try dir.executable("custom/claude")
        let locator = ClaudeLocator(home: dir.url.appending(path: "home"), systemCandidates: [])

        #expect(locator.locate(custom: custom.path)?.path == custom.resolvingSymlinksInPath().path)
    }

    @Test func sinNingunaDevuelveNil() throws {
        let dir = try TemporaryDirectory()
        let locator = ClaudeLocator(home: dir.url, systemCandidates: [])

        #expect(locator.locate(custom: dir.url.appending(path: "nada").path) == nil)
    }

    @Test func unaRutaElegidaInvalidaNoCaeALaDeteccionAutomatica() throws {
        let dir = try TemporaryDirectory()
        try dir.executable("home/.local/bin/claude")
        let locator = ClaudeLocator(home: dir.url.appending(path: "home"), systemCandidates: [])

        #expect(locator.locate(custom: dir.url.appending(path: "no-existe").path) == nil)
        #expect(locator.locate(custom: nil) != nil)
    }
}
