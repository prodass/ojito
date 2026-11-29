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
        var llamadasADf: [String]
        var llamadas: [String: [String]] = [:]
    }

    static let template = #"{"ID":{{json .ID}},"Names":{{json .Names}},"Image":{{json .Image}},"State":{{json .State}},"Status":{{json .Status}},"Ports":{{json .Ports}}}"#
    static let psConTemplate = "ps -a --format \(template)"
    static let corriendo = #"{"ID":"0123456789ab","Names":"web","Image":"nginx","State":"running","Status":"Up 2 hours"}"#

    private func falso(_ nombre: String, en bin: URL, registro: String, cuerpo: String) throws {
        let archivo = bin.appending(path: nombre)
        try "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$\(registro)\"\n\(cuerpo)\n".write(to: archivo, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: archivo.path(percentEncoded: false))
    }

    static func cgroups(_ arbol: String) throws -> String {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures/cgroups/\(arbol)").path(percentEncoded: false)
    }

    private func correr(_ secciones: String?, docker: String = "exit 0", systemctl: String? = nil,
                        servicios: [String] = ["ssh"], cgroups: String? = nil, proc: String? = nil, df: String? = nil,
                        home: URL? = nil, entornoExtra: [String: String] = [:], falsos: [String: String] = [:]) throws -> Corrida {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "ojito-collector-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let bin = carpeta.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let registroDocker = carpeta.appending(path: "docker.log")
        let registroSystemctl = carpeta.appending(path: "systemctl.log")
        try falso("docker", en: bin, registro: "OJITO_DOCKER_LOG", cuerpo: docker)
        if let systemctl { try falso("systemctl", en: bin, registro: "OJITO_SYSTEMCTL_LOG", cuerpo: systemctl) }
        let registroDf = carpeta.appending(path: "df.log")
        if let df { try falso("df", en: bin, registro: "OJITO_DF_LOG", cuerpo: df) }
        var registros: [String: URL] = [:]
        for (nombre, cuerpo) in falsos {
            registros[nombre] = carpeta.appending(path: "\(nombre).log")
            try falso(nombre, en: bin, registro: "OJITO_LOG_\(nombre.uppercased())", cuerpo: cuerpo)
        }

        var entorno = ["PATH": "\(bin.path(percentEncoded: false)):/usr/bin:/bin:/usr/sbin:/sbin",
                       "OJITO_DOCKER_LOG": registroDocker.path(percentEncoded: false),
                       "OJITO_SYSTEMCTL_LOG": registroSystemctl.path(percentEncoded: false),
                       "OJITO_DF_LOG": registroDf.path(percentEncoded: false)]
        entorno["OJITO_SECTIONS"] = secciones
        entorno["OJITO_CGROUP_ROOT"] = cgroups ?? carpeta.appending(path: "sin-cgroups").path(percentEncoded: false)
        entorno["OJITO_PROC_ROOT"] = proc ?? carpeta.appending(path: "sin-proc").path(percentEncoded: false)
        entorno["HOME"] = (home ?? carpeta).path(percentEncoded: false)
        for (nombre, registro) in registros { entorno["OJITO_LOG_\(nombre.uppercased())"] = registro.path(percentEncoded: false) }
        entorno.merge(entornoExtra) { _, nuevo in nuevo }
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
                       llamadasASystemctl: llamadas(registroSystemctl), llamadasADf: llamadas(registroDf),
                       llamadas: registros.mapValues(llamadas))
    }

    private func grabador(_ dias: [String: String]) throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: "ojito-home-\(UUID().uuidString)")
        let datos = home.appending(path: ".local/share/ojito/data")
        try FileManager.default.createDirectory(at: datos, withIntermediateDirectories: true)
        try "exit 0\n".write(to: home.appending(path: ".local/share/ojito/recorder.sh"), atomically: true, encoding: .utf8)
        for (nombre, contenido) in dias {
            let destino = datos.appending(path: nombre)
            guard nombre.hasSuffix(".gz") else {
                try contenido.write(to: destino, atomically: true, encoding: .utf8)
                continue
            }
            FileManager.default.createFile(atPath: destino.path(percentEncoded: false), contents: nil)
            let gzip = Process()
            gzip.executableURL = URL(filePath: "/usr/bin/gzip")
            gzip.arguments = ["-c"]
            let entrada = Pipe()
            gzip.standardInput = entrada
            gzip.standardOutput = try FileHandle(forWritingTo: destino)
            try gzip.run()
            entrada.fileHandleForWriting.write(Data(contenido.utf8))
            try entrada.fileHandleForWriting.close()
            gzip.waitUntilExit()
        }
        return home
    }

    private func seccionDelGrabador(_ salida: String) -> [String] {
        let lineas = salida.split(separator: "\n").map(String.init)
        guard let inicio = lineas.firstIndex(of: "===RECORDER==="), let fin = lineas.firstIndex(of: "===END===") else { return [] }
        return Array(lineas[(inicio + 1)..<fin])
    }

    private static let gzipQueRegistra = "exec /usr/bin/gzip \"$@\""

    @Test func laBajadaDelGrabadorDejaDeLeerAlPasarElMaximo() throws {
        let relleno = (0..<20_000).map { "1 \(200 + $0) relleno para llenar el pipe" }.joined(separator: "\n") + "\n"
        let home = try grabador(["m-20260101": "1 100 a\n1 101 b\n", "m-20260102.gz": relleno, "m-20260103.gz": "1 999999 c\n"])
        defer { try? FileManager.default.removeItem(at: home) }
        let corrida = try correr("recorder", home: home,
                                 entornoExtra: ["OJITO_RECORDER_SINCE": "0", "OJITO_RECORDER_DAY": "0", "OJITO_RECORDER_MAX": "3"],
                                 falsos: ["gzip": Self.gzipQueRegistra, "crontab": "exit 0"])
        let seccion = seccionDelGrabador(corrida.salida)
        #expect(Array(seccion.dropFirst()) == ["1 100 a", "1 101 b", "1 200 relleno para llenar el pipe", "R 4"])
        #expect(corrida.llamadas["gzip"] == ["-dc \(home.path(percentEncoded: false))/.local/share/ojito/data/m-20260102.gz"])
    }

    @Test func sinMasLineasQueElMaximoLaBajadaInformaLasQueEncontro() throws {
        let home = try grabador(["m-20260101": "1 100 a\n1 101 b\n"])
        defer { try? FileManager.default.removeItem(at: home) }
        let corrida = try correr("recorder", home: home,
                                 entornoExtra: ["OJITO_RECORDER_SINCE": "100", "OJITO_RECORDER_DAY": "0", "OJITO_RECORDER_MAX": "30"],
                                 falsos: ["crontab": "exit 0"])
        #expect(Array(seccionDelGrabador(corrida.salida).dropFirst()) == ["1 101 b", "R 1"])
    }

    @Test(arguments: [("1", "1", ["-l"]), ("0", "-", []), (nil, "-", [])])
    func elCronSeConsultaSoloCuandoSwiftLoPide(pedido: String?, campo: String, llamadas: [String]) throws {
        let home = try grabador([:])
        defer { try? FileManager.default.removeItem(at: home) }
        var entorno = ["OJITO_RECORDER_SINCE": "0", "OJITO_RECORDER_DAY": "0", "OJITO_RECORDER_MAX": "30"]
        entorno["OJITO_RECORDER_CRON"] = pedido
        let linea = #"*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1"#
        let corrida = try correr("recorder", home: home, entornoExtra: entorno,
                                 falsos: ["crontab": "printf '%s\\n' '\(linea)'"])
        let cabecera = seccionDelGrabador(corrida.salida).first?.split(separator: " ").map(String.init) ?? []
        #expect(cabecera.count == 5)
        #expect(cabecera.dropFirst(2).first == campo)
        #expect((corrida.llamadas["crontab"] ?? []) == llamadas)
    }

    private func comandos(_ llamadas: [String]) -> [String] {
        llamadas.map { $0.split(separator: " ").first.map(String.init) ?? "" }
    }

    @Test func sinSeccionesPedidasCorreLasDeSiempre() throws {
        let corrida = try correr(nil)

        #expect(corrida.salida.hasSuffix("===END===\n"))
        #expect(Set(try CollectorParser.split(corrida.salida).keys)
                == ["STAT", "LOADAVG", "MEMINFO", "NETDEV", "UPTIME", "DF", "OS", "CPUS", "DOCKER", "DOCKERRESTARTS", "SYSTEMD"])
    }

    @Test(arguments: [
        ("core", ["STAT", "LOADAVG", "MEMINFO", "NETDEV", "UPTIME"]),
        ("disk", ["DF"]), ("os", ["OS", "CPUS"]), ("docker", ["DOCKER"]), ("stats", ["DOCKERSTATS"]),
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

    @Test func dfColgadoNoSeReintentaConElFallback() throws {
        let corrida = try correr("disk", df: "exec sleep 30")

        #expect(corrida.duracion < .seconds(3))
        #expect(corrida.llamadasADf.count == 1)
        #expect(corrida.salida.hasSuffix("===END===\n"))
    }

    @Test func dfQueFallaSinTimeoutCaeAlFormatoPortable() throws {
        let cuerpo = "case \"$*\" in *-B1*) exit 1 ;; esac; echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'; echo '/dev/sda1 100 50 50 50% /'"
        let corrida = try correr("disk", df: cuerpo)

        #expect(corrida.llamadasADf == ["-P -B1 -x tmpfs -x devtmpfs -x overlay", "-Pk"])
        #expect(try CollectorParser.split(corrida.salida)["DF"]?.contains { $0.hasPrefix("/dev/sda1") } == true)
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

    static let webLargo = "c4e921837173730029be96f28aab5c7092b505f9317f303bc2d5daa311579131"
    static let cacheLargo = "d833c55796430eaab35b81c255c01da1dd73d9eae7f6d439dd66f1fa1f515db6"
    static let dockerConCgroups = """
    case "$1" in
        ps) printf '%s\\n' \
            '{"ID":"c4e921837173","Names":"web","Image":"nginx:alpine","State":"running","Status":"Up 30 seconds"}' \
            '{"ID":"d833c5579643","Names":"cache","Image":"redis:7-alpine","State":"running","Status":"Up 23 seconds"}' \
            '{"ID":"1669f6f1b341","Names":"backup","Image":"alpine:3.20","State":"exited","Status":"Exited (1)"}' ;;
        stats) echo '{"ID":"c4e921837173","Name":"web","CPUPerc":"3.00%","MemUsage":"10MiB / 1GiB"}' ;;
    esac
    """

    @Test(arguments: [
        ("systemd", [(webLargo, 8_123_456 as UInt64, 8_388_608 as UInt64, nil as UInt64?),
                     (cacheLargo, 41_234_567, 16_777_216, 536_870_912)]),
        ("cgroupfs", [(webLargo, 2_500_000, 4_194_304, 268_435_456),
                      (cacheLargo, 900_000, 12_582_912, nil)]),
    ])
    func conCgroupsLegiblesLeeTodosLosQueCorrenSinDockerStats(_ arbol: String,
                                                              _ esperado: [(String, UInt64, UInt64, UInt64?)]) throws {
        let corrida = try correr("docker,stats", docker: Self.dockerConCgroups, cgroups: Self.cgroups(arbol))

        #expect(corrida.llamadasADocker == [Self.psConTemplate])
        let raw = try CollectorParser.parse(corrida.salida)
        #expect(raw.sections == [.docker, .stats])
        for (id, uso, memoria, limite) in esperado {
            let corto = String(id.prefix(12))
            let contenedor = try #require(raw.containers?.first { $0.id == corto })
            #expect(raw.containerCPUMicroseconds[corto] == uso)
            #expect(contenedor.memoryBytes == memoria)
            #expect(contenedor.memoryLimitBytes == limite)
            #expect(contenedor.cpuPercent == nil)
        }
        #expect(raw.containerCPUMicroseconds["1669f6f1b341"] == nil)
    }

    @Test(arguments: ["v1", "inexistente"])
    func sinCgroupsLegiblesCaeADockerStats(_ arbol: String) throws {
        let corrida = try correr("docker,stats", docker: Self.dockerConCgroups, cgroups: Self.cgroups(arbol))

        #expect(corrida.llamadasADocker == [Self.psConTemplate, "stats --no-stream --format {{json .}}"])
        let secciones = try CollectorParser.split(corrida.salida)
        #expect(secciones["CGROUPS"] == nil)
        let raw = try CollectorParser.parse(corrida.salida)
        #expect(raw.containerCPUMicroseconds.isEmpty)
        #expect(raw.containers?.first { $0.name == "web" }?.cpuPercent == 3)
    }

    @Test func losCgroupsSeLeenAunqueNoSePidanStats() throws {
        let corrida = try correr("docker", docker: Self.dockerConCgroups, cgroups: Self.cgroups("systemd"))

        #expect(corrida.llamadasADocker == [Self.psConTemplate])
        #expect(try CollectorParser.parse(corrida.salida).containerCPUMicroseconds.count == 2)
    }

    @Test func soloEntranIDsHexadecimalesAlAwk() throws {
        let docker = #"[ "$1" = ps ] && printf '%s\n' '{"ID":"../../etc;x","Names":"raro","Image":"x","State":"running","Status":"Up"}'"#
        let corrida = try correr("docker,stats", docker: docker, cgroups: Self.cgroups("systemd"))

        #expect(try CollectorParser.split(corrida.salida)["CGROUPS"] == nil)
    }

    @Test func laSeccionOSInformaLosNucleos() throws {
        let corrida = try correr("os")

        let secciones = try CollectorParser.split(corrida.salida)
        let nucleos = try #require(secciones["CPUS"]?.first.flatMap { Int($0) })
        #expect(nucleos == ProcessInfo.processInfo.activeProcessorCount)
        #expect(try CollectorParser.parse(corrida.salida).cpuCores == nucleos)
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

    static func proc() throws -> String {
        try #require(Bundle.module.resourceURL).appending(path: "Fixtures/proc").path(percentEncoded: false)
    }

    @Test func procesosLeenElStatDeCadaPidConUnSoloAwk() throws {
        let corrida = try correr("processes", proc: Self.proc())

        let lineas = try #require(try CollectorParser.split(corrida.salida)["PROCESSES"]).map(String.init)
        let totales = try #require(lineas.first)
        #expect(totales.hasPrefix("T 10000 2048000 "))
        #expect(Int(totales.split(separator: " ")[3]) != nil)
        #expect(Set(lineas.filter { $0.hasPrefix("P ") })
                == ["P 1 2 200 3000 systemd", "P 812 5000 5500 51200 node", "P 4242 77000 42 256 my (app) x"])
        #expect(corrida.codigo == 0)
    }

    @Test func procesosSinProcLegibleQuedanComoAntes() throws {
        let corrida = try correr("processes")

        let lineas = try #require(try CollectorParser.split(corrida.salida)["PROCESSES"])
        #expect(!lineas.contains { $0.hasPrefix("T ") || $0.hasPrefix("P ") })
        #expect(corrida.salida.hasSuffix("===END===\n"))
        #expect(corrida.codigo == 0)
    }
}
