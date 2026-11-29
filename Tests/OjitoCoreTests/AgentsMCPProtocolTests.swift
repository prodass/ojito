import Foundation
import Testing
@testable import OjitoCore

private struct EchoTools: MCPToolProvider {
    func tools() async -> [MCPTool] {
        [MCPTool(name: "echo", description: "Repite", inputSchema: .object(["type": .string("object")]))]
    }

    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult {
        MCPToolResult(text: "\(name):\(arguments["text"]?.stringValue ?? "")", isError: name != "echo")
    }
}

@Suite("MCPProtocol")
struct AgentsMCPProtocolTests {
    private func respond(_ line: String) async throws -> [String: JSONValue]? {
        guard let data = await MCPProtocol.response(to: Data(line.utf8), tools: EchoTools()) else { return nil }
        guard case .object(let object) = try JSONDecoder().decode(JSONValue.self, from: data) else {
            Issue.record("la respuesta no es un objeto")
            return nil
        }
        return object
    }

    @Test func initializeDevuelveLaVersionPedidaYHerramientas() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2"}}}"#))

        #expect(response["jsonrpc"] == .string("2.0"))
        #expect(response["id"] == .int(0))
        let result = try #require(response["result"]?.objectValue)
        #expect(result["protocolVersion"] == .string("2025-06-18"))
        #expect(result["capabilities"]?.objectValue?["tools"] != nil)
        #expect(result["serverInfo"]?.objectValue?["name"] == .string("ojito"))
    }

    @Test func lasNotificacionesNoTienenRespuesta() async throws {
        #expect(try await respond(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    }

    @Test func toolsListDevuelveLasHerramientas() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#))

        #expect(response["id"] == .string("a"))
        let tools = try #require(response["result"]?.objectValue?["tools"]?.arrayValue)
        #expect(tools.count == 1)
        #expect(tools.first?.objectValue?["name"] == .string("echo"))
        #expect(tools.first?.objectValue?["inputSchema"] == .object(["type": .string("object")]))
    }

    @Test func toolsCallDevuelveUnBloqueDeTexto() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"echo","arguments":{"text":"hola"}}}"#))

        let result = try #require(response["result"]?.objectValue)
        #expect(result["content"] == .array([.object(["type": .string("text"), "text": .string("echo:hola")])]))
        #expect(result["isError"] == .bool(false))
    }

    @Test func toolsCallSinArgumentosIgualLlama() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"otra"}}"#))

        #expect(response["result"]?.objectValue?["isError"] == .bool(true))
    }

    @Test func pingRespondeVacio() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":3,"method":"ping"}"#))

        #expect(response["result"] == .object([:]))
    }

    @Test func unMetodoDesconocidoDevuelveError() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":4,"method":"resources/list"}"#))

        #expect(response["error"]?.objectValue?["code"] == .int(-32601))
        #expect(response["result"] == nil)
    }

    @Test func unaLineaQueNoEsJSONDevuelveErrorDeParseo() async throws {
        let response = try #require(try await respond("no es json"))

        #expect(response["id"] == .null)
        #expect(response["error"]?.objectValue?["code"] == .int(-32700))
    }

    @Test func toolsCallSinNombreEsParametroInvalido() async throws {
        let response = try #require(try await respond(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{}}"#))

        #expect(response["error"]?.objectValue?["code"] == .int(-32602))
    }

    @Test func jsonValueConservaEnterosYTextoAlCodificar() throws {
        let value = JSONValue.object(["n": .int(12), "x": .double(1.5), "s": .string("a\nb"), "l": .array([.bool(true), .null])])

        let decoded = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))

        #expect(decoded == value)
    }
}
