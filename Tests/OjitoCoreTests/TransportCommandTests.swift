import Testing
@testable import OjitoCore

@Suite("Comandos remotos")
struct TransportCommandTests {
    @Test func sinStdinLaEntradaVieneDeDevNull() {
        #expect(RemoteCommand.line(for: "uptime; cat", stdin: nil) == "{\nuptime; cat\n} </dev/null")
    }

    @Test func conStdinLeeExactamenteEsosBytes() {
        #expect(RemoteCommand.line(for: "sh -s -- 'light'", stdin: "echo ñ\n") == "head -c 8 | {\nsh -s -- 'light'\n}")
    }

    @Test func stdinVacioIgualCierraLaEntrada() {
        #expect(RemoteCommand.line(for: "cat", stdin: "") == "head -c 0 | {\ncat\n}")
    }

    @Test func collectorLight() {
        #expect(CollectorInvocation.command(mode: .light, services: ["docker", "ssh"]) == "sh -s -- 'light' 'docker' 'ssh'")
    }

    @Test func collectorFullEscapaLosServicios() {
        #expect(CollectorInvocation.command(mode: .full, services: ["x; reboot"]) == "sh -s -- 'full' 'x; reboot'")
    }

    @Test func elScriptDelCollectorVieneDelBundle() throws {
        let url = try CollectorInvocation.scriptURL()
        let script = try CollectorInvocation.script()

        #expect(url.lastPathComponent == "collector.sh")
        #expect(url.pathComponents.contains { $0.hasSuffix(".bundle") })
        #expect(script == (try String(contentsOf: url, encoding: .utf8)))
        #expect(!script.isEmpty)
    }
}
