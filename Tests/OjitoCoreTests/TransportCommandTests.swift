import Testing
@testable import OjitoCore

@Suite("Comandos remotos")
struct TransportCommandTests {
    @Test func sinStdinElComandoNoCambia() {
        #expect(RemoteCommand.line(for: "uptime", stdin: nil) == "uptime")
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
        let script = try CollectorInvocation.script()
        #expect(script.hasPrefix("#!/bin/sh"))
        #expect(script.contains("===END==="))
    }
}
