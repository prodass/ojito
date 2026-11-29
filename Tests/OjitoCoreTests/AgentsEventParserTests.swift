import Foundation
import Testing
@testable import OjitoCore

@Suite("AgentEventParser")
struct AgentsEventParserTests {
    @Test func leeElInitAislado() throws {
        let line = try #require(try AgentFixture.lines("success").first)

        #expect(AgentEventParser.parse(line) == .initialized(AgentInit(
            tools: [], mcpServers: [], permissionMode: "default", apiKeySource: "none"
        )))
    }

    @Test func ignoraTiposDesconocidosYLineasRotas() throws {
        let lines = try AgentFixture.lines("success")

        #expect(AgentEventParser.parse(lines[1]) == nil)
        #expect(AgentEventParser.parse(lines[2]) == nil)
        #expect(AgentEventParser.parse(Data("{no es json".utf8)) == nil)
        #expect(AgentEventParser.parse(Data("[1,2]".utf8)) == nil)
        #expect(AgentEventParser.parse(Data(#"{"type":"system","subtype":"hook_started"}"#.utf8)) == nil)
    }

    @Test func leeElLimiteDeLaSuscripcion() throws {
        let lines = try AgentFixture.lines("limit")

        #expect(AgentEventParser.parse(lines[1]) == .rateLimit(status: "rejected"))
    }

    @Test func leeElTextoFinal() throws {
        let line = try #require(try AgentFixture.lines("success").last)
        guard case let .result(result) = AgentEventParser.parse(line) else {
            Issue.record("esperaba un result")
            return
        }

        #expect(result.isError == false)
        #expect(result.subtype == "success")
        #expect(result.apiErrorStatus == nil)
        #expect(result.text?.contains("\"findings\"") == true)
    }

    @Test func leeLosCamposDeError() throws {
        let line = try #require(try AgentFixture.lines("error").last)

        #expect(AgentEventParser.parse(line) == .result(AgentResult(
            isError: true, subtype: "error_during_execution", text: "API Error: 500 Internal server error", apiErrorStatus: 500
        )))
    }

    @Test func unInitConHerramientasHeredadasLasCuenta() throws {
        let line = try #require(try AgentFixture.lines("inherited").first)

        #expect(AgentEventParser.parse(line) == .initialized(AgentInit(
            tools: ["Bash", "mcp__claude_ai_Gmail__authenticate"], mcpServers: ["claude.ai Gmail"],
            permissionMode: "bypassPermissions", apiKeySource: "none"
        )))
    }

    @Test func unInitSinCamposQuedaIncompleto() {
        let event = AgentEventParser.parse(Data(#"{"type":"system","subtype":"init"}"#.utf8))

        #expect(event == .initialized(AgentInit(tools: nil, mcpServers: nil, permissionMode: nil, apiKeySource: nil)))
    }
}

@Suite("AgentInit falla cerrado")
struct AgentsInitIsolationTests {
    private let isolated = AgentInit(tools: [], mcpServers: [], permissionMode: "default", apiKeySource: "none")

    @Test func elInitAisladoPasa() {
        #expect(isolated.violation(for: .analyst) == nil)
    }

    @Test func unaAPIKeyFrena() {
        var config = isolated
        config.apiKeySource = "ANTHROPIC_API_KEY"

        #expect(config.violation(for: .analyst) == .apiKeyDetected)
        #expect(AgentFailure.apiKeyDetected.errorDescription == "Detecté una API key; Ojito solo usa tu suscripción de Claude Code.")
    }

    @Test func herramientasMCPOPermisosDistintosFrenan() {
        var withTools = isolated
        withTools.tools = ["Bash"]
        var withMCP = isolated
        withMCP.mcpServers = ["a", "b"]
        var bypass = isolated
        bypass.permissionMode = "bypassPermissions"

        #expect(withTools.violation(for: .analyst) == .notIsolated("tiene herramientas"))
        #expect(withMCP.violation(for: .analyst) == .notIsolated("tiene servidores MCP"))
        #expect(bypass.violation(for: .analyst) == .notIsolated("modo de permisos bypassPermissions"))
    }

    @Test func camposFaltantesFrenan() {
        #expect(AgentInit(tools: nil, mcpServers: [], permissionMode: "default", apiKeySource: "none").violation(for: .analyst) != nil)
        #expect(AgentInit(tools: [], mcpServers: nil, permissionMode: "default", apiKeySource: "none").violation(for: .analyst) != nil)
        #expect(AgentInit(tools: [], mcpServers: [], permissionMode: nil, apiKeySource: "none").violation(for: .analyst) != nil)
        #expect(AgentInit(tools: [], mcpServers: [], permissionMode: "default", apiKeySource: nil).violation(for: .analyst) != nil)
    }
}

@Suite("AgentInit del operador falla cerrado")
struct AgentsOperatorInitTests {
    private let isolated = AgentInit(tools: ["mcp__ojito__get_snapshot", "mcp__ojito__run_command"], mcpServers: ["ojito"],
                                     permissionMode: "default", apiKeySource: "none")

    @Test func soloHerramientasDeOjitoPasa() {
        #expect(isolated.violation(for: .operator) == nil)
    }

    @Test func unaHerramientaAjenaFrena() {
        var config = isolated
        config.tools = ["mcp__ojito__run_command", "Bash"]

        #expect(config.violation(for: .operator) == .notIsolated("tiene herramientas fuera de Ojito"))
    }

    @Test func otroServidorMCPFrena() {
        var other = isolated
        other.mcpServers = ["ojito", "claude.ai Gmail"]
        var none = isolated
        none.mcpServers = []

        #expect(other.violation(for: .operator) == .notIsolated("tiene servidores MCP ajenos"))
        #expect(none.violation(for: .operator) == .notIsolated("tiene servidores MCP ajenos"))
    }

    @Test func laHerramientaDeAprobacionVisibleParaElModeloFrena() {
        var config = isolated
        config.tools = ["mcp__ojito__run_command", "mcp__ojito__approve"]

        #expect(config.violation(for: .operator) == .notIsolated("expone la herramienta de aprobación al modelo"))
    }

    @Test func otroModoDePermisosFrena() {
        var config = isolated
        config.permissionMode = "bypassPermissions"

        #expect(config.violation(for: .operator) == .notIsolated("modo de permisos bypassPermissions"))
    }

    @Test func elAnalistaSigueSinAceptarHerramientasDeOjito() {
        #expect(isolated.violation(for: .analyst) != nil)
    }

    @Test func leeLosNombresDeLosServidoresMCP() {
        let line = Data(#"{"type":"system","subtype":"init","apiKeySource":"none","permissionMode":"default","tools":["mcp__ojito__run_command"],"mcp_servers":[{"name":"ojito","status":"connected"}]}"#.utf8)

        #expect(AgentEventParser.parse(line) == .initialized(AgentInit(
            tools: ["mcp__ojito__run_command"], mcpServers: ["ojito"], permissionMode: "default", apiKeySource: "none"
        )))
    }
}
