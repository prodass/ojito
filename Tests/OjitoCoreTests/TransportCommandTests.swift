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

    @Test func collectorConLasSeccionesEnOrdenFijo() {
        #expect(CollectorInvocation.command(sections: [.services, .core, .docker], services: ["docker", "ssh"])
                == "env 'OJITO_SECTIONS=core,docker,services' sh -s -- 'docker' 'ssh'")
    }

    @Test func collectorEscapaLosServicios() {
        #expect(CollectorInvocation.command(sections: [.core], services: ["x; reboot", "it's"])
                == "env 'OJITO_SECTIONS=core' sh -s -- 'x; reboot' 'it'\\''s'")
    }

    @Test func collectorSinServicios() {
        #expect(CollectorInvocation.command(sections: [.nginx], services: []) == "env 'OJITO_SECTIONS=nginx' sh -s --")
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
