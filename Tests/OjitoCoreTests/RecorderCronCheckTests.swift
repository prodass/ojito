import Foundation
import Testing
@testable import OjitoCore

@Suite("Grabador: consulta del cron a pedido")
struct RecorderCronCheckTests {
    @Test func laInvocacionPideElCronSoloCuandoSeLoSolicita() {
        let pide = CollectorInvocation.command(sections: [.recorder], services: [], recorder: .init(since: 5, limit: 30, checksCron: true))
        let noPide = CollectorInvocation.command(sections: [.recorder], services: [], recorder: .init(since: 5, limit: 30))
        #expect(pide.contains("'OJITO_RECORDER_CRON=1'"))
        #expect(!noPide.contains("CRON"))
        #expect(!CollectorInvocation.command(sections: [.core], services: [], recorder: .init(checksCron: true)).contains("CRON"))
    }

    @Test func unaCabeceraSinConsultarElCronNoTraeCantidad() {
        let hash = String(repeating: "a", count: 64)
        #expect(RecorderHeader.parse("H \(hash) - 0 25") == .installed(hash: hash, cronEntries: nil, full: false, usedKiB: 25))
        #expect(RecorderHeader.parse("H \(hash) 2 0 25") == .installed(hash: hash, cronEntries: 2, full: false, usedKiB: 25))
        #expect(RecorderHeader.parse("H \(hash) -1 0 25") == nil)
        #expect(RecorderHeader.parse("H \(hash) x 0 25") == nil)
    }

    @Test func sinCantidadDelCronElEstadoNoInventaQueFalta() {
        let hash = String(repeating: "b", count: 64)
        let status = RecorderStatus.evaluate(.installed(hash: hash, cronEntries: nil, full: false, usedKiB: 3), currentHash: hash,
                                             knownHashes: [], lastSample: nil, observedSince: nil, at: .now)
        #expect(status == .installed(usedKiB: 3, lastSample: nil))
    }
}
