import Foundation
import Testing
@testable import OjitoCore

@Suite("AgentAnswer")
struct AgentsAnswerTests {
    @Test func parseaElJSONDelFormatoFijo() {
        let text = #"{"findings":[{"finding":"CPU alta","evidence":"92 % sostenido","action":"Revisá el proceso java","risk":"high"}]}"#

        #expect(AgentAnswer.parse(text) == .findings([
            AgentFinding(finding: "CPU alta", evidence: "92 % sostenido", action: "Revisá el proceso java", risk: .high),
        ]))
    }

    @Test func toleraUnBloqueDeCodigoAlrededor() {
        let text = "Acá va:\n```json\n{\"findings\":[{\"finding\":\"a\",\"evidence\":\"b\",\"action\":\"c\",\"risk\":\"low\"}]}\n```"

        #expect(AgentAnswer.parse(text) == .findings([AgentFinding(finding: "a", evidence: "b", action: "c", risk: .low)]))
    }

    @Test func unRiesgoDesconocidoQuedaComoMedio() {
        let text = #"{"findings":[{"finding":"a","evidence":"b","action":"c","risk":"altísimo"}]}"#

        #expect(AgentAnswer.parse(text) == .findings([AgentFinding(finding: "a", evidence: "b", action: "c", risk: .medium)]))
    }

    @Test func siNoParseaDevuelveElTextoTalCual() {
        #expect(AgentAnswer.parse("  Todo bien, nada que hacer.  ") == .text("Todo bien, nada que hacer."))
        #expect(AgentAnswer.parse(#"{"findings":[]}"#) == .text(#"{"findings":[]}"#))
        #expect(AgentAnswer.parse(#"{"otra":"cosa"}"#) == .text(#"{"otra":"cosa"}"#))
    }
}

@Suite("AgentPreferences")
struct AgentsPreferencesTests {
    @Test func porDefectoNingunServidorEstaHabilitado() {
        let preferences = AgentPreferences()

        #expect(preferences.isEnabled(UUID()) == false)
        #expect(preferences.claudePath == nil)
        #expect(preferences.acceptedDisclosure == false)
    }

    @Test func elOptInEsPorServidor() {
        let first = UUID()
        let second = UUID()
        var preferences = AgentPreferences()

        preferences.setEnabled(true, for: first)

        #expect(preferences.isEnabled(first))
        #expect(!preferences.isEnabled(second))
        preferences.setEnabled(false, for: first)
        #expect(!preferences.isEnabled(first))
    }

    @Test func seGuardaYSeRecuperaAparte() throws {
        let suite = "ojito-agent-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = AgentPreferences()
        preferences.setEnabled(true, for: UUID())
        preferences.claudePath = "/opt/claude"
        preferences.acceptedDisclosure = true

        preferences.save(to: defaults)

        #expect(AgentPreferences.load(from: defaults) == preferences)
        #expect(AgentPreferences.defaultsKey != MonitorPreferences.defaultsKey)
    }

    @Test func datosRotosOIncompletosUsanLosValoresPorDefecto() {
        #expect(AgentPreferences.decoded(from: nil) == AgentPreferences())
        #expect(AgentPreferences.decoded(from: Data("{".utf8)) == AgentPreferences())
        #expect(AgentPreferences.decoded(from: Data(#"{"claudePath":"/x"}"#.utf8)).claudePath == "/x")
    }

    @Test func losLogsDelOperadorEstanApagadosPorDefecto() throws {
        #expect(AgentPreferences().allowsLogs == false)
        let legacy = Data(#"{"enabledServers":[],"acceptedDisclosure":true}"#.utf8)
        #expect(AgentPreferences.decoded(from: legacy).allowsLogs == false)
    }

    @Test func unAvisoAceptadoAntesDelOperadorSeVuelveAMostrar() throws {
        let legacy = Data(#"{"enabledServers":[],"acceptedDisclosure":true}"#.utf8)

        let preferences = AgentPreferences.decoded(from: legacy)

        #expect(preferences.acceptedDisclosure == false)
    }

    @Test func elAvisoActualAceptadoSeConserva() throws {
        var preferences = AgentPreferences()
        preferences.acceptedDisclosure = true
        preferences.allowsLogs = true

        let decoded = AgentPreferences.decoded(from: try JSONEncoder().encode(preferences))

        #expect(decoded.acceptedDisclosure)
        #expect(decoded.allowsLogs)
    }
}
