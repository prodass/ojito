import Foundation
import Testing
@testable import OjitoCore

@Suite("AgentEventParser")
struct AgentsEventParserTests {
    @Test func leeElInitAislado() throws {
        let line = try #require(try AgentFixture.lines("success").first)

        #expect(AgentEventParser.parse(line) == .initialized(AgentInit(
            tools: [], mcpServerCount: 0, permissionMode: "default", apiKeySource: "none"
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
            tools: ["Bash", "mcp__claude_ai_Gmail__authenticate"], mcpServerCount: 1,
            permissionMode: "bypassPermissions", apiKeySource: "none"
        )))
    }

    @Test func unInitSinCamposQuedaIncompleto() {
        let event = AgentEventParser.parse(Data(#"{"type":"system","subtype":"init"}"#.utf8))

        #expect(event == .initialized(AgentInit(tools: nil, mcpServerCount: nil, permissionMode: nil, apiKeySource: nil)))
    }
}

@Suite("AgentInit falla cerrado")
struct AgentsInitIsolationTests {
    private let isolated = AgentInit(tools: [], mcpServerCount: 0, permissionMode: "default", apiKeySource: "none")

    @Test func elInitAisladoPasa() {
        #expect(isolated.violation == nil)
    }

    @Test func unaAPIKeyFrena() {
        var config = isolated
        config.apiKeySource = "ANTHROPIC_API_KEY"

        #expect(config.violation == .apiKeyDetected)
        #expect(AgentFailure.apiKeyDetected.errorDescription == "Detecté una API key; Ojito solo usa tu suscripción de Claude Code.")
    }

    @Test func herramientasMCPOPermisosDistintosFrenan() {
        var withTools = isolated
        withTools.tools = ["Bash"]
        var withMCP = isolated
        withMCP.mcpServerCount = 2
        var bypass = isolated
        bypass.permissionMode = "bypassPermissions"

        #expect(withTools.violation == .notIsolated("tiene herramientas"))
        #expect(withMCP.violation == .notIsolated("tiene servidores MCP"))
        #expect(bypass.violation == .notIsolated("modo de permisos bypassPermissions"))
    }

    @Test func camposFaltantesFrenan() {
        #expect(AgentInit(tools: nil, mcpServerCount: 0, permissionMode: "default", apiKeySource: "none").violation != nil)
        #expect(AgentInit(tools: [], mcpServerCount: nil, permissionMode: "default", apiKeySource: "none").violation != nil)
        #expect(AgentInit(tools: [], mcpServerCount: 0, permissionMode: nil, apiKeySource: "none").violation != nil)
        #expect(AgentInit(tools: [], mcpServerCount: 0, permissionMode: "default", apiKeySource: nil).violation != nil)
    }
}
