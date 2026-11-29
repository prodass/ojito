import Foundation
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

    @Test func conTopeElComandoCorreBajoTimeoutSiElServidorLoTiene() {
        #expect(RemoteCommand.line(for: "uptime", stdin: nil, remoteLimit: .seconds(9))
                == "if timeout -k 2 1 true 2>/dev/null; then timeout -k 2 9 /bin/sh -c '{\nuptime\n} </dev/null'; s=$?; [ \"$s\" -ne 124 ] || printf '\\nojito:remote-timeout\\n' >&2; exit \"$s\"; fi\n{\nuptime\n} </dev/null")
    }

    @Test func elTopeSeRedondeaASegundosEnterosYNuncaBajaDeUno() {
        #expect(RemoteCommand.line(for: "x", stdin: nil, remoteLimit: .milliseconds(4_900)).contains("timeout -k 2 4 /bin/sh"))
        #expect(RemoteCommand.line(for: "x", stdin: nil, remoteLimit: .milliseconds(300)).contains("timeout -k 2 1 /bin/sh"))
    }

    @Test func conTopeUnComandoColgadoTerminaConCodigo124() throws {
        let inicio = ContinuousClock.now
        let corrida = try ejecutar(RemoteCommand.line(for: "sleep 30", stdin: nil, remoteLimit: .seconds(1)))

        #expect(corrida.codigo == 124)
        #expect(ContinuousClock.now - inicio < .seconds(3))
    }

    @Test func conTopeElComandoRecibeSuSalidaYSuStdin() throws {
        let corrida = try ejecutar(RemoteCommand.line(for: "cat; echo fin", stdin: "datos\n", remoteLimit: .seconds(5)), stdin: "datos\n")

        #expect(corrida.salida == "datos\nfin\n")
        #expect(corrida.codigo == 0)
    }

    @Test func sinTimeoutEnElServidorLaLineaCorreEnElMismoShellComoSinTope() throws {
        let bin = FileManager.default.temporaryDirectory.appending(path: "ojito-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: bin) }
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for herramienta in ["/bin/cat", "/usr/bin/head"] {
            try FileManager.default.createSymbolicLink(at: bin.appending(path: URL(filePath: herramienta).lastPathComponent),
                                                       withDestinationURL: URL(filePath: herramienta))
        }

        let corrida = try ejecutar(RemoteCommand.line(for: "cat; echo fin; exit 3", stdin: "hola\n", remoteLimit: .seconds(5)),
                                   stdin: "hola\n", path: bin.path(percentEncoded: false))

        #expect(corrida.salida == "hola\nfin\n")
        #expect(corrida.codigo == 3)
    }

    private func ejecutar(_ linea: String, stdin: String? = nil, path: String = "/usr/bin:/bin") throws -> (salida: String, codigo: Int32) {
        let proceso = Process()
        proceso.executableURL = URL(filePath: "/bin/sh")
        proceso.arguments = ["-c", linea]
        proceso.environment = ["PATH": path]
        let entrada = Pipe()
        let salida = Pipe()
        proceso.standardInput = entrada
        proceso.standardOutput = salida
        proceso.standardError = FileHandle.nullDevice
        try proceso.run()
        if let stdin { entrada.fileHandleForWriting.write(Data(stdin.utf8)) }
        try entrada.fileHandleForWriting.close()
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        proceso.waitUntilExit()
        return (String(decoding: datos, as: UTF8.self), proceso.terminationStatus)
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
