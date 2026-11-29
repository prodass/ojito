import Foundation
import Testing
@testable import OjitoCore

@Suite("CPU actual de los procesos")
struct ParsingProcessCPUTests {
    typealias Tick = RawSample.ProcessTicks.Entry

    let server = UUID()
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let fallback = [ProcessUsage(pid: 812, name: "node", cpuPercent: 37.5, memoryPercent: 10)]

    func sample(total: UInt64?, _ entries: [Tick], processes: [ProcessUsage]? = nil) -> RawSample {
        RawSample(cpu: .zero, load: LoadAverage(one: 0, five: 0, fifteen: 0), memory: .zero, disks: [], interfaces: [],
                  uptime: 0, osName: nil, containers: nil, services: [], processes: processes ?? fallback,
                  sections: [.processes],
                  processTicks: total.map { RawSample.ProcessTicks(cpuTotal: $0, entries: entries) })
    }

    func tick(_ pid: Int, _ name: String = "proc", start: UInt64 = 100, ticks: UInt64, memory: Double = 1) -> Tick {
        Tick(pid: pid, name: name, startTime: start, ticks: ticks, memoryPercent: memory)
    }

    @Test func parserLeeTotalesYProcesosConCommRaro() throws {
        let body = """
            ===PROCESSES===
            T 10000 2048000 4096
            P 1 2 200 3000 systemd
            P 812 5000 5500 51200 node
            P 4242 77000 42 256 my (app) x)
            P 13 9 x 1 roto
            P 14 9 1
              812 37.5 10.0 node
            ===END===
            """
        let raw = try CollectorParser.parse(body)

        let ticks = try #require(raw.processTicks)
        #expect(ticks.cpuTotal == 10000)
        #expect(ticks.entries.map(\.pid) == [1, 812, 4242])
        #expect(ticks.entries[1] == Tick(pid: 812, name: "node", startTime: 5000, ticks: 5500, memoryPercent: 10))
        #expect(ticks.entries[2].name == "my (app) x)")
        #expect(raw.processes == fallback)
    }

    @Test func parserSinLineaDeTotalesNoTraeTicks() throws {
        let raw = try CollectorParser.parse("===PROCESSES===\n  812 37.5 10.0 node\n===END===\n")

        #expect(raw.processTicks == nil)
        #expect(raw.processes == fallback)
    }

    @Test func primeraMuestraUsaElPcpuDePs() async {
        let snap = await DeltaCalculator().snapshot(from: sample(total: 10000, [tick(812, ticks: 5500)]),
                                                    serverID: server, at: t0)

        #expect(snap.processes == fallback)
    }

    @Test func picoActualDeUnProcesoViejoSubeArriba() async {
        let calc = DeltaCalculator()
        let before = [tick(1, "systemd", ticks: 900_000, memory: 0.5), tick(812, "node", ticks: 10, memory: 10)]
        let after = [tick(1, "systemd", ticks: 900_010, memory: 0.5), tick(812, "node", ticks: 510, memory: 10)]
        _ = await calc.snapshot(from: sample(total: 100_000, before), serverID: server, at: t0)

        let snap = await calc.snapshot(from: sample(total: 101_000, after), serverID: server, at: t0 + 10)

        #expect(snap.processes == [
            ProcessUsage(pid: 812, name: "node", cpuPercent: 50, memoryPercent: 10),
            ProcessUsage(pid: 1, name: "systemd", cpuPercent: 1, memoryPercent: 0.5),
        ])
    }

    @Test func pidQueDesapareceSeOlvida() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: sample(total: 1000, [tick(50, ticks: 400), tick(60, ticks: 0)]), serverID: server, at: t0)
        let gone = await calc.snapshot(from: sample(total: 2000, [tick(60, ticks: 0)]), serverID: server, at: t0 + 10)

        let back = await calc.snapshot(from: sample(total: 3000, [tick(50, ticks: 450), tick(60, ticks: 0)]),
                                       serverID: server, at: t0 + 20)

        #expect(gone.processes?.map(\.pid) == [60])
        #expect(back.processes?.first == ProcessUsage(pid: 50, name: "proc", cpuPercent: 45, memoryPercent: 1))
    }

    @Test func pidReutilizadoNoHeredaElDelta() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: sample(total: 1000, [tick(70, "viejo", start: 100, ticks: 900)]), serverID: server, at: t0)

        let snap = await calc.snapshot(from: sample(total: 2000, [tick(70, "nuevo", start: 5000, ticks: 30)]),
                                       serverID: server, at: t0 + 10)

        #expect(snap.processes == [ProcessUsage(pid: 70, name: "nuevo", cpuPercent: 3, memoryPercent: 1)])
    }

    @Test func eligeElTopDiezPorCPUYDespuesPorRAM() async {
        let calc = DeltaCalculator()
        let idle = (1...12).map { tick($0, ticks: 0, memory: Double($0)) }
        _ = await calc.snapshot(from: sample(total: 1000, idle + [tick(99, ticks: 0)]), serverID: server, at: t0)

        let snap = await calc.snapshot(from: sample(total: 2000, idle + [tick(99, ticks: 100)]), serverID: server, at: t0 + 10)

        #expect(snap.processes?.map(\.pid) == [99, 12, 11, 10, 9, 8, 7, 6, 5, 4])
    }

    @Test func sinTicksCaeAlPsYReiniciaElDelta() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: sample(total: 1000, [tick(812, ticks: 100)]), serverID: server, at: t0)
        let busybox = await calc.snapshot(from: sample(total: nil, []), serverID: server, at: t0 + 10)

        let again = await calc.snapshot(from: sample(total: 3000, [tick(812, ticks: 300)]), serverID: server, at: t0 + 20)

        #expect(busybox.processes == fallback)
        #expect(again.processes == fallback)
    }

    @Test func totalQueNoAvanzaUsaElPs() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: sample(total: 1000, [tick(812, ticks: 100)]), serverID: server, at: t0)

        let snap = await calc.snapshot(from: sample(total: 1000, [tick(812, ticks: 100)]), serverID: server, at: t0 + 10)

        #expect(snap.processes == fallback)
    }

    @Test func forgetBorraLaMuestraDeProcesos() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: sample(total: 1000, [tick(812, ticks: 100)]), serverID: server, at: t0)
        await calc.forget(server)

        let snap = await calc.snapshot(from: sample(total: 2000, [tick(812, ticks: 600)]), serverID: server, at: t0 + 10)

        #expect(snap.processes == fallback)
    }

    @Test func pollSinProcesosNoTocaLaMuestraAnterior() async {
        let calc = DeltaCalculator()
        _ = await calc.snapshot(from: sample(total: 1000, [tick(812, ticks: 100)]), serverID: server, at: t0)
        var core = sample(total: nil, [], processes: nil)
        core.sections = [.core]
        core.processes = nil
        let light = await calc.snapshot(from: core, serverID: server, at: t0 + 5)

        let snap = await calc.snapshot(from: sample(total: 2000, [tick(812, ticks: 600)]), serverID: server, at: t0 + 10)

        #expect(light.processes == nil)
        #expect(snap.processes?.first?.cpuPercent == 50)
    }
}
