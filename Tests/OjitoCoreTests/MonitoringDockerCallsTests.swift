import Foundation
import Testing
@testable import OjitoCore

@Suite("Llamadas a dockerd según el planificador")
struct MonitoringDockerCallsTests {
    static func llamadasPorMinuto(cgroupsLegibles: Bool, minutos: Int = 30) -> Double {
        var planner = PollPlanner()
        let interest = ServerInterest(level: .focused, visibleSections: Set(MetricSection.allCases))
        let inicio = Date(timeIntervalSince1970: 0)
        var llamadas = 0
        for segundo in 0..<(minutos * 60) {
            let ahora = inicio + TimeInterval(segundo)
            let secciones = planner.due(at: ahora, for: interest)
            guard !secciones.isEmpty else { continue }
            if secciones.contains(.docker) { llamadas += 1 }
            if secciones.contains(.restarts) { llamadas += 1 }
            if secciones.contains(.stats), !cgroupsLegibles { llamadas += 1 }
            planner.markPolled(secciones, at: ahora, for: interest)
        }
        return Double(llamadas) / Double(minutos)
    }

    @Test func conCgroupsLegiblesElServidorEnfocadoNoPasaDeOchoPorMinuto() {
        let conCgroups = Self.llamadasPorMinuto(cgroupsLegibles: true)
        let conDockerStats = Self.llamadasPorMinuto(cgroupsLegibles: false)

        #expect(conCgroups <= 8)
        #expect(conCgroups < 7)
        #expect(conDockerStats > 12)
    }
}
