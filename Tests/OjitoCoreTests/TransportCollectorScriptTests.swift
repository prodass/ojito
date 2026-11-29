import Foundation
import Testing
@testable import OjitoCore

@Suite("collector.sh ejecutado")
struct TransportCollectorScriptTests {
    struct Corrida {
        var salida: String
        var codigo: Int32
        var duracion: Duration
        var llamadasADocker: [String]
    }

    private func correr(_ modo: String, docker: String, entorno extra: [String: String] = [:]) throws -> Corrida {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "ojito-collector-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let bin = carpeta.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let registro = carpeta.appending(path: "docker.log")
        let falso = bin.appending(path: "docker")
        try "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$OJITO_DOCKER_LOG\"\n\(docker)\n".write(to: falso, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: falso.path(percentEncoded: false))

        let proceso = Process()
        proceso.executableURL = URL(filePath: "/bin/sh")
        proceso.arguments = ["-s", "--", modo, "ssh"]
        proceso.environment = ["PATH": "\(bin.path(percentEncoded: false)):/usr/bin:/bin:/usr/sbin:/sbin",
                               "OJITO_DOCKER_LOG": registro.path(percentEncoded: false)].merging(extra) { _, nuevo in nuevo }
        let entrada = Pipe()
        let salida = Pipe()
        proceso.standardInput = entrada
        proceso.standardOutput = salida
        proceso.standardError = FileHandle.nullDevice
        let inicio = ContinuousClock.now
        try proceso.run()
        entrada.fileHandleForWriting.write(Data(try CollectorInvocation.script().utf8))
        try entrada.fileHandleForWriting.close()
        let datos = salida.fileHandleForReading.readDataToEndOfFile()
        proceso.waitUntilExit()
        let llamadas = (try? String(contentsOf: registro, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        return Corrida(salida: String(decoding: datos, as: UTF8.self), codigo: proceso.terminationStatus,
                       duracion: ContinuousClock.now - inicio, llamadasADocker: llamadas)
    }

    @Test func dockerColgadoNoTumbaElPollLight() throws {
        let corrida = try correr("light", docker: "exec sleep 30")

        #expect(corrida.duracion < SSHMetricsSource.timeout(for: .light))
        #expect(corrida.salida.hasSuffix("===END===\n"))
        #expect(corrida.llamadasADocker.map { $0.split(separator: " ").first.map(String.init) } == ["ps"])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["DOCKER"] == ["timeout"])
        #expect(secciones["DOCKERRESTARTS"]?.isEmpty ?? true)
    }

    @Test func dockerColgadoNoTumbaElPollFull() throws {
        let corrida = try correr("full", docker: "exec sleep 30", entorno: ["OJITO_STATS": "0123456789ab"])

        #expect(corrida.duracion < SSHMetricsSource.timeout(for: .full))
        #expect(corrida.salida.hasSuffix("===END===\n"))
        #expect(try CollectorParser.split(corrida.salida)["DOCKER"] == ["timeout"])
        #expect(corrida.llamadasADocker.map { $0.split(separator: " ").first.map(String.init) } == ["ps"])
    }

    @Test func losReiniciosSalenDeLosIDsDelMismoDockerPs() throws {
        let docker = """
        case "$1" in
            ps) printf '%s\\n' '{"ID":"0123456789ab","Names":"web","Image":"nginx","State":"running","Status":"Up 2 hours"}' ;;
            inspect) echo "0123456789abcdef 3 2026-11-28T10:00:00.000000000Z" ;;
        esac
        """
        let corrida = try correr("light", docker: docker)

        #expect(corrida.llamadasADocker == ["ps -a --format {{json .}}",
                                            "inspect --format {{.Id}} {{.RestartCount}} {{.State.StartedAt}} 0123456789ab"])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["DOCKERRESTARTS"] == ["0123456789abcdef 3 2026-11-28T10:00:00.000000000Z"])
    }

    @Test func sinContenedoresNoCorreDockerInspect() throws {
        let corrida = try correr("light", docker: "exit 0")

        #expect(corrida.llamadasADocker == ["ps -a --format {{json .}}"])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["DOCKER"] == ["available"])
    }
}
