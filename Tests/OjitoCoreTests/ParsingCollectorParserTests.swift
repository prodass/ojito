import Foundation
import Testing
@testable import OjitoCore

@Suite("CollectorParser")
struct ParsingCollectorParserTests {
    func fixture(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func minimal(replacing section: String = "", with body: String = "", end: Bool = true) -> String {
        var sections: [(String, String)] = [
            ("STAT", "cpu  100 5 50 800 20 1 2 3 0 0"),
            ("LOADAVG", "0.50 0.40 0.30 1/100 42"),
            ("MEMINFO", "MemTotal: 1000 kB\nMemAvailable: 400 kB\nSwapTotal: 200 kB\nSwapFree: 150 kB"),
            ("DF", ""), ("NETDEV", ""), ("UPTIME", "10.5 20.0"), ("OS", ""),
            ("DOCKER", ""), ("DOCKERSTATS", ""), ("SYSTEMD", ""),
        ]
        if let i = sections.firstIndex(where: { $0.0 == section }) { sections[i].1 = body }
        var text = sections.map { "===\($0.0)===\n\($0.1)" }.joined(separator: "\n")
        if end { text += "\n===END===\n" }
        return text
    }

    @Test func ubuntuFullLeeTodasLasSecciones() throws {
        let raw = try CollectorParser.parse(fixture("ubuntu2404-full"))

        #expect(raw.cpu == RawSample.CPUTimes(user: 1958, nice: 0, system: 735, idle: 53871, iowait: 377, irq: 0, softirq: 136, steal: 0))
        #expect(raw.load == LoadAverage(one: 0.66, five: 0.30, fifteen: 0.10))
        #expect(raw.memory == RawSample.Memory(totalBytes: 5_294_280 * 1024, availableBytes: 4_579_200 * 1024,
                                               swapTotalBytes: 1_048_572 * 1024, swapFreeBytes: 1_048_572 * 1024))
        #expect(raw.memory.usedBytes == (5_294_280 - 4_579_200) * 1024)
        #expect(raw.disks == [DiskUsage(mountPoint: "/etc/hosts", usedBytes: 46_252_359_680, totalBytes: 142_599_462_912, availableBytes: 89_028_935_680)])
        #expect(raw.interfaces == [RawSample.Interface(name: "tunl0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "gre0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "gretap0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "erspan0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "ip_vti0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "ip6_vti0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "sit0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "ip6tnl0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "ip6gre0", rxBytes: 0, txBytes: 0),
                                   RawSample.Interface(name: "eth0", rxBytes: 872, txBytes: 126)])
        #expect(raw.uptime == 115.11)
        #expect(raw.osName == "Ubuntu 24.04.5 LTS")
        #expect(raw.containers == [
            ContainerInfo(id: "1669f6f1b341", name: "backup", image: "alpine:3.20", state: .exited),
            ContainerInfo(id: "9e9611bc0816", name: "migrate", image: "alpine:3.20", state: .created),
            ContainerInfo(id: "d833c5579643", name: "cache", image: "redis:7-alpine", state: .running,
                          cpuPercent: 0.97, memoryBytes: UInt64(9.477 * 1_048_576), ports: ["6379/tcp"]),
            ContainerInfo(id: "c4e921837173", name: "web", image: "nginx:alpine", state: .running,
                          cpuPercent: 0, memoryBytes: UInt64(5.379 * 1_048_576), ports: ["80/tcp"]),
        ])
        #expect(raw.services == [
            ServiceInfo(name: "docker", state: .inactive),
            ServiceInfo(name: "ssh", state: .inactive),
            ServiceInfo(name: "fail2ban", state: .inactive),
            ServiceInfo(name: "ufw", state: .inactive),
            ServiceInfo(name: "cron", state: .active),
            ServiceInfo(name: "backup-job", state: .failed),
        ])
    }

    @Test func debianLightSinDockerNiStats() throws {
        let raw = try CollectorParser.parse(fixture("debian12-light"))

        #expect(raw.osName == "Debian GNU/Linux 12 (bookworm)")
        #expect(raw.containers == nil)
        #expect(raw.services == [ServiceInfo(name: "docker", state: .inactive),
                                 ServiceInfo(name: "ssh", state: .inactive),
                                 ServiceInfo(name: "cron", state: .active)])
        #expect(raw.interfaces.map(\.name).contains("eth0"))
    }

    @Test func alpineBusyboxUsaBloquesDe1024YExcluyeTmpfs() throws {
        let raw = try CollectorParser.parse(fixture("alpine-nodocker"))

        #expect(raw.osName == "Alpine Linux v3.20")
        #expect(raw.containers == nil)
        #expect(raw.services.isEmpty)
        #expect(raw.disks.map(\.mountPoint) == ["/etc/resolv.conf", "/etc/hostname", "/etc/hosts"])
        #expect(raw.disks.first == DiskUsage(mountPoint: "/etc/resolv.conf", usedBytes: 45_181_484 * 1024, totalBytes: 139_257_288 * 1024, availableBytes: 86_929_156 * 1024))
    }

    @Test func dockerSinPermisoEsNil() throws {
        let raw = try CollectorParser.parse(fixture("ubuntu-docker-sin-permiso"))

        #expect(raw.containers == nil)
        #expect(raw.services.allSatisfy { $0.state == .unknown })
    }

    @Test func dockerDisponibleSinContenedoresEsVacio() throws {
        let raw = try CollectorParser.parse(minimal(replacing: "DOCKER", with: "available"))
        #expect(raw.containers == [])
    }

    @Test func dockerQueNoRespondeQuedaMarcadoComoTimeout() throws {
        let raw = try CollectorParser.parse(minimal(replacing: "DOCKER", with: "timeout"))

        #expect(raw.containers == nil)
        #expect(raw.dockerTimedOut)
    }

    @Test func dockerSinMarcadorDeTimeoutNoQuedaColgado() throws {
        #expect(try CollectorParser.parse(minimal()).dockerTimedOut == false)
        #expect(try CollectorParser.parse(minimal(replacing: "DOCKER", with: "available")).dockerTimedOut == false)
    }

    @Test func seccionesOpcionalesVaciasNoFallan() throws {
        let raw = try CollectorParser.parse(minimal())

        #expect(raw.disks.isEmpty)
        #expect(raw.interfaces.isEmpty)
        #expect(raw.osName == nil)
        #expect(raw.containers == nil)
        #expect(raw.services.isEmpty)
        #expect(raw.uptime == 10.5)
        #expect(raw.memory.usedBytes == 600 * 1024)
        #expect(raw.memory.swapUsedBytes == 50 * 1024)
    }

    @Test func salidaTruncadaEsError() {
        #expect(throws: ParseError.truncated) {
            try CollectorParser.parse(minimal(end: false))
        }
    }

    @Test func sinCPUEsError() {
        #expect(throws: ParseError.missing("STAT")) {
            try CollectorParser.parse(minimal(replacing: "STAT", with: ""))
        }
    }

    @Test func sinMemoriaEsError() {
        #expect(throws: ParseError.missing("MEMINFO")) {
            try CollectorParser.parse(minimal(replacing: "MEMINFO", with: ""))
        }
    }

    @Test func redExcluyeInterfacesVirtuales() throws {
        let netdev = """
        Inter-|   Receive                                                |  Transmit
         face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
            lo: 500 1 0 0 0 0 0 0 500 1 0 0 0 0 0 0
          eth0:1000 1 0 0 0 0 0 0 2000 1 0 0 0 0 0 0
        docker0: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0
        veth12ab: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0
        br-3f2a: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0
          ens3: 30 1 0 0 0 0 0 0 40 1 0 0 0 0 0 0
        """
        let raw = try CollectorParser.parse(minimal(replacing: "NETDEV", with: netdev))
        #expect(raw.interfaces == [RawSample.Interface(name: "eth0", rxBytes: 1000, txBytes: 2000),
                                   RawSample.Interface(name: "ens3", rxBytes: 30, txBytes: 40)])
    }

    @Test func discosExcluyenVirtualesYBootEfi() throws {
        let df = """
        Filesystem     1-blocks   Used Available Capacity Mounted on
        /dev/sda1      1000       250  750       25% /
        tmpfs          10         0    10        0% /run
        devtmpfs       10         0    10        0% /dev
        overlay        1000       250  750       25% /var/lib/docker/overlay2/abc/merged
        /dev/sda15     100        6    94        6% /boot/efi
        /dev/sdb1      2000       1000 1000      50% /mnt/datos con espacio
        """
        let raw = try CollectorParser.parse(minimal(replacing: "DF", with: df))
        #expect(raw.disks == [DiskUsage(mountPoint: "/", usedBytes: 250, totalBytes: 1000, availableBytes: 750),
                              DiskUsage(mountPoint: "/mnt/datos con espacio", usedBytes: 1000, totalBytes: 2000, availableBytes: 1000)])
    }

    @Test func discoConBloquesReservadosUsaLoDisponibleComoDf() throws {
        let df = """
        Filesystem     1-blocks   Used Available Capacity Mounted on
        /dev/sda1      1000       850  100       90% /
        """
        let disk = try #require(try CollectorParser.parse(minimal(replacing: "DF", with: df)).disks.first)

        #expect(disk.freeBytes == 100)
        #expect((disk.percent * 100).rounded() / 100 == 89.47)
    }

    @Test func discoSinDisponibleCalculaLibreSobreElTotal() {
        let disk = DiskUsage(mountPoint: "/", usedBytes: 250, totalBytes: 1000)

        #expect(disk.freeBytes == 750)
        #expect(disk.percent == 25)
    }

    @Test(arguments: [
        ("running", "Up 3 hours", ContainerInfo.State.running),
        ("restarting", "Restarting (1) 5 seconds ago", .restarting),
        ("paused", "Up 2 hours (Paused)", .paused),
        ("dead", "Dead", .dead),
        ("removing", "Removal In Progress", .unknown),
        ("", "Exited (0) 2 days ago", .exited),
        ("", "Up 5 minutes", .running),
        ("", "Created", .created),
    ])
    func estadoDeDocker(state: String, status: String, expected: ContainerInfo.State) throws {
        let line = #"{"ID":"abc","Names":"app","Image":"img","State":"\#(state)","Status":"\#(status)"}"#
        let raw = try CollectorParser.parse(minimal(replacing: "DOCKER", with: "available\n" + line))
        #expect(raw.containers?.first?.state == expected)
    }

    @Test(arguments: [
        ("512B / 1GiB", UInt64(512)),
        ("38.2MiB / 7.6GiB", UInt64(38.2 * 1_048_576)),
        ("1.5GiB / 7.6GiB", UInt64(1.5 * 1_073_741_824)),
        ("2KiB / 1GiB", UInt64(2048)),
        ("3MB / 1GB", UInt64(3_000_000)),
        ("1.2kB / 1GB", UInt64(1200)),
    ])
    func memoriaDeDockerStatsABytes(usage: String, expected: UInt64) {
        #expect(CollectorParser.bytes(fromDockerSize: usage) == expected)
    }

    @Test func statsSeAsocianPorNombreSiNoCoincideElID() throws {
        let ps = #"{"ID":"aaa111","Names":"api","Image":"img","State":"running","Status":"Up"}"#
        let stats = #"{"ID":"zzz","Name":"api","CPUPerc":"12.50%","MemUsage":"1MiB / 2GiB"}"#
        let text = minimal(replacing: "DOCKER", with: "available\n" + ps)
            .replacingOccurrences(of: "===DOCKERSTATS===\n", with: "===DOCKERSTATS===\n\(stats)")
        let raw = try CollectorParser.parse(text)
        #expect(raw.containers?.first?.cpuPercent == 12.5)
        #expect(raw.containers?.first?.memoryBytes == 1_048_576)
    }

    @Test func lineaDeDockerInvalidaSeIgnora() throws {
        let raw = try CollectorParser.parse(minimal(replacing: "DOCKER", with: "available\nno es json\n{\"ID\":\"x\"}"))
        #expect(raw.containers == [])
    }

    @Test(arguments: [
        ("active", ServiceInfo.State.active), ("inactive", .inactive), ("failed", .failed),
        ("activating", .activating), ("reloading", .active), ("deactivating", .unknown), ("unknown", .unknown),
    ])
    func estadoDeServicio(text: String, expected: ServiceInfo.State) throws {
        let raw = try CollectorParser.parse(minimal(replacing: "SYSTEMD", with: "nginx \(text)"))
        #expect(raw.services == [ServiceInfo(name: "nginx", state: expected)])
    }

    @Test func unidadFallidaYaPedidaNoSeDuplica() throws {
        let systemd = "nginx failed\nnginx.service loaded failed failed A high performance web server\nworker@2.service loaded failed failed Worker"
        let raw = try CollectorParser.parse(minimal(replacing: "SYSTEMD", with: systemd))
        #expect(raw.services == [ServiceInfo(name: "nginx", state: .failed), ServiceInfo(name: "worker@2", state: .failed)])
    }

    @Test func osSinComillas() throws {
        let raw = try CollectorParser.parse(minimal(replacing: "OS", with: "PRETTY_NAME=Arch Linux"))
        #expect(raw.osName == "Arch Linux")
    }

    @Test func procesosConProcpsEnModoFull() throws {
        let raw = try CollectorParser.parse(fixture("debian12-procesos-full"))
        #expect(raw.processes == [
            ProcessUsage(pid: 190, name: "yes", cpuPercent: 100, memoryPercent: 0),
            ProcessUsage(pid: 201, name: "ps", cpuPercent: 0, memoryPercent: 0),
            ProcessUsage(pid: 193, name: "sh", cpuPercent: 0, memoryPercent: 0),
            ProcessUsage(pid: 1, name: "sh", cpuPercent: 0, memoryPercent: 0),
            ProcessUsage(pid: 191, name: "sleep", cpuPercent: 0, memoryPercent: 0),
            ProcessUsage(pid: 202, name: "head", cpuPercent: 0, memoryPercent: 0),
        ])
    }

    @Test func procesosConBusyboxQuedanVaciosSinFallar() throws {
        let raw = try CollectorParser.parse(fixture("alpine-busybox-full"))
        #expect(raw.processes == [])
        #expect(raw.osName == "Alpine Linux v3.20")
    }

    @Test func modoLightNoTraeProcesos() throws {
        #expect(try CollectorParser.parse(fixture("debian12-light")).processes == nil)
        #expect(try CollectorParser.parse(minimal()).processes == nil)
    }

    @Test func procesosConNombreConEspaciosYLineasInvalidas() throws {
        let body = """
            ===PROCESSES===
              812 12.5  3.1 tmux: server
            ps: unrecognized option: sort=-pcpu,-pmem
            BusyBox v1.36.1 multi-call binary.
               77  0.4 21.7 postgres
            """
        let raw = try CollectorParser.parse(minimal().replacingOccurrences(of: "===END===", with: body + "\n===END==="))
        #expect(raw.processes == [
            ProcessUsage(pid: 812, name: "tmux: server", cpuPercent: 12.5, memoryPercent: 3.1),
            ProcessUsage(pid: 77, name: "postgres", cpuPercent: 0.4, memoryPercent: 21.7),
        ])
    }

    @Test func reiniciosSeAsocianAlContenedorPorID() throws {
        let docker = """
            available
            {"ID":"c4e921837173","Names":"web","Image":"nginx:alpine","State":"running","Status":"Up 2 seconds"}
            {"ID":"d833c5579643","Names":"cache","Image":"redis:7-alpine","State":"running","Status":"Up 1 hour"}
            {"ID":"1669f6f1b341","Names":"backup","Image":"alpine:3.20","State":"exited","Status":"Exited (1)"}
            """
        let restarts = """
            c4e921837173730029be96f28aab5c7092b505f9317f303bc2d5daa311579131 7
            d833c55796430eaab35b81c255c01da1dd73d9eae7f6d439dd66f1fa1f515db6 0
            basura
            """
        let text = minimal(replacing: "DOCKER", with: docker)
            .replacingOccurrences(of: "===END===", with: "===DOCKERRESTARTS===\n\(restarts)\n===END===")
        let raw = try CollectorParser.parse(text)
        #expect(raw.containers?.map(\.restartCount) == [7, 0, nil])
    }

    @Test func sinSeccionDeReiniciosElContadorEsNil() throws {
        let raw = try CollectorParser.parse(fixture("ubuntu2404-full"))
        #expect(raw.containers?.allSatisfy { $0.restartCount == nil } == true)
    }
}
