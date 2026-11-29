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
        var llamadasASystemctl: [String]
    }

    static let template = #"{"ID":{{json .ID}},"Names":{{json .Names}},"Image":{{json .Image}},"State":{{json .State}},"Status":{{json .Status}},"Ports":{{json .Ports}}}"#
    static let psConTemplate = "ps -a --format \(template)"
    static let corriendo = #"{"ID":"0123456789ab","Names":"web","Image":"nginx","State":"running","Status":"Up 2 hours"}"#

    private func falso(_ nombre: String, en bin: URL, registro: String, cuerpo: String) throws {
        let archivo = bin.appending(path: nombre)
        try "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$\(registro)\"\n\(cuerpo)\n".write(to: archivo, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: archivo.path(percentEncoded: false))
    }

    private func correr(_ secciones: String?, docker: String = "exit 0", systemctl: String? = nil,
                        servicios: [String] = ["ssh"]) throws -> Corrida {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "ojito-collector-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let bin = carpeta.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let registroDocker = carpeta.appending(path: "docker.log")
        let registroSystemctl = carpeta.appending(path: "systemctl.log")
        try falso("docker", en: bin, registro: "OJITO_DOCKER_LOG", cuerpo: docker)
        if let systemctl { try falso("systemctl", en: bin, registro: "OJITO_SYSTEMCTL_LOG", cuerpo: systemctl) }

        var entorno = ["PATH": "\(bin.path(percentEncoded: false)):/usr/bin:/bin:/usr/sbin:/sbin",
                       "OJITO_DOCKER_LOG": registroDocker.path(percentEncoded: false),
                       "OJITO_SYSTEMCTL_LOG": registroSystemctl.path(percentEncoded: false)]
        entorno["OJITO_SECTIONS"] = secciones
        let proceso = Process()
        proceso.executableURL = URL(filePath: "/bin/sh")
        proceso.arguments = ["-s", "--"] + servicios
        proceso.environment = entorno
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
        func llamadas(_ registro: URL) -> [String] {
            (try? String(contentsOf: registro, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        }
        return Corrida(salida: String(decoding: datos, as: UTF8.self), codigo: proceso.terminationStatus,
                       duracion: ContinuousClock.now - inicio, llamadasADocker: llamadas(registroDocker),
                       llamadasASystemctl: llamadas(registroSystemctl))
    }

    private func comandos(_ llamadas: [String]) -> [String] {
        llamadas.map { $0.split(separator: " ").first.map(String.init) ?? "" }
    }

    @Test func sinSeccionesPedidasCorreLasDeSiempre() throws {
        let corrida = try correr(nil)

        #expect(corrida.salida.hasSuffix("===END===\n"))
        #expect(Set(try CollectorParser.split(corrida.salida).keys)
                == ["STAT", "LOADAVG", "MEMINFO", "NETDEV", "UPTIME", "DF", "OS", "DOCKER", "DOCKERRESTARTS", "SYSTEMD"])
    }

    @Test(arguments: [
        ("core", ["STAT", "LOADAVG", "MEMINFO", "NETDEV", "UPTIME"]),
        ("disk", ["DF"]), ("os", ["OS"]), ("docker", ["DOCKER"]), ("stats", ["DOCKERSTATS"]),
        ("restarts", ["DOCKERRESTARTS"]), ("services", ["SYSTEMD"]), ("processes", ["PROCESSES"]), ("nginx", ["NGINX"]),
    ])
    func cadaSeccionSolaEmiteSoloSusMarcadores(_ seccion: String, _ marcadores: [String]) throws {
        let corrida = try correr(seccion)

        #expect(corrida.codigo == 0)
        #expect(Set(try CollectorParser.split(corrida.salida).keys) == Set(marcadores))
    }

    @Test func soloCoreNoLlamaADocker() throws {
        let corrida = try correr("core,disk,os")

        #expect(corrida.llamadasADocker.isEmpty)
    }

    @Test func dockerColgadoNoTumbaElPoll() throws {
        let corrida = try correr(nil, docker: "exec sleep 30")

        #expect(corrida.duracion < SSHMetricsSource.timeout(for: CollectorInvocation.defaultSections))
        #expect(corrida.salida.hasSuffix("===END===\n"))
        #expect(comandos(corrida.llamadasADocker) == ["ps"])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["DOCKER"] == ["timeout"])
        #expect(secciones["DOCKERRESTARTS"]?.isEmpty ?? true)
    }

    @Test func dockerColgadoNoTumbaElPollConStats() throws {
        let corrida = try correr("core,docker,stats,restarts", docker: "exec sleep 30")

        #expect(corrida.duracion < SSHMetricsSource.timeout(for: [.core, .docker, .stats, .restarts]))
        #expect(try CollectorParser.split(corrida.salida)["DOCKER"] == ["timeout"])
        #expect(comandos(corrida.llamadasADocker) == ["ps"])
    }

    @Test func dockerPsPideLosCamposUnoPorUnoSinSize() throws {
        let corrida = try correr("docker")

        #expect(corrida.llamadasADocker == [Self.psConTemplate])
        #expect(!Self.template.contains("Size"))
        #expect(try CollectorParser.split(corrida.salida)["DOCKER"] == ["available"])
    }

    static let errorDeTemplate = #"echo 'template: :1:84: executing "" at <.State>: can'"'"'t evaluate field State in type *formatter.ContainerContext' >&2; exit 1"#
    static let viejoCorriendo = #"{"ID":"0123456789ab","Names":"web","Image":"nginx","Status":"Up 2 hours"}"#

    @Test func unDockerQueNoEntiendeElTemplateCaeAlJSONCompleto() throws {
        let docker = """
        case "$*" in
            *'{{json .}}'*) printf '%s\\n' '\(Self.corriendo)' ;;
            *) \(Self.errorDeTemplate) ;;
        esac
        """
        let corrida = try correr("docker", docker: docker)

        #expect(corrida.llamadasADocker == [Self.psConTemplate, "ps -a --format {{json .}}"])
        #expect(try CollectorParser.split(corrida.salida)["DOCKER"] == ["available", Substring(Self.corriendo)])
    }

    @Test(arguments: [
        "permission denied while trying to connect to the Docker daemon socket at unix:///var/run/docker.sock",
        "Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?",
    ])
    func sinAccesoADockerHayUnaSolaLlamadaPorPoll(_ error: String) throws {
        let corrida = try correr("docker,stats,restarts", docker: "echo '\(error)' >&2; exit 1")

        #expect(corrida.llamadasADocker == [Self.psConTemplate])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["DOCKER"]?.isEmpty ?? true)
        #expect(try CollectorParser.parse(corrida.salida).containers == nil)
    }

    @Test func conElJSONCompletoDeUnDockerViejoLasStatsSiguenDetectandoLosQueCorren() throws {
        let docker = """
        case "$*" in
            ps*'{{json .}}'*) printf '%s\\n' '\(Self.viejoCorriendo)' ;;
            ps*) \(Self.errorDeTemplate) ;;
            stats*) echo '{"ID":"0123456789ab","Name":"web","CPUPerc":"2.00%","MemUsage":"10MiB / 1GiB"}' ;;
        esac
        """
        let corrida = try correr("docker,stats", docker: docker)

        #expect(corrida.llamadasADocker == [Self.psConTemplate, "ps -a --format {{json .}}", "stats --no-stream --format {{json .}}"])
        #expect(try CollectorParser.parse(corrida.salida).containers?.first?.cpuPercent == 2)
    }

    @Test func losReiniciosSalenDeLosIDsDelMismoDockerPs() throws {
        let docker = """
        case "$1" in
            ps) printf '%s\\n' '\(Self.corriendo)' ;;
            inspect) echo "0123456789abcdef 3 2026-11-28T10:00:00.000000000Z" ;;
        esac
        """
        let corrida = try correr("docker,restarts", docker: docker)

        #expect(corrida.llamadasADocker == [Self.psConTemplate,
                                            "inspect --format {{.Id}} {{.RestartCount}} {{.State.StartedAt}} 0123456789ab"])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["DOCKERRESTARTS"] == ["0123456789abcdef 3 2026-11-28T10:00:00.000000000Z"])
    }

    @Test func sinContenedoresNoCorreInspectNiStats() throws {
        let corrida = try correr("docker,stats,restarts")

        #expect(corrida.llamadasADocker == [Self.psConTemplate])
        #expect(try CollectorParser.split(corrida.salida)["DOCKER"] == ["available"])
    }

    @Test func statsSoloConContenedoresCorriendo() throws {
        let corriendo = """
        case "$1" in
            ps) printf '%s\\n' '\(Self.corriendo)' ;;
            stats) echo '{"ID":"0123456789ab","Name":"web","CPUPerc":"1.50%","MemUsage":"10MiB / 1GiB"}' ;;
        esac
        """
        let parado = #"[ "$1" = ps ] && echo '{"ID":"0123456789ab","Names":"web","Image":"nginx","State":"exited","Status":"Exited (0)"}'"#

        let conStats = try correr("docker,stats", docker: corriendo)
        let sinStats = try correr("docker,stats", docker: parado)

        #expect(conStats.llamadasADocker == [Self.psConTemplate, "stats --no-stream --format {{json .}}"])
        #expect(try CollectorParser.parse(conStats.salida).containers?.first?.cpuPercent == 1.5)
        #expect(sinStats.llamadasADocker == [Self.psConTemplate])
    }

    @Test func losServiciosSePreguntanEnUnSoloSystemctl() throws {
        let systemctl = """
        case "$1" in
            is-active)
                shift
                for unidad in "$@"; do
                    case $unidad in ssh) echo active ;; *) echo inactive ;; esac
                done
                exit 3
                ;;
            --failed) echo "backup-job.service loaded failed failed Backup nocturno" ;;
        esac
        """
        let corrida = try correr("services", systemctl: systemctl, servicios: ["ssh", "x; reboot", "cron"])

        #expect(corrida.llamadasASystemctl == ["is-active ssh x; reboot cron", "--failed --plain --no-legend"])
        #expect(try CollectorParser.split(corrida.salida)["SYSTEMD"]?.prefix(3) == ["ssh active", "x; reboot inactive", "cron inactive"])
        #expect(try CollectorParser.parse(corrida.salida).services == [
            ServiceInfo(name: "ssh", state: .active),
            ServiceInfo(name: "cron", state: .inactive),
            ServiceInfo(name: "backup-job", state: .failed),
        ])
    }

    @Test func siSystemctlNoContestaLosServiciosQuedanDesconocidos() throws {
        let corrida = try correr("services", systemctl: "exit 1", servicios: ["ssh", "cron"])

        #expect(try CollectorParser.split(corrida.salida)["SYSTEMD"] == ["ssh unknown", "cron unknown"])
    }

    @Test func siSystemctlCortaEnUnaUnidadInvalidaLasQueFaltanSePreguntanUnaPorUna() throws {
        let systemctl = """
        case "$1" in
            is-active)
                shift
                for unidad in "$@"; do
                    case $unidad in
                        ssh | docker) echo active ;;
                        *) echo "Failed to get unit file state for $unidad: Invalid unit name" >&2; exit 1 ;;
                    esac
                done
                ;;
        esac
        """
        let corrida = try correr("services", systemctl: systemctl, servicios: ["ssh", "badunit", "docker"])

        #expect(corrida.llamadasASystemctl == ["is-active ssh badunit docker", "is-active badunit", "is-active docker", "--failed --plain --no-legend"])
        #expect(try CollectorParser.split(corrida.salida)["SYSTEMD"] == ["ssh active", "badunit unknown", "docker active"])
    }
}
