import Foundation
import Testing
@testable import OjitoCore

@Suite("DeltaCalculator")
struct ParsingDeltaCalculatorTests {
    let server = UUID()
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func raw(cpu: RawSample.CPUTimes, rx: UInt64 = 0, tx: UInt64 = 0, uptime: TimeInterval = 1000) -> RawSample {
        RawSample(
            cpu: cpu,
            load: LoadAverage(one: 1, five: 2, fifteen: 3),
            memory: RawSample.Memory(totalBytes: 1000, availableBytes: 250, swapTotalBytes: 100, swapFreeBytes: 40),
            disks: [DiskUsage(mountPoint: "/", usedBytes: 1, totalBytes: 2)],
            interfaces: [RawSample.Interface(name: "eth0", rxBytes: rx, txBytes: tx)],
            uptime: uptime,
            osName: "Debian",
            containers: nil,
            services: [ServiceInfo(name: "ssh", state: .active)])
    }

    func cpu(busy: UInt64, idle: UInt64, iowait: UInt64 = 0) -> RawSample.CPUTimes {
        RawSample.CPUTimes(user: busy, nice: 0, system: 0, idle: idle, iowait: iowait, irq: 0, softirq: 0, steal: 0)
    }

    @Test func primerPollDevuelveCPUYRedEnNil() async {
        let calc = DeltaCalculator()
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 100, idle: 900)), serverID: server, at: t0)

        #expect(snap.cpuPercent == nil)
        #expect(snap.network == nil)
        #expect(snap.serverID == server)
        #expect(snap.timestamp == t0)
        #expect(snap.memory == MemoryUsage(usedBytes: 750, totalBytes: 1000))
        #expect(snap.swap == MemoryUsage(usedBytes: 60, totalBytes: 100))
        #expect(snap.load == LoadAverage(one: 1, five: 2, fifteen: 3))
        #expect(snap.disks == [DiskUsage(mountPoint: "/", usedBytes: 1, totalBytes: 2)])
        #expect(snap.uptime == 1000)
        #expect(snap.osName == "Debian")
        #expect(snap.containers == nil)
        #expect(snap.processes == nil)
        #expect(snap.services == [ServiceInfo(name: "ssh", state: .active)])
        #expect(snap.dockerTimedOut == false)
    }

    @Test func dockerColgadoPasaAlSnapshot() async {
        var sample = raw(cpu: cpu(busy: 100, idle: 900))
        sample.dockerTimedOut = true

        let snap = await DeltaCalculator().snapshot(from: sample, serverID: server, at: t0)

        #expect(snap.containers == nil)
        #expect(snap.dockerTimedOut)
    }

    @Test func procesosPasanAlSnapshot() async {
        let calc = DeltaCalculator()
        var sample = raw(cpu: cpu(busy: 100, idle: 900))
        sample.processes = [ProcessUsage(pid: 812, name: "node", cpuPercent: 12.5, memoryPercent: 3.1)]
        let snap = await calc.snapshot(from: sample, serverID: server, at: t0)
        #expect(snap.processes == sample.processes)
    }

    @Test func segundoPollCalculaCPUSinContarIdleNiIowait() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 100, idle: 800, iowait: 100)), serverID: server, at: t0)
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 130, idle: 850, iowait: 120)), serverID: server, at: t0 + 2)

        #expect(snap.cpuPercent == 30)
    }

    @Test func segundoPollDesglosaRoboYEsperaDeDisco() async {
        let calc = DeltaCalculator()
        let before = RawSample.CPUTimes(user: 100, nice: 0, system: 0, idle: 800, iowait: 50, irq: 0, softirq: 0, steal: 50)
        let after = RawSample.CPUTimes(user: 150, nice: 0, system: 0, idle: 820, iowait: 60, irq: 0, softirq: 0, steal: 70)
        _ = await calc.snapshot(from: raw(cpu: before), serverID: server, at: t0)
        let snap = await calc.snapshot(from: raw(cpu: after), serverID: server, at: t0 + 2)

        #expect(snap.cpuPercent == 70)
        #expect(snap.cpuBreakdown == CPUBreakdown(stealPercent: 20, iowaitPercent: 10))
    }

    @Test func primerPollNoTieneDesgloseDeCPU() async {
        let calc = DeltaCalculator()
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 100, idle: 900)), serverID: server, at: t0)

        #expect(snap.cpuBreakdown == nil)
    }

    @Test func fusionarConservaElDesgloseSoloSiLlegaCore() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 100, idle: 900)), serverID: server, at: t0)
        let base = await calc.snapshot(from: raw(cpu: cpu(busy: 150, idle: 940, iowait: 10)), serverID: server, at: t0 + 2)
        var diskOnly = base
        diskOnly.cpuBreakdown = nil
        diskOnly.sectionDates = [.disk: t0 + 3]

        #expect(base.cpuBreakdown == CPUBreakdown(stealPercent: 0, iowaitPercent: 10))
        #expect(base.merging(diskOnly).cpuBreakdown == base.cpuBreakdown)
        var coreUpdate = base
        coreUpdate.cpuBreakdown = CPUBreakdown(stealPercent: 5, iowaitPercent: 0)
        #expect(base.merging(coreUpdate).cpuBreakdown == CPUBreakdown(stealPercent: 5, iowaitPercent: 0))
    }

    @Test func segundoPollCalculaBytesPorSegundo() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 100), rx: 1000, tx: 500), serverID: server, at: t0)
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 200), rx: 5000, tx: 1500, uptime: 1002), serverID: server, at: t0 + 2)

        #expect(snap.network == NetworkRate(rxBytesPerSecond: 2000, txBytesPerSecond: 500))
        #expect(snap.cpuPercent == 0)
    }

    @Test func redSumaSoloInterfacesPresentesEnAmbasMuestras() async {
        let calc = DeltaCalculator()
        var first = raw(cpu: cpu(busy: 0, idle: 100), rx: 100, tx: 100)
        first.interfaces.append(RawSample.Interface(name: "wg0", rxBytes: 0, txBytes: 0))
        var second = raw(cpu: cpu(busy: 0, idle: 200), rx: 300, tx: 100, uptime: 1001)
        second.interfaces.append(RawSample.Interface(name: "wg0", rxBytes: 100, txBytes: 50))
        second.interfaces.append(RawSample.Interface(name: "ens4", rxBytes: 9999, txBytes: 9999))
        _ = await calc.snapshot(from: first, serverID: server, at: t0)
        let snap = await calc.snapshot(from: second, serverID: server, at: t0 + 1)

        #expect(snap.network == NetworkRate(rxBytesPerSecond: 300, txBytesPerSecond: 50))
    }

    @Test func contadoresQueBajanReseteanComoReboot() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 5000, idle: 9000), rx: 9000, tx: 9000), serverID: server, at: t0)
        let afterReboot = await calc.snapshot(from: raw(cpu: cpu(busy: 10, idle: 90), rx: 10, tx: 10, uptime: 5), serverID: server, at: t0 + 2)
        let next = await calc.snapshot(from: raw(cpu: cpu(busy: 20, idle: 180), rx: 30, tx: 20, uptime: 7), serverID: server, at: t0 + 4)

        #expect(afterReboot.cpuPercent == nil)
        #expect(afterReboot.network == nil)
        #expect(next.cpuPercent.map { ($0 * 1000).rounded() / 1000 } == 10)
        #expect(next.network == NetworkRate(rxBytesPerSecond: 10, txBytesPerSecond: 5))
    }

    @Test func rebootNoDetectadoPorUptimeNoDesbordaLaCPU() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 1_000_000, idle: 80_000), rx: 1000, uptime: 3600), serverID: server, at: t0)
        let afterSleep = await calc.snapshot(
            from: raw(cpu: cpu(busy: 5_000, idle: 8_600_000), rx: 9000, uptime: 21_600), serverID: server, at: t0 + 8 * 3600)
        let next = await calc.snapshot(
            from: raw(cpu: cpu(busy: 5_050, idle: 8_600_150), rx: 9200, uptime: 21_602), serverID: server, at: t0 + 8 * 3600 + 2)

        #expect(afterSleep.cpuPercent == nil)
        #expect(afterSleep.network == nil)
        #expect(next.cpuPercent == 25)
        #expect(next.network == NetworkRate(rxBytesPerSecond: 100, txBytesPerSecond: 0))
    }

    @Test func tasaDeRedUsaElUptimeDelServidorComoBaseDeTiempo() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 100), rx: 0, uptime: 1000), serverID: server, at: t0)
        let full = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 200), rx: 1000, uptime: 1001), serverID: server, at: t0 + 3.5)

        #expect(full.network == NetworkRate(rxBytesPerSecond: 1000, txBytesPerSecond: 0))
    }

    @Test func tiempoQueNoAvanzaNoCalculaRed() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 100), rx: 0), serverID: server, at: t0)
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 200), rx: 10), serverID: server, at: t0 + 2)

        #expect(snap.network == nil)
    }

    @Test func cpuSinCambiosEsNil() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 10, idle: 100)), serverID: server, at: t0)
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 10, idle: 100)), serverID: server, at: t0 + 2)

        #expect(snap.cpuPercent == nil)
    }

    @Test func servidoresSeCalculanPorSeparado() async {
        let calc = DeltaCalculator()
        let other = UUID()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 100)), serverID: server, at: t0)
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 50, idle: 150)), serverID: other, at: t0 + 2)

        #expect(snap.cpuPercent == nil)
    }

    @Test func forgetBorraLaMuestraAnterior() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: raw(cpu: cpu(busy: 0, idle: 100)), serverID: server, at: t0)
        await calc.forget(server)
        let snap = await calc.snapshot(from: raw(cpu: cpu(busy: 50, idle: 150)), serverID: server, at: t0 + 2)

        #expect(snap.cpuPercent == nil)
    }
}
