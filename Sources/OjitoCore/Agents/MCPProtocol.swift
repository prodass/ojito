import Foundation

public struct MCPTool: Equatable, Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue

    public init(name: String, description: String, inputSchema: JSONValue) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }

    var json: JSONValue {
        .object(["name": .string(name), "description": .string(description), "inputSchema": inputSchema])
    }
}

public struct MCPToolResult: Equatable, Sendable {
    public var text: String
    public var isError: Bool

    public init(text: String, isError: Bool) {
        self.text = text
        self.isError = isError
    }

    var json: JSONValue {
        .object(["content": .array([.object(["type": .string("text"), "text": .string(text)])]), "isError": .bool(isError)])
    }
}

public protocol MCPToolProvider: Sendable {
    func tools() async -> [MCPTool]
    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult
}

enum MCPProtocol {
    static let fallbackVersion = "2025-06-18"
    static let serverName = "ojito"

    static func response(to line: Data, tools: any MCPToolProvider) async -> Data? {
        guard let message = try? JSONDecoder().decode(JSONValue.self, from: line).objectValue,
              let method = message["method"]?.stringValue
        else { return error(id: .null, code: -32700, message: "Parse error") }
        guard let id = message["id"] else { return nil }
        let params = message["params"]?.objectValue ?? [:]
        switch method {
        case "initialize":
            let version = params["protocolVersion"]?.stringValue ?? fallbackVersion
            return result(id: id, .object([
                "protocolVersion": .string(version),
                "capabilities": .object(["tools": .object([:])]),
                "serverInfo": .object(["name": .string(serverName), "version": .string("1")]),
            ]))
        case "ping":
            return result(id: id, .object([:]))
        case "tools/list":
            return result(id: id, .object(["tools": .array(await tools.tools().map(\.json))]))
        case "tools/call":
            guard let name = params["name"]?.stringValue else { return error(id: id, code: -32602, message: "Invalid params") }
            let outcome = await tools.call(name, arguments: params["arguments"]?.objectValue ?? [:])
            return result(id: id, outcome.json)
        default:
            return error(id: id, code: -32601, message: "Method not found")
        }
    }

    private static func result(id: JSONValue, _ result: JSONValue) -> Data {
        JSONValue.object(["jsonrpc": .string("2.0"), "id": id, "result": result]).encoded()
    }

    private static func error(id: JSONValue, code: Int, message: String) -> Data {
        JSONValue.object(["jsonrpc": .string("2.0"), "id": id, "error": .object(["code": .int(code), "message": .string(message)])]).encoded()
    }
}
