import Foundation
import Testing
@testable import OjitoCore

@Suite("MonitorPreferences")
struct PersistenceMonitorPreferencesTests {
    @Test func unJSONViejoConIntervalosSigueDecodificandoLosUmbrales() throws {
        var thresholds = Thresholds.default
        thresholds.cpuPercent = 75
        thresholds.diskPercent = 80
        let current = try JSONEncoder().encode(MonitorPreferences(thresholds: thresholds))
        var stored = try #require(try JSONSerialization.jsonObject(with: current) as? [String: Any])
        stored["fastSeconds"] = 2
        stored["slowSeconds"] = 10
        let old = try JSONSerialization.data(withJSONObject: stored)

        #expect(MonitorPreferences.decoded(from: old) == MonitorPreferences(thresholds: thresholds))
    }

    @Test func sinDatosOConDatosRotosUsaLosValoresPorDefecto() {
        #expect(MonitorPreferences.decoded(from: nil) == MonitorPreferences())
        #expect(MonitorPreferences.decoded(from: Data("{".utf8)) == MonitorPreferences())
    }

    @Test func loGuardadoYaNoLlevaIntervalos() throws {
        let data = try JSONEncoder().encode(MonitorPreferences())
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["thresholds"])
    }
}
