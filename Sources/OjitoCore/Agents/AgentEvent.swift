import Foundation

public struct AgentInit: Equatable, Sendable {
    public var tools: [String]?
    public var mcpServerCount: Int?
    public var permissionMode: String?
    public var apiKeySource: String?

    public init(tools: [String]?, mcpServerCount: Int?, permissionMode: String?, apiKeySource: String?) {
        self.tools = tools
        self.mcpServerCount = mcpServerCount
        self.permissionMode = permissionMode
        self.apiKeySource = apiKeySource
    }

    public var violation: AgentFailure? {
        guard let apiKeySource else { return .notIsolated("no informó el origen de la credencial") }
        guard apiKeySource == "none" else { return .apiKeyDetected }
        guard let permissionMode else { return .notIsolated("no informó el modo de permisos") }
        guard permissionMode == "default" else { return .notIsolated("modo de permisos \(permissionMode)") }
        guard let tools else { return .notIsolated("no informó sus herramientas") }
        guard tools.isEmpty else { return .notIsolated("tiene herramientas") }
        guard let mcpServerCount else { return .notIsolated("no informó sus servidores MCP") }
        guard mcpServerCount == 0 else { return .notIsolated("tiene servidores MCP") }
        return nil
    }
}

public struct AgentResult: Equatable, Sendable {
    public var isError: Bool
    public var subtype: String?
    public var text: String?
    public var apiErrorStatus: Int?

    public init(isError: Bool, subtype: String?, text: String?, apiErrorStatus: Int?) {
        self.isError = isError
        self.subtype = subtype
        self.text = text
        self.apiErrorStatus = apiErrorStatus
    }

    public var failed: Bool {
        isError || subtype != "success"
    }
}

public enum AgentEvent: Equatable, Sendable {
    case initialized(AgentInit)
    case rateLimit(status: String)
    case result(AgentResult)
}

public enum AgentEventParser {
    public static func parse(_ line: Data) -> AgentEvent? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        switch (object["type"] as? String, object["subtype"] as? String) {
        case ("system", "init"):
            return .initialized(AgentInit(
                tools: object["tools"] as? [String],
                mcpServerCount: (object["mcp_servers"] as? [Any])?.count,
                permissionMode: object["permissionMode"] as? String,
                apiKeySource: object["apiKeySource"] as? String
            ))
        case ("rate_limit_event", _):
            guard let info = object["rate_limit_info"] as? [String: Any], let status = info["status"] as? String else { return nil }
            return .rateLimit(status: status)
        case ("result", let subtype):
            return .result(AgentResult(
                isError: object["is_error"] as? Bool ?? true,
                subtype: subtype,
                text: object["result"] as? String,
                apiErrorStatus: object["api_error_status"] as? Int
            ))
        default:
            return nil
        }
    }
}
