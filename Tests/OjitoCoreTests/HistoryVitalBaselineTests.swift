import Foundation
import Testing
@testable import OjitoCore

@Suite("VitalBaseline")
struct HistoryVitalBaselineTests {
    let start = Date(timeIntervalSince1970: 6_000_000)

    func points(_ values: [Double], every step: TimeInterval = 60) -> [HistoryPoint] {
        values.enumerated().map { HistoryPoint(date: start + Double($0.offset) * step, value: $0.element) }
    }

    @Test func sinPuntosNoHayNormal() {
        #expect(VitalBaseline.normal(of: []) == nil)
    }

    @Test func conMenosDeMediaHoraNoHayNormal() {
        #expect(VitalBaseline.normal(of: points(Array(repeating: 40, count: 30))) == nil)
    }

    @Test func laNormalEsLaMedianaConCantidadImpar() {
        let values: [Double] = [10, 90, 30, 20, 50] + Array(repeating: 30, count: 26)
        #expect(VitalBaseline.normal(of: points(values)) == 30)
    }

    @Test func laNormalEsElPromedioDeLosDelMedioConCantidadPar() {
        let values = (0..<31).map(Double.init) + [100]
        #expect(VitalBaseline.normal(of: points(values)) == 15.5)
    }

    @Test func unPicoAisladoNoMueveLaNormal() {
        let values = Array(repeating: 20.0, count: 40) + [99, 98]
        #expect(VitalBaseline.normal(of: points(values)) == 20)
    }

    @Test func clasificaContraElUmbral() {
        #expect(VitalBaseline.level(of: 0, threshold: 80) == .holgado)
        #expect(VitalBaseline.level(of: 59.9, threshold: 80) == .holgado)
        #expect(VitalBaseline.level(of: 60, threshold: 80) == .exigido)
        #expect(VitalBaseline.level(of: 79.9, threshold: 80) == .exigido)
        #expect(VitalBaseline.level(of: 80, threshold: 80) == .alLimite)
        #expect(VitalBaseline.level(of: 100, threshold: 80) == .alLimite)
    }

    @Test func comparaConLaNormalConTolerancia() {
        #expect(VitalBaseline.comparison(of: 50, normal: 40, floor: 5) == .above)
        #expect(VitalBaseline.comparison(of: 44, normal: 40, floor: 5) == .usual)
        #expect(VitalBaseline.comparison(of: 36, normal: 40, floor: 5) == .usual)
        #expect(VitalBaseline.comparison(of: 30, normal: 40, floor: 5) == .below)
        #expect(VitalBaseline.comparison(of: 3, normal: 1, floor: 5) == .usual)
        #expect(VitalBaseline.comparison(of: 1_300, normal: 1_000, floor: 5) == .above)
    }
}
