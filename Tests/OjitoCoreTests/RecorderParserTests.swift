import CryptoKit
import Foundation
@testable import OjitoCore
import Testing

@Suite("Grabador: formato v1")
struct RecorderParserTests {
    @Test func leeElRecursoYCalculaElHashDelTextoExacto() throws {
        let script = try RecorderScript.load()
        let digest = SHA256.hash(data: Data(script.text.utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(script.text.hasPrefix("#!/bin/sh\n"))
        #expect(script.hash == digest)
        #expect(!RecorderScript.knownHashes.contains(script.hash))
    }

    @Test func laVersionYaInstaladaSeOfreceActualizarYNoSeVeModificada() throws {
        let current = try RecorderScript.load().hash
        let installed = [
            "9c47b7fa9e95430f6572d964e9e1f62d4308ab9db2d35c93ddf9422f2d3c857e",
            "79413a0d34710ebc4f8ab9b03cadf9c2401dbef7e05c544865a478262f49fe0c",
            "382f4920066f43bc026987a592e2a0b822ec49e481692593c18f116524060502",
        ]

        #expect(!RecorderScript.knownHashes.contains(current))
        for hash in installed {
            let header = RecorderHeader.installed(hash: hash, cronEntries: 1, full: false, usedKiB: 36)
            #expect(RecorderStatus.evaluate(header, currentHash: current, knownHashes: RecorderScript.knownHashes,
                                            lastSample: nil, observedSince: nil, at: .now) == .outdated)
        }
    }

    @Test func leeLaMuestraConTodasSusUnidades() throws {
        let line = try #require(RecorderLine.parse(try fixture()))
        #expect(line.timestamp == 1795976757)
        #expect(line.bootTime == 1793363351)
        #expect(line.cores == 2)
        #expect(line.cpu == .init(user: 9319023, nice: 90243, system: 8468571, idle: 495052135,
                                  iowait: 215535, irq: 0, softirq: 1817288, steal: 10844157))
        #expect(line.memory == .init(total: 8131468, available: 3524932, swapTotal: 0, swapFree: 0))
        #expect(line.network == .init(rx: 12091163, tx: 10180427))
        #expect(line.load == .init(one: 0.02, five: 0.07, fifteen: 0.08))
        #expect(line.pressure == .init(cpuSome: 35635618, cpuFull: 0, memorySome: 32022, memoryFull: 29527,
                                       ioSome: 1539813, ioFull: 1160043))
        #expect(line.disks == [.init(total: 100476656, used: 35466800, available: 64993472, mount: "/")])
        #expect(line.containers == [.init(cpu: 4560100, throttled: 0, memory: 325164, peakMemory: 419884,
                                        oomKills: 0, diskRead: 12644, diskWrite: 681484, networkRx: 648280,
                                        networkTx: 57327, pids: 42, name: "web-1")])
        #expect(line.processes == [.init(cpu: 6, memory: 498716, user: "999", command: "mysqld")])
    }

    @Test func recuerdaElMayorInstanteDeLasLineasRecibidasAunqueSeanInvalidasODeOtraVersion() throws {
        let good = try fixture()
        let hash = String(repeating: "a", count: 64)
        let batch = try #require(RecorderBatch.parse([
            "H \(hash) 1 0 0", "2 1900000000 formato futuro", good, "1 1850000000 truncada", "x sin instante", "R 4",
        ]))
        #expect(batch.lines.count == 1)
        #expect(batch.discardedCount == 3)
        #expect(batch.latestTimestamp == 1_900_000_000)
        #expect(RecorderBatch.parse(["H \(hash) 1 0 0", "x", "R 1"])?.latestTimestamp == nil)
    }

    @Test func conservaAusenciasYCuentaLasLineasInvalidasSinCortarElLote() throws {
        let good = try fixture()
        let optional = "1 1795976877 - - c - - - - - - - - m - - - - n - - l - - - p - - - - - -\td - - - /\tk - - - - - - - - - - web\tt - - app job"
        let hash = String(repeating: "a", count: 64)
        let section = [
            "H \(hash) 1 1 205", good, "2" + good.dropFirst(), "1 120 0 2 c 50",
            good.replacingOccurrences(of: "0.07", with: "nan"), optional, "R 9",
        ]
        let batch = try #require(RecorderBatch.parse(section))
        #expect(batch.header == .installed(hash: hash, cronEntries: 1, full: true, usedKiB: 205))
        #expect(batch.matchedCount == 9)
        #expect(batch.receivedCount == 5)
        #expect(batch.discardedCount == 3)
        #expect(batch.lines.map(\.timestamp) == [1795976757, 1795976877])
        let line = try #require(batch.lines.last)
        #expect(line.bootTime == nil)
        #expect(line.cpu.user == nil)
        #expect(line.memory.available == nil)
        #expect(line.network.tx == nil)
        #expect(line.load.five == nil)
        #expect(line.pressure.ioFull == nil)
        #expect(line.disks.first?.available == nil)
        #expect(line.containers.first?.pids == nil)
        #expect(line.processes.first?.memory == nil)
        #expect(RecorderBatch.parse(["absent"])?.header == .absent)
        #expect(RecorderBatch.parse(["absent"])?.matchedCount == 0)
        #expect(RecorderBatch.parse(["H bad -1 2 0", "R 1"]) == nil)
        #expect(RecorderBatch.parse(["H \(hash) 1 0 0", "R -1"]) == nil)
    }

    @Test func unContenedorConLaRedDelHostQuedaSinTrafico() throws {
        let good = try fixture()
        let hostNetwork = good.replacingOccurrences(of: " 648280 57327 ", with: " - - ")
        #expect(hostNetwork != good)

        let container = try #require(RecorderLine.parse(hostNetwork)?.containers.first)

        #expect(container.networkRx == nil)
        #expect(container.networkTx == nil)
        #expect(container.pids == 42)
        #expect(container.name == "web-1")
    }

    private func fixture() throws -> String {
        let url = try #require(Bundle.module.url(forResource: "recorder-v1", withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
    }
}

@Suite("Grabador: solicitud del collector")
struct RecorderCollectorTests {
    @Test func noCambiaElComandoSinGrabadorYAgrupaSusTresVariablesConEscapes() {
        let before = "env 'OJITO_SECTIONS=core,services' sh -s -- 'log'\\''s.service'"
        let query = RecorderQuery(since: 1704067199, limit: 720)
        #expect(CollectorInvocation.command(sections: [.services, .core], services: ["log's.service"]) == before)
        #expect(CollectorInvocation.command(sections: [.services, .core], services: ["log's.service"], recorder: query) == before)
        #expect(CollectorInvocation.command(sections: [.services, .core, .recorder], services: ["log's.service"], recorder: query)
                == "env 'OJITO_SECTIONS=core,services,recorder' 'OJITO_RECORDER_SINCE=1704067199' 'OJITO_RECORDER_DAY=20231231' 'OJITO_RECORDER_MAX=720' sh -s -- 'log'\\''s.service'")
        #expect(CollectorInvocation.command(sections: [.recorder], services: [])
                == "env 'OJITO_SECTIONS=recorder' 'OJITO_RECORDER_SINCE=0' 'OJITO_RECORDER_DAY=19700101' 'OJITO_RECORDER_MAX=30' sh -s --")
    }

    @Test func tieneCadenciaDeDosMinutosSinPedirFoco() {
        for level in [InterestLevel.immersive, .focused, .visible, .hidden] {
            #expect(PollCadences.default.cadence(of: .recorder, for: ServerInterest(level: level)) == .seconds(120))
        }
        #expect(!PollCadences.onDemand.contains(.recorder))
    }
}
